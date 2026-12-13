import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'app_settings.dart';

enum PlaybackState { stopped, playing, paused, loading }

class TtsVoiceOption {
  final String name;
  final String locale;
  const TtsVoiceOption({required this.name, required this.locale});
}

class TtsController extends ChangeNotifier {
  static const _screenChannel = MethodChannel('com.hieutm.vocabook/screen');
  final FlutterTts _tts = FlutterTts();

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

  int _playbackSession = 0;
  bool _initialized = false;
  bool _isSwitchingChunk = false;

  double get progress =>
      _chunks.isEmpty ? 0.0 : ((_currentIndex + 1) / _chunks.length).clamp(0.0, 1.0);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _settings = await AppSettings.load();

    try {
      await _tts.setLanguage('vi-VN');
      await _tts.awaitSpeakCompletion(false);
      await _applyTtsParams();
      await _loadVoices();

      _tts.setCompletionHandler(() {
        if (_state != PlaybackState.playing || _isSwitchingChunk) return;
        _advanceAfterChunk();
      });

      _tts.setErrorHandler((msg) {
        debugPrint('TTS error: $msg');
        if (_state == PlaybackState.playing && !_isSwitchingChunk) {
          _advanceAfterChunk();
        }
      });
    } catch (_) {}

    notifyListeners();
  }

  Future<void> _loadVoices() async {
    try {
      final raw = await _tts.getVoices;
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

  Future<void> _applyTtsParams() async {
    final androidRate = (_settings.speechRate * 0.5).clamp(0.25, 1.5);
    await _tts.setSpeechRate(androidRate);
    await _tts.setPitch(_settings.pitch.clamp(0.5, 2.0));
    if (_settings.selectedVoiceName != null && _settings.selectedVoiceLocale != null) {
      await _tts.setVoice({
        'name': _settings.selectedVoiceName!,
        'locale': _settings.selectedVoiceLocale!,
      });
    } else {
      await _tts.setLanguage('vi-VN');
    }
  }

  Future<void> updateSettings(AppSettings updated, {bool restartChunk = false}) async {
    _settings = updated;
    await _settings.save();
    try {
      await _applyTtsParams();
    } catch (_) {}
    await _syncKeepScreenOn();
    notifyListeners();

    if (restartChunk && _state == PlaybackState.playing) {
      await _speakCurrentChunk();
    }
  }

  /// Persist last visited URL without re-initializing TTS parameters or rebuilding UI.
  Future<void> saveLastUrl(String url) async {
    if (url.isEmpty || url == _settings.lastUrl) return;
    _settings = _settings.copyWith(lastUrl: url);
    await _settings.save();
  }

  Future<void> loadAndPlay(List<String> chunks, {int startIndex = 0}) async {
    _playbackSession++;
    await _tts.stop();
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
    await _speakCurrentChunk();
  }

  void setLoading() {
    _state = PlaybackState.loading;
    notifyListeners();
  }

  Future<void> pause() async {
    if (_state != PlaybackState.playing) return;
    _playbackSession++;
    _state = PlaybackState.paused;
    await _tts.stop();
    await _syncKeepScreenOn();
    notifyListeners();
  }

  Future<void> resume() async {
    if (_chunks.isEmpty || _state == PlaybackState.playing) return;
    _state = PlaybackState.playing;
    await _syncKeepScreenOn();
    notifyListeners();
    await _speakCurrentChunk();
  }

  Future<void> stop() async {
    _playbackSession++;
    _state = PlaybackState.stopped;
    await _tts.stop();
    await _syncKeepScreenOn();
    notifyListeners();
  }

  Future<void> seekTo(int index) async {
    if (_chunks.isEmpty) return;
    _currentIndex = index.clamp(0, _chunks.length - 1);
    if (_state == PlaybackState.playing) {
      await _speakCurrentChunk();
    } else {
      notifyListeners();
    }
  }

  Future<void> forward() => seekTo(_currentIndex + 1);
  Future<void> rewind() => seekTo(_currentIndex - 1);

  Future<void> _speakCurrentChunk() async {
    if (_chunks.isEmpty || _currentIndex < 0 || _currentIndex >= _chunks.length) return;
    final session = ++_playbackSession;
    _isSwitchingChunk = true;
    try {
      await _tts.stop();
      if (session != _playbackSession || _state != PlaybackState.playing) return;
      notifyListeners();
      await _tts.speak(_chunks[_currentIndex]);
    } finally {
      if (session == _playbackSession) {
        _isSwitchingChunk = false;
      }
    }
  }

  void _advanceAfterChunk() {
    if (_currentIndex + 1 < _chunks.length) {
      _currentIndex++;
      _speakCurrentChunk();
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
    _tts.stop();
    _screenChannel.invokeMethod('setKeepScreenOn', {'enable': false}).catchError((_) {});
    super.dispose();
  }
}
