import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _WizData {
  final String sid;
  final String bl;
  final String at;
  final DateTime expireAt;

  const _WizData({
    required this.sid,
    required this.bl,
    required this.at,
    required this.expireAt,
  });

  bool get isValid => DateTime.now().isBefore(expireAt);
}

class GoogleTranslateTts {
  static const String _baseUrl = 'https://translate.google.com';
  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  final http.Client _client = http.Client();
  final Random _rng = Random();
  final LinkedHashMap<String, Future<Uint8List>> _cache = LinkedHashMap();
  static const int _maxCacheEntries = 30;
  static final RegExp _lengthPattern = RegExp(r'\d+');
  static final RegExp _sidPattern = RegExp(r'"FdrFJe":"(.*?)"');
  static final RegExp _blPattern = RegExp(r'"cfb2h":"(.*?)"');
  static final RegExp _atPattern = RegExp(r'"SNlM0e":"(.*?)"');

  _WizData? _cachedWiz;
  Future<_WizData>? _pendingWiz;
  int _batchNumber = 0;

  Future<Uint8List> synthesize(String text, {String lang = 'vi'}) {
    final key = '$lang::$text';
    final existing = _cache.remove(key);
    if (existing != null) {
      _cache[key] = existing;
      return existing;
    }

    final future = _synthesizeWithRetry(text, lang).catchError((Object err) {
      _cache.remove(key);
      throw err;
    });
    _cache[key] = future;
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    return future;
  }

  Future<Uint8List> _synthesizeWithRetry(String text, String lang) async {
    const delays = [500, 1500];
    Object? lastError;
    for (var attempt = 0; attempt <= delays.length; attempt++) {
      try {
        final wiz = await _getWiz(forceRefresh: attempt > 0);
        return await _callRpc(wiz, text, lang);
      } catch (e) {
        lastError = e;
        if (attempt < delays.length) {
          await Future<void>.delayed(Duration(milliseconds: delays[attempt]));
        }
      }
    }
    throw lastError ?? Exception('GoogleTranslate TTS failed');
  }

  static const String _wizPrefsKey = 'gt_wiz_cache_v1';

  Future<_WizData> _getWiz({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedWiz != null && _cachedWiz!.isValid) {
      return _cachedWiz!;
    }
    if (!forceRefresh && _cachedWiz == null) {
      final persisted = await _loadPersistedWiz();
      if (persisted != null && persisted.isValid) {
        _cachedWiz = persisted;
        return persisted;
      }
    }
    if (forceRefresh) _cachedWiz = null;
    if (_pendingWiz != null) return _pendingWiz!;

    final future = _fetchWiz().then((wiz) {
      _cachedWiz = wiz;
      _persistWiz(wiz);
      return wiz;
    }).whenComplete(() {
      _pendingWiz = null;
    });
    _pendingWiz = future;
    return future;
  }

