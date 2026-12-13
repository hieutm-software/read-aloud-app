import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

import 'app_settings.dart';
import 'google_translate_tts.dart';

enum PlaybackState { stopped, playing, paused, loading }

class TtsVoiceOption {
  final String name;
  final String locale;
  const TtsVoiceOption({required this.name, required this.locale});
}

class TtsController extends ChangeNotifier {
  static const _screenChannel = MethodChannel('com.hieutm.vocabook/screen');
  final FlutterTts _androidTts = FlutterTts();
  final GoogleTranslateTts _googleTts = GoogleTranslateTts();
  final AudioPlayer _audioPlayer = AudioPlayer();

  AppSettings _settings = const AppSettings();
  AppSettings get settings => _settings;

  PlaybackState _state = PlaybackState.stopped;
  PlaybackState get state => _state;

  List<String> _chunks = const [];
  List<String> get chunks => _chunks;

  int _currentIndex = 0;
  int get currentIndex => _currentIndex;

  List<TtsVoiceOption> _vietnameseVoices = const [];
  List<TtsVoiceOption> get vietnameseVoices => _vietnameseVoices;

  VoidCallback? onChapterCompleted;

  StreamSubscription<PlayerState>? _playerSub;
  int _playbackSession = 0;
  bool _initialized = false;
  bool _isSwitchingChunk = false;
  File? _lastTempAudio;

  double get progress =>
      _chunks.isEmpty ? 0.0 : ((_currentIndex + 1) / _chunks.length).clamp(0.0, 1.0);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _settings = await AppSettings.load();

    _playerSub = _audioPlayer.playerStateStream.listen((ps) {
      if (ps.processingState == ProcessingState.completed &&
          _state == PlaybackState.playing &&
          !_isSwitchingChunk) {
        _advanceAfterChunk();
      }
    });

    try {
      await _androidTts.setLanguage('vi-VN');
      await _androidTts.awaitSpeakCompletion(false);
      await _applyAndroidTtsParams();
      await _loadVoices();

      _androidTts.setCompletionHandler(() {
        if (_state != PlaybackState.playing || _isSwitchingChunk) return;
        _advanceAfterChunk();
      });

      _androidTts.setErrorHandler((msg) {
        debugPrint('Android TTS error: $msg');
        if (_state == PlaybackState.playing && !_isSwitchingChunk) {
          _advanceAfterChunk();
        }
      });
    } catch (_) {}

