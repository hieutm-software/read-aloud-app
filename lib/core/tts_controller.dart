import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'app_settings.dart';
import 'google_translate_tts.dart';

enum PlaybackState { stopped, playing, paused, loading }

/// Double-buffered GoogleTranslate TTS controller for gapless novel playback.
/// While slot A plays chunk N, slot B downloads and prepares chunk N+1 in advance.
class TtsController extends ChangeNotifier {
  static const _screenChannel = MethodChannel('com.hieutm.vocabook/screen');

  final GoogleTranslateTts _googleTts = GoogleTranslateTts();
  final List<AudioPlayer> _players = [AudioPlayer(), AudioPlayer()];
  final List<StreamSubscription<PlayerState>> _subs = [];
  final List<File?> _slotFiles = [null, null];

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

  int _activeSlot = 0;
  int _preparedIndex = -1;
  int _preparingIndex = -1;
  Future<void>? _preparingFuture;
  int _playbackSession = 0;
  bool _initialized = false;
  bool _isSwitching = false;

  double get progress =>
      _chunks.isEmpty ? 0.0 : ((_currentIndex + 1) / _chunks.length).clamp(0.0, 1.0);

  double get _effectiveSpeed => (_settings.speechRate * 1.1).clamp(0.5, 2.5);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _settings = await AppSettings.load();