  Future<_WizData?> _loadPersistedWiz() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_wizPrefsKey);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final expMs = map['exp'] as int? ?? 0;
      return _WizData(
        sid: (map['sid'] ?? '').toString(),
        bl: (map['bl'] ?? '').toString(),
        at: (map['at'] ?? '').toString(),
        expireAt: DateTime.fromMillisecondsSinceEpoch(expMs),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistWiz(_WizData wiz) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _wizPrefsKey,
        jsonEncode({
          'sid': wiz.sid,
          'bl': wiz.bl,
          'at': wiz.at,
          'exp': wiz.expireAt.millisecondsSinceEpoch,
        }),
      );
    } catch (_) {}
  }

  Future<_WizData> _fetchWiz() async {
    final res = await _client
        .get(Uri.parse(_baseUrl), headers: {'User-Agent': _userAgent})
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      throw Exception('Failed to load Google Translate (${res.statusCode})');
    }
    final body = res.body;
    final start = body.indexOf('WIZ_global_data = {');
    if (start == -1) throw Exception('WIZ_global_data not found');
    final end = body.indexOf('</script>', start);
    final snippet = end == -1 ? body.substring(start) : body.substring(start, end);

    return _WizData(
      sid: _sidPattern.firstMatch(snippet)?.group(1) ?? '',
      bl: _blPattern.firstMatch(snippet)?.group(1) ?? '',
      at: _atPattern.firstMatch(snippet)?.group(1) ?? '',
      expireAt: DateTime.now().add(const Duration(hours: 1)),
    );
  }

  Future<Uint8List> _callRpc(_WizData wiz, String text, String lang) async {
    _batchNumber++;
    final reqId = (_batchNumber * 100000) + 1000 + _rng.nextInt(9000);
    final uri = Uri.parse('$_baseUrl/_/TranslateWebserverUi/data/batchexecute').replace(
      queryParameters: {
        'rpcids': 'jQ1olc',
        'f.sid': wiz.sid,
        'bl': wiz.bl,
        'hl': 'en',
        'soc-app': '1',
        'soc-platform': '1',
        'soc-device': '1',
        '_reqid': reqId.toString(),
        'rt': 'c',
      },
    );

    final innerPayload = jsonEncode([text, lang, null]);
    final fReq = jsonEncode([
      [
        ['jQ1olc', innerPayload, null, 'generic']
      ]
    ]);

    final form = <String, String>{'f.req': fReq};
    if (wiz.at.isNotEmpty) form['at'] = wiz.at;

    final res = await _client
        .post(
          uri,
          headers: {
            'User-Agent': _userAgent,
            'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
          },
          body: form,
        )
        .timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception('GoogleTranslate RPC HTTP ${res.statusCode}');
    }

    final body = res.body;
    final lenMatch = _lengthPattern.firstMatch(body);
    if (lenMatch == null) {
      throw Exception('Unexpected GoogleTranslate response');
    }
    final byteLen = int.parse(lenMatch.group(0)!);
    final jsonStart = lenMatch.end;
    final envelopeStr = body.substring(jsonStart, (jsonStart + byteLen).clamp(jsonStart, body.length));
    final envelopes = jsonDecode(envelopeStr) as List;
    final audioJsonStr = envelopes[0][2] as String?;
    if (audioJsonStr == null) {
      throw Exception('No audio payload from GoogleTranslate');
    }
    final audioList = jsonDecode(audioJsonStr) as List;
    final base64Audio = audioList[0] as String?;
    if (base64Audio == null || base64Audio.isEmpty) {
      throw Exception('Empty audio from GoogleTranslate');
    }
    return base64Decode(base64Audio);
  }

  static int? estimateMp3DurationMs(Uint8List bytes) {
    if (bytes.length < 4) return null;
    var offset = 0;

    if (bytes.length >= 10 &&
        bytes[0] == 0x49 &&
        bytes[1] == 0x44 &&
        bytes[2] == 0x33) {
      final tagSize = ((bytes[6] & 0x7F) << 21) |
          ((bytes[7] & 0x7F) << 14) |
          ((bytes[8] & 0x7F) << 7) |
          (bytes[9] & 0x7F);
      offset = 10 + tagSize;
    }

    const brMpeg1L3 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0];
    const brMpeg2L3 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0];
    const srMpeg1 = [44100, 48000, 32000, 0];
    const srMpeg2 = [22050, 24000, 16000, 0];
    const srMpeg25 = [11025, 12000, 8000, 0];

    var totalMs = 0.0;
    var validFrames = 0;

    while (offset + 4 <= bytes.length) {
      final b0 = bytes[offset];
      final b1 = bytes[offset + 1];
      if (b0 != 0xFF || (b1 & 0xE0) != 0xE0) {
        offset++;
        continue;
      }

      final versionBits = (b1 >> 3) & 0x03;
      final layerBits = (b1 >> 1) & 0x03;
      final b2 = bytes[offset + 2];
      final brIdx = (b2 >> 4) & 0x0F;
      final srIdx = (b2 >> 2) & 0x03;
      final padding = (b2 >> 1) & 0x01;

      if (versionBits == 1 || layerBits != 1 || brIdx == 0 || brIdx == 15 || srIdx == 3) {
        offset++;
        continue;
      }

      final isMpeg1 = versionBits == 3;
      final bitrate = isMpeg1 ? brMpeg1L3[brIdx] : brMpeg2L3[brIdx];
      final sampleRate = isMpeg1
          ? srMpeg1[srIdx]
          : (versionBits == 2 ? srMpeg2[srIdx] : srMpeg25[srIdx]);
      if (bitrate == 0 || sampleRate == 0) {
        offset++;
        continue;
      }

      final frameSize = ((isMpeg1 ? 144 : 72) * bitrate * 1000 ~/ sampleRate) + padding;
      if (frameSize < 4 || offset + frameSize > bytes.length) break;

      final samplesPerFrame = isMpeg1 ? 1152 : 576;
      totalMs += (samplesPerFrame * 1000.0) / sampleRate;
      validFrames++;
      offset += frameSize;
    }

    return validFrames > 0 ? totalMs.round() : null;
  }

  void dispose() {
    _cache.clear();
    _client.close();
  }
}
