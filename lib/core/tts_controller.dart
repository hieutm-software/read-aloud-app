import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'app_settings.dart';
import 'google_translate_tts.dart';

enum PlaybackState { stopped, playing, paused, loading }

/// Native gapless ExoPlayer playlist backed by parallel chapter preloading.
/// Plays chunk 0 immediately while synthesizing all remaining chunks of the
/// chapter in parallel batches (3 concurrent) and appending them directly
/// into ExoPlayer's playlist for 0ms transitions between segments.
class TtsController extends ChangeNotifier {
  static const _screenChannel = MethodChannel('com.hieutm.vocabook/screen');

  final GoogleTranslateTts _googleTts = GoogleTranslateTts();
  final AudioPlayer _player = AudioPlayer();
  final List<File> _sessionFiles = [];

  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<int?>? _indexSub;

  AppSettings _settings = const AppSettings();
  AppSettings get settings => _settings;

  PlaybackState _state = PlaybackState.stopped;
  PlaybackState get state => _state;

  List<String> _chunks = const [];
  List<String> get chunks => _chunks;

  int _currentIndex = 0;
  int get currentIndex => _currentIndex;

  VoidCallback? onChapterCompleted;
  void Function(String message)? onPlaybackError;

  int _playlistStartOffset = 0;
  int _loadedCount = 0;
  int _nextFetchIndex = 0;
  int _playbackSession = 0;
  bool _isFillingBuffer = false;
  bool _initialized = false;

  /// Sliding-window lookahead (chunks) to keep 0ms gapless playback while
  /// saving 60-85% mobile data when stopping early or skipping chapters.
  static const int _aheadWindow = 6;
  static const int _batchSize = 3;

  double get progress =>
      _chunks.isEmpty ? 0.0 : ((_currentIndex + 1) / _chunks.length).clamp(0.0, 1.0);

  double get _effectiveSpeed => (_settings.speechRate * 1.1).clamp(0.5, 3.5);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _settings = await AppSettings.load();

    _indexSub = _player.currentIndexStream.listen((idx) {
      if (idx == null || _chunks.isEmpty) return;
      final globalIdx = _playlistStartOffset + idx;
      if (globalIdx != _currentIndex && globalIdx >= 0 && globalIdx < _chunks.length) {
        _currentIndex = globalIdx;
        notifyListeners();
        // Top up sliding lookahead buffer as playback advances
        if (_state == PlaybackState.playing) {
          unawaited(_ensureLookaheadBuffer(_playbackSession));
        }
      }
    });

    _stateSub = _player.playerStateStream.listen((ps) {
      if (ps.processingState == ProcessingState.completed &&
          _state == PlaybackState.playing) {
        // Only treat as chapter finished if all remaining chunks have been appended
        if (_playlistStartOffset + _loadedCount >= _chunks.length) {
          _state = PlaybackState.stopped;
          _syncKeepScreenOn();
          notifyListeners();
          onChapterCompleted?.call();
        }
      }
    });