    notifyListeners();
  }

  Future<void> _loadVoices() async {
    try {
      final raw = await _androidTts.getVoices;
      if (raw is List) {
        final viVoices = <TtsVoiceOption>[];
        for (final item in raw) {
          if (item is Map) {
            final name = item['name']?.toString() ?? '';
            final locale = item['locale']?.toString() ?? '';
            if (name.isNotEmpty && locale.toLowerCase().startsWith('vi')) {
              viVoices.add(TtsVoiceOption(name: name, locale: locale));
            }
          }
        }
        viVoices.sort((a, b) => a.name.compareTo(b.name));
        _vietnameseVoices = viVoices;
      }
    } catch (_) {}
  }

  Future<void> _applyAndroidTtsParams() async {
    final androidRate = (_settings.speechRate * 0.5).clamp(0.25, 1.5);
    await _androidTts.setSpeechRate(androidRate);
    await _androidTts.setPitch(_settings.pitch.clamp(0.5, 2.0));
    if (_settings.selectedVoiceName != null && _settings.selectedVoiceLocale != null) {
      await _androidTts.setVoice({
        'name': _settings.selectedVoiceName!,
        'locale': _settings.selectedVoiceLocale!,
      });
    } else {
      await _androidTts.setLanguage('vi-VN');
    }
  }

  Future<void> updateSettings(AppSettings updated, {bool restartChunk = false}) async {
    final engineChanged = updated.useGoogleTranslate != _settings.useGoogleTranslate;
    _settings = updated;
    await _settings.save();
    try {
      await _applyAndroidTtsParams();
      // Live speed adjustment on GoogleTranslate audio player without restarting the sentence!
      await _audioPlayer.setSpeed((_settings.speechRate * 1.1).clamp(0.5, 2.5));
    } catch (_) {}
    await _syncKeepScreenOn();
    notifyListeners();

    if ((engineChanged || (restartChunk && !_settings.useGoogleTranslate)) &&
        _state == PlaybackState.playing) {
      await _speakCurrentChunk(interruptExisting: true);
    }
  }

  Future<void> saveLastUrl(String url) async {
    if (url.isEmpty || url == _settings.lastUrl) return;
    _settings = _settings.copyWith(lastUrl: url);
    await _settings.save();
  }

  Future<void> loadAndPlay(List<String> chunks, {int startIndex = 0}) async {
    _playbackSession++;
    await _stopAllEngines();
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
    await _speakCurrentChunk(interruptExisting: true);
  }

  void setLoading() {
    _state = PlaybackState.loading;
    notifyListeners();
  }

  Future<void> pause() async {
    if (_state != PlaybackState.playing) return;
    _playbackSession++;
    _state = PlaybackState.paused;
    if (_settings.useGoogleTranslate) {
      await _audioPlayer.pause();
    } else {
      await _androidTts.stop();
    }
    await _syncKeepScreenOn();
    notifyListeners();
  }

  Future<void> resume() async {
    if (_chunks.isEmpty || _state == PlaybackState.playing) return;
    _state = PlaybackState.playing;
    await _syncKeepScreenOn();
    notifyListeners();
    if (_settings.useGoogleTranslate &&
        _audioPlayer.processingState == ProcessingState.ready) {
      await _audioPlayer.play();
    } else {
      await _speakCurrentChunk(interruptExisting: true);
    }
  }

  Future<void> stop() async {
    _playbackSession++;
    _state = PlaybackState.stopped;
    await _stopAllEngines();
    await _syncKeepScreenOn();
    notifyListeners();
  }

  Future<void> seekTo(int index) async {
    if (_chunks.isEmpty) return;
    _currentIndex = index.clamp(0, _chunks.length - 1);
    if (_state == PlaybackState.playing) {
      await _speakCurrentChunk(interruptExisting: true);
    } else {
      notifyListeners();
    }
  }

  Future<void> forward() => seekTo(_currentIndex + 1);
  Future<void> rewind() => seekTo(_currentIndex - 1);

  Future<void> _stopAllEngines() async {
    _isSwitchingChunk = true;
    try {
      await _audioPlayer.stop();
      await _androidTts.stop();
    } finally {
      _isSwitchingChunk = false;
    }
  }

  Future<void> _speakCurrentChunk({required bool interruptExisting}) async {
    if (_chunks.isEmpty || _currentIndex < 0 || _currentIndex >= _chunks.length) return;
    final session = ++_playbackSession;
    _isSwitchingChunk = true;

    try {
      if (interruptExisting) {
        await _audioPlayer.stop();
        await _androidTts.stop();
      }
      if (session != _playbackSession || _state != PlaybackState.playing) return;
      notifyListeners();

      final text = _chunks[_currentIndex];
      if (_settings.useGoogleTranslate) {
        _prefetchUpcoming();
        try {
          final bytes = await _googleTts.synthesize(text, lang: 'vi');
          if (session != _playbackSession || _state != PlaybackState.playing) return;

          final tempFile = File(
            '${Directory.systemTemp.path}/vocabook_${session}_$_currentIndex.mp3',
          );
          await tempFile.writeAsBytes(bytes, flush: true);
          _cleanupPreviousTemp(tempFile);

          if (session != _playbackSession || _state != PlaybackState.playing) return;
          await _audioPlayer.setFilePath(tempFile.path);
          await _audioPlayer.setSpeed((_settings.speechRate * 1.1).clamp(0.5, 2.5));
          _isSwitchingChunk = false;
          await _audioPlayer.play();
          return;
        } catch (e) {
          debugPrint('GoogleTranslate fallback to Android TTS: $e');
          if (session != _playbackSession || _state != PlaybackState.playing) return;
        }
      }

      // Android TTS path (no unnecessary stop() on natural sequential chunks!)
      _isSwitchingChunk = false;
      await _androidTts.speak(text);
    } finally {
      if (session == _playbackSession) {
        _isSwitchingChunk = false;
      }
    }
  }

  void _prefetchUpcoming() {
    for (var offset = 1; offset <= 2; offset++) {
      final idx = _currentIndex + offset;
      if (idx < _chunks.length) {
        _googleTts.prefetch(_chunks[idx], lang: 'vi');
      }
    }
  }

  void _cleanupPreviousTemp(File current) {
    final old = _lastTempAudio;
    _lastTempAudio = current;
    if (old != null && old.path != current.path) {
      old.delete().catchError((_) => old);
    }
  }

  void _advanceAfterChunk() {
    if (_currentIndex + 1 < _chunks.length) {
      _currentIndex++;
      _speakCurrentChunk(interruptExisting: false);
    } else {
      _state = PlaybackState.stopped;
      _syncKeepScreenOn();
      notifyListeners();
      onChapterCompleted?.call();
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
    _playerSub?.cancel();
    _audioPlayer.dispose();
    _androidTts.stop();
    _googleTts.dispose();
    _lastTempAudio?.delete().catchError((_) => _lastTempAudio!);
    _screenChannel.invokeMethod('setKeepScreenOn', {'enable': false}).catchError((_) {});
    super.dispose();
  }
}