    for (var slot = 0; slot < 2; slot++) {
      final s = slot;
      _subs.add(
        _players[s].playerStateStream.listen((ps) {
          if (s == _activeSlot &&
              ps.processingState == ProcessingState.completed &&
              _state == PlaybackState.playing &&
              !_isSwitching) {
            _advanceAfterChunk();
          }
        }),
      );
    }
    notifyListeners();
  }

  Future<void> updateSettings(AppSettings updated) async {
    _settings = updated;
    await _settings.save();
    final speed = _effectiveSpeed;
    for (final p in _players) {
      p.setSpeed(speed).catchError((_) {});
    }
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
    await _stopBoth();
    _chunks = List.unmodifiable(chunks);
    if (_chunks.isEmpty) {
      _currentIndex = 0;
      _state = PlaybackState.stopped;
      await _syncKeepScreenOn();
      notifyListeners();
      return;
    }
    _currentIndex = startIndex.clamp(0, _chunks.length - 1);
    _state = PlaybackState.playing;
    await _syncKeepScreenOn();
    notifyListeners();
    await _playChunkFresh(_currentIndex, session);
  }

  void setLoading() {
    _state = PlaybackState.loading;
    notifyListeners();
  }

  Future<void> pause() async {
    if (_state != PlaybackState.playing) return;
    _state = PlaybackState.paused;
    await _players[_activeSlot].pause();
    await _syncKeepScreenOn();
    notifyListeners();
  }

  Future<void> resume() async {
    if (_chunks.isEmpty || _state == PlaybackState.playing) return;
    _state = PlaybackState.playing;
    await _syncKeepScreenOn();
    notifyListeners();
    final active = _players[_activeSlot];
    if (active.processingState == ProcessingState.ready) {
      await active.play();
    } else {
      final session = ++_playbackSession;
      await _playChunkFresh(_currentIndex, session);
    }
  }

  Future<void> stop() async {
    _playbackSession++;
    _state = PlaybackState.stopped;
    await _stopBoth();
    await _syncKeepScreenOn();
    notifyListeners();
  }

  Future<void> seekTo(int index) async {
    if (_chunks.isEmpty) return;
    _currentIndex = index.clamp(0, _chunks.length - 1);
    if (_state == PlaybackState.playing) {
      final session = ++_playbackSession;
      await _stopBoth();
      await _playChunkFresh(_currentIndex, session);
    } else {
      notifyListeners();
    }
  }

  Future<void> forward() => seekTo(_currentIndex + 1);
  Future<void> rewind() => seekTo(_currentIndex - 1);

  Future<void> _stopBoth() async {
    _isSwitching = true;
    _preparedIndex = -1;
    _preparingIndex = -1;
    _preparingFuture = null;
    try {
      await Future.wait([
        _players[0].stop(),
        _players[1].stop(),
      ]);
    } catch (_) {} finally {
      _isSwitching = false;
    }
  }

  Future<void> _playChunkFresh(int index, int session) async {
    if (index < 0 || index >= _chunks.length) return;
    _isSwitching = true;
    try {
      final file = await _synthesizeToTempFile(_chunks[index], session, index);
      if (session != _playbackSession || _state != PlaybackState.playing) {
        _safeDelete(file);
        return;
      }
      _replaceSlotFile(_activeSlot, file);
      await _loadClippedFile(_players[_activeSlot], file.path);
      await _players[_activeSlot].setSpeed(_effectiveSpeed);
      if (session != _playbackSession || _state != PlaybackState.playing) return;

      _isSwitching = false;
      notifyListeners();
      unawaited(_players[_activeSlot].play());

      // Immediately prepare the next chunk on the standby player + prefetch N+2 & N+3
      _scheduleStandbyPrepare(index + 1, session);
      _prefetchAhead(index + 2);
    } catch (e) {
      debugPrint('GoogleTranslate TTS error: $e');
      if (session == _playbackSession && _state == PlaybackState.playing) {
        _isSwitching = false;
        _state = PlaybackState.stopped;
        await _syncKeepScreenOn();
        notifyListeners();
        onPlaybackError?.call('Không tải được giọng Google Dịch. Kiểm tra kết nối mạng.');
      }
    } finally {
      if (session == _playbackSession) _isSwitching = false;
    }
  }

  void _scheduleStandbyPrepare(int nextIndex, int session) {
    if (nextIndex >= _chunks.length) return;
    final standbySlot = 1 - _activeSlot;
    _preparedIndex = -1;
    _preparingIndex = nextIndex;
    _preparingFuture = () async {
      try {
        final file = await _synthesizeToTempFile(_chunks[nextIndex], session, nextIndex);
        if (session != _playbackSession) {
          _safeDelete(file);
          return;
        }
        _replaceSlotFile(standbySlot, file);
        await _loadClippedFile(_players[standbySlot], file.path);
        await _players[standbySlot].setSpeed(_effectiveSpeed);
        if (session == _playbackSession) {
          _preparedIndex = nextIndex;
        }
      } catch (e) {
        debugPrint('Standby prepare failed for chunk $nextIndex: $e');
      } finally {
        if (_preparingIndex == nextIndex) _preparingIndex = -1;
      }
    }();
  }

  Future<void> _advanceAfterChunk() async {
    final session = _playbackSession;
    if (_currentIndex + 1 >= _chunks.length) {
      _state = PlaybackState.stopped;
      await _syncKeepScreenOn();
      notifyListeners();
      onChapterCompleted?.call();
      return;
    }

    _isSwitching = true;
    final nextIndex = _currentIndex + 1;
    _currentIndex = nextIndex;

    try {
      // Wait briefly if standby player is still finishing its prepare for nextIndex
      if (_preparedIndex != nextIndex && _preparingIndex == nextIndex && _preparingFuture != null) {
        await _preparingFuture;
      }
      if (session != _playbackSession || _state != PlaybackState.playing) return;

      if (_preparedIndex == nextIndex) {
        // Instant gapless swap to the already-prepared standby player!
        final oldSlot = _activeSlot;
        _activeSlot = 1 - _activeSlot;
        _preparedIndex = -1;
        _isSwitching = false;
        notifyListeners();
        unawaited(_players[_activeSlot].play());
        unawaited(_players[oldSlot].stop());

        _scheduleStandbyPrepare(nextIndex + 1, session);
        _prefetchAhead(nextIndex + 2);
      } else {
        await _playChunkFresh(nextIndex, session);
      }
    } finally {
      if (session == _playbackSession) _isSwitching = false;
    }
  }

  Future<void> _loadClippedFile(AudioPlayer player, String path) async {
    final duration = await player.setFilePath(path);
    // Trim small baked-in leading/trailing silence from Google Translate MP3s for tighter flow
    if (duration != null && duration > const Duration(milliseconds: 650)) {
      await player.setAudioSource(
        ClippingAudioSource(
          child: AudioSource.file(path),
          start: const Duration(milliseconds: 35),
          end: duration - const Duration(milliseconds: 90),
        ),
      );
    }
  }

  void _prefetchAhead(int startIndex) {
    for (var i = startIndex; i < startIndex + 2 && i < _chunks.length; i++) {
      _googleTts.prefetch(_chunks[i], lang: 'vi');
    }
  }

  Future<File> _synthesizeToTempFile(String text, int session, int index) async {
    final bytes = await _googleTts.synthesize(text, lang: 'vi');
    final file = File('${Directory.systemTemp.path}/vb_${session}_$index.mp3');
    await file.writeAsBytes(bytes, flush: false);
    return file;
  }

  void _replaceSlotFile(int slot, File newFile) {
    final old = _slotFiles[slot];
    _slotFiles[slot] = newFile;
    if (old != null && old.path != newFile.path) {
      _safeDelete(old);
    }
  }

  void _safeDelete(File? file) {
    if (file == null) return;
    file.delete().catchError((_) => file);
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
    for (final sub in _subs) {
      sub.cancel();
    }
    for (final p in _players) {
      p.dispose();
    }
    for (final f in _slotFiles) {
      _safeDelete(f);
    }
    _googleTts.dispose();
    _screenChannel.invokeMethod('setKeepScreenOn', {'enable': false}).catchError((_) {});
    super.dispose();
  }
}
