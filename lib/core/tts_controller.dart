import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'app_settings.dart';
import 'google_translate_tts.dart';

enum PlaybackState { stopped, playing, paused, loading }

class TtsController extends ChangeNotifier {
  static const _screenChannel = MethodChannel('com.hieutm.vocabook/screen');

  final GoogleTranslateTts _googleTts = GoogleTranslateTts();
  final AudioPlayer _player = AudioPlayer();
  final List<File> _sessionFiles = [];
  final List<int> _playlistChunkIndices = [];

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

  int _nextFetchIndex = 0;
  int _playbackSession = 0;
  bool _isFillingBuffer = false;
  bool _initialized = false;

  DateTime? _sleepEndTime;
  Timer? _sleepExpiryTimer;
  Timer? _sleepTickTimer;

  bool get isSleepTimerActive => _sleepEndTime != null;

  Duration? get sleepRemaining {
    final end = _sleepEndTime;
    if (end == null) return null;
    final left = end.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  static const int _aheadWindow = 6;
  static const int _batchSize = 3;

  double get progress =>
      _chunks.isEmpty ? 0.0 : ((_currentIndex + 1) / _chunks.length).clamp(0.0, 1.0);

  double get _effectiveSpeed => (_settings.speechRate * 1.1).clamp(0.5, 3.5);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _settings = await AppSettings.load();
    unawaited(_cleanupOrphanTempFiles());

    _indexSub = _player.currentIndexStream.listen((idx) {
      if (idx == null || idx < 0 || idx >= _playlistChunkIndices.length) return;
      final globalIdx = _playlistChunkIndices[idx];
      if (globalIdx != _currentIndex && globalIdx >= 0 && globalIdx < _chunks.length) {
        _currentIndex = globalIdx;
        notifyListeners();
        if (_state == PlaybackState.playing) {
          unawaited(_ensureLookaheadBuffer(_playbackSession));
        }
      }
    });

    _stateSub = _player.playerStateStream.listen((ps) {
      if (ps.processingState == ProcessingState.completed &&
          _state == PlaybackState.playing &&
          _nextFetchIndex >= _chunks.length) {
        _handlePlaybackCompleted();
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
    if (_playlistChunkIndices.isNotEmpty && _player.processingState != ProcessingState.idle) {
      await _player.play();
      unawaited(_ensureLookaheadBuffer(_playbackSession));
    } else {
      final session = ++_playbackSession;
      _nextFetchIndex = _currentIndex;
      await _startGaplessSession(_currentIndex, session);
    }
  }

  Future<void> stop({bool clearQueue = false}) async {
    _playbackSession++;
    _state = PlaybackState.stopped;
    _currentIndex = 0;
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
    final localIdx = _playlistChunkIndices.indexOf(target);

    if (localIdx >= 0 && _state != PlaybackState.stopped) {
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

  void setSleepTimer(Duration? duration) {
    _sleepExpiryTimer?.cancel();
    _sleepTickTimer?.cancel();
    _sleepExpiryTimer = null;
    _sleepTickTimer = null;

    if (duration == null || duration <= Duration.zero) {
      _sleepEndTime = null;
      notifyListeners();
      return;
    }

    _sleepEndTime = DateTime.now().add(duration);
    _sleepExpiryTimer = Timer(duration, () {
      _sleepEndTime = null;
      _sleepTickTimer?.cancel();
      _sleepTickTimer = null;
      _sleepExpiryTimer = null;
      unawaited(stop());
    });
    _sleepTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_sleepEndTime == null) {
        _sleepTickTimer?.cancel();
        _sleepTickTimer = null;
        return;
      }
      notifyListeners();
    });
    notifyListeners();
  }

  void extendSleepTimer(Duration extra) {
    final current = sleepRemaining ?? Duration.zero;
    setSleepTimer(current + extra);
  }

  Future<void> _startGaplessSession(int startIndex, int session) async {
    try {
      final firstSource = await _synthesizeChunkSource(startIndex, session);
      if (session != _playbackSession) return;

      await _player.setAudioSources([firstSource], initialIndex: 0);
      await _player.setSpeed(_effectiveSpeed);
      if (session != _playbackSession) return;

      _playlistChunkIndices
        ..clear()
        ..add(startIndex);
      _nextFetchIndex = startIndex + 1;
      _state = PlaybackState.playing;
      await _syncKeepScreenOn();
      notifyListeners();
      unawaited(_player.play());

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

        final sources = <AudioSource>[];
        final addedIndices = <int>[];
        for (var offset = 0; offset < results.length; offset++) {
          final src = results[offset];
          if (src != null) {
            sources.add(src);
            addedIndices.add(start + offset);
          }
        }
        _nextFetchIndex = end;

        if (sources.isNotEmpty) {
          final wasCompletedWaiting =
              _state == PlaybackState.playing &&
              _player.processingState == ProcessingState.completed;
          final resumeIdx = _playlistChunkIndices.length;

          await _player.addAudioSources(sources);
          if (session != _playbackSession) return;
          _playlistChunkIndices.addAll(addedIndices);

          if (wasCompletedWaiting) {
            await _player.seek(Duration.zero, index: resumeIdx);
            unawaited(_player.play());
          }
        }
      }

      if (session == _playbackSession &&
          _state == PlaybackState.playing &&
          _player.processingState == ProcessingState.completed &&
          _nextFetchIndex >= _chunks.length) {
        _handlePlaybackCompleted();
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
    _playlistChunkIndices.clear();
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

  Future<void> _cleanupOrphanTempFiles() async {
    try {
      await for (final entity in Directory.systemTemp.list()) {
        if (entity is File) {
          final name = entity.uri.pathSegments.last;
          if (name.startsWith('vb_') && name.endsWith('.mp3')) {
            entity.delete().catchError((_) => entity);
          }
        }
      }
    } catch (_) {}
  }

  void _handlePlaybackCompleted() {
    if (_settings.autoNextChapter && onChapterCompleted != null) {
      // Keep Foreground MediaPlaybackService alive across chapter transition when screen is off
      _state = PlaybackState.loading;
      notifyListeners();
      onChapterCompleted!.call();
    } else {
      _state = PlaybackState.stopped;
      unawaited(_syncKeepScreenOn());
      notifyListeners();
    }
  }

  Future<void> _syncKeepScreenOn() async {
    final isActive = _state == PlaybackState.playing || _state == PlaybackState.loading;
    try {
      await _screenChannel.invokeMethod('setKeepScreenOn', {
        'enable': _state == PlaybackState.playing && _settings.keepScreenOn,
      });
    } catch (_) {}
    try {
      await _screenChannel.invokeMethod('setBackgroundAudio', {
        'enable': isActive,
        'title': _chunks.isNotEmpty ? _chunks.first.split('\n').first : 'Đang đọc truyện nền',
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _sleepExpiryTimer?.cancel();
    _sleepTickTimer?.cancel();
    _stateSub?.cancel();
    _indexSub?.cancel();
    _player.dispose();
    _googleTts.dispose();
    for (final f in _sessionFiles) {
      f.delete().catchError((_) => f);
    }
    _sessionFiles.clear();
    _screenChannel.invokeMethod('setKeepScreenOn', {'enable': false}).catchError((_) {});
    _screenChannel.invokeMethod('setBackgroundAudio', {'enable': false}).catchError((_) {});
    super.dispose();
  }
}