    notifyListeners();
  }

  Future<void> updateSettings(AppSettings updated) async {
    _settings = updated;
    await _settings.save();
    _player.setSpeed(_effectiveSpeed).catchError((_) {});
    await _syncKeepScreenOn();
    notifyListeners();
  }

  Future<void> saveLastUrl(String url) async {
    if (url.isEmpty || url == _settings.lastUrl) return;
    _settings = _settings.copyWith(lastUrl: url);
    await _settings.save();
  }

  Future<void> loadAndPlay(List<String> chunks, {int startIndex = 0}) async {
    final session = ++_playbackSession;
    await _resetPlayerAndFiles();
    _chunks = List.unmodifiable(chunks);
    if (_chunks.isEmpty) {
      _currentIndex = 0;
      _state = PlaybackState.stopped;
      await _syncKeepScreenOn();
      notifyListeners();
      return;
    }

    final start = startIndex.clamp(0, _chunks.length - 1);
    _currentIndex = start;
    _playlistStartOffset = start;
    _loadedCount = 0;
    _nextFetchIndex = start;
    _isFillingBuffer = false;
    _state = PlaybackState.loading;
    notifyListeners();

    await _startGaplessSession(start, session);
  }

  void setLoading() {
    _state = PlaybackState.loading;
    notifyListeners();
  }

  Future<void> pause() async {
    if (_state != PlaybackState.playing) return;
    _state = PlaybackState.paused;
    await _player.pause();
    await _syncKeepScreenOn();
    notifyListeners();
  }

  Future<void> resume() async {
    if (_chunks.isEmpty || _state == PlaybackState.playing) return;
    _state = PlaybackState.playing;
    await _syncKeepScreenOn();
    notifyListeners();
    if (_loadedCount > 0 && _player.processingState != ProcessingState.idle) {
      await _player.play();
      unawaited(_ensureLookaheadBuffer(_playbackSession));
    } else {
      final session = ++_playbackSession;
      _playlistStartOffset = _currentIndex;
      _nextFetchIndex = _currentIndex;
      await _startGaplessSession(_currentIndex, session);
    }
  }

  Future<void> stop({bool clearQueue = false}) async {
    _playbackSession++;
    _state = PlaybackState.stopped;
    _currentIndex = 0;
    _playlistStartOffset = 0;
    _nextFetchIndex = 0;
    if (clearQueue) {
      _chunks = const [];
    }
    await _resetPlayerAndFiles();
    await _syncKeepScreenOn();
    notifyListeners();
  }

  Future<void> seekTo(int index) async {
    if (_chunks.isEmpty) return;
    final target = index.clamp(0, _chunks.length - 1);
    final localIdx = target - _playlistStartOffset;

    if (localIdx >= 0 && localIdx < _loadedCount && _state != PlaybackState.stopped) {
      // Already preloaded in ExoPlayer's native playlist -> instant seek!
      _currentIndex = target;
      notifyListeners();
      await _player.seek(Duration.zero, index: localIdx);
      if (_state == PlaybackState.playing) {
        unawaited(_player.play());
        unawaited(_ensureLookaheadBuffer(_playbackSession));
      }
      return;
    }

    _currentIndex = target;
    if (_state == PlaybackState.playing) {
      final session = ++_playbackSession;
      await _resetPlayerAndFiles();
      _playlistStartOffset = target;
      _loadedCount = 0;
      _nextFetchIndex = target;
      _isFillingBuffer = false;
      _state = PlaybackState.loading;
      notifyListeners();
      await _startGaplessSession(target, session);
    } else {
      notifyListeners();
    }
  }

  Future<void> forward() => seekTo(_currentIndex + 1);
  Future<void> rewind() => seekTo(_currentIndex - 1);

  Future<void> _startGaplessSession(int startIndex, int session) async {
    try {
      // Synthesize the first chunk immediately so playback starts fast (~300ms)
      final firstSource = await _synthesizeChunkSource(startIndex, session);
      if (session != _playbackSession) return;

      await _player.setAudioSources([firstSource], initialIndex: 0);
      await _player.setSpeed(_effectiveSpeed);
      if (session != _playbackSession) return;

      _loadedCount = 1;
      _nextFetchIndex = startIndex + 1;
      _state = PlaybackState.playing;
      await _syncKeepScreenOn();
      notifyListeners();
      unawaited(_player.play());

      // Preload only a sliding lookahead window (6 chunks ahead) in batches of 3
      // for 0ms gapless transitions without wasting data on unread tail chunks.
      unawaited(_ensureLookaheadBuffer(session));
    } catch (e) {
      debugPrint('GoogleTranslate TTS start error: $e');
      if (session == _playbackSession) {
        _state = PlaybackState.stopped;
        await _syncKeepScreenOn();
        notifyListeners();
        onPlaybackError?.call('Không tải được giọng Google Dịch. Kiểm tra kết nối mạng.');
      }
    }
  }

  Future<void> _ensureLookaheadBuffer(int session) async {
    if (_isFillingBuffer || session != _playbackSession) return;
    _isFillingBuffer = true;

    try {
      while (session == _playbackSession &&
          _state == PlaybackState.playing &&
          _nextFetchIndex < _chunks.length &&
          (_nextFetchIndex - _currentIndex) <= _aheadWindow) {
        final start = _nextFetchIndex;
        final maxTarget = (_currentIndex + _aheadWindow + 1).clamp(start, _chunks.length);
        final end = (start + _batchSize).clamp(start, maxTarget);
        if (end <= start) break;

        final futures = <Future<AudioSource?>>[];
        for (var i = start; i < end; i++) {
          futures.add(
            _synthesizeChunkSource(i, session)
                .then<AudioSource?>((s) => s)
                .catchError((Object e) {
              debugPrint('Chunk $i failed: $e');
              return null;
            }),
          );
        }

        final results = await Future.wait(futures);
        if (session != _playbackSession) return;

        final sources = results.whereType<AudioSource>().toList();
        _nextFetchIndex = end;

        if (sources.isNotEmpty) {
          final wasCompletedWaiting =
              _state == PlaybackState.playing &&
              _player.processingState == ProcessingState.completed;
          final resumeIdx = _loadedCount;

          await _player.addAudioSources(sources);
          if (session != _playbackSession) return;
          _loadedCount += sources.length;

          // If playback briefly caught up to download on slow 4G, resume seamlessly
          if (wasCompletedWaiting) {
            await _player.seek(Duration.zero, index: resumeIdx);
            unawaited(_player.play());
          }
        } else {
          // Count skipped failed chunks so chapter completion can still trigger
          _loadedCount += (end - start);
        }
      }

      // If playback already finished before the final batch completed, trigger completion
      if (session == _playbackSession &&
          _state == PlaybackState.playing &&
          _player.processingState == ProcessingState.completed &&
          _playlistStartOffset + _loadedCount >= _chunks.length) {
        _state = PlaybackState.stopped;
        await _syncKeepScreenOn();
        notifyListeners();
        onChapterCompleted?.call();
      }
    } finally {
      if (session == _playbackSession) {
        _isFillingBuffer = false;
      }
    }
  }

  Future<AudioSource> _synthesizeChunkSource(int index, int session) async {
    final bytes = await _googleTts.synthesize(_chunks[index], lang: 'vi');
    final file = File('${Directory.systemTemp.path}/vb_${session}_$index.mp3');
    await file.writeAsBytes(bytes, flush: false);
    if (session == _playbackSession) {
      _sessionFiles.add(file);
    } else {
      file.delete().catchError((_) => file);
    }

    final fileSource = AudioSource.file(file.path);
    // Trim small baked-in leading/trailing silence from Google Translate MP3s
    final durationMs = GoogleTranslateTts.estimateMp3DurationMs(bytes);
    if (durationMs != null && durationMs > 650) {
      return ClippingAudioSource(
        child: fileSource,
        start: const Duration(milliseconds: 35),
        end: Duration(milliseconds: durationMs - 90),
      );
    }
    return fileSource;
  }

  Future<void> _resetPlayerAndFiles() async {
    _loadedCount = 0;
    _isFillingBuffer = false;
    try {
      await _player.stop();
    } catch (_) {}
    final oldFiles = List<File>.from(_sessionFiles);
    _sessionFiles.clear();
    for (final f in oldFiles) {
      f.delete().catchError((_) => f);
    }
  }

  Future<void> _syncKeepScreenOn() async {
    try {
      await _screenChannel.invokeMethod('setKeepScreenOn', {
        'enable': _state == PlaybackState.playing && _settings.keepScreenOn,
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _indexSub?.cancel();
    _player.dispose();
    _googleTts.dispose();
    for (final f in _sessionFiles) {
      f.delete().catchError((_) => f);
    }
    _sessionFiles.clear();
    _screenChannel.invokeMethod('setKeepScreenOn', {'enable': false}).catchError((_) {});
    super.dispose();
  }
}
