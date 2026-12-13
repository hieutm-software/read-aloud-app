import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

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
  static const int _maxCacheEntries = 6;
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

  Future<_WizData> _getWiz({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedWiz != null && _cachedWiz!.isValid) {
      return _cachedWiz!;
    }
    if (forceRefresh) _cachedWiz = null;
    if (_pendingWiz != null) return _pendingWiz!;

    final future = _fetchWiz().then((wiz) {
      _cachedWiz = wiz;
      return wiz;
    }).whenComplete(() {
      _pendingWiz = null;
    });
    _pendingWiz = future;
    return future;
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

  void dispose() {
    _cache.clear();
    _client.close();
  }
}
