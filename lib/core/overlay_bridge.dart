import 'package:flutter/services.dart';

import 'app_settings.dart';

class OverlayStatus {
  final bool overlayPermission;
  final bool accessibilityEnabled;
  final bool overlayVisible;
  final bool isPlaying;
  final double? speechRate;

  const OverlayStatus({
    this.overlayPermission = false,
    this.accessibilityEnabled = false,
    this.overlayVisible = false,
    this.isPlaying = false,
    this.speechRate,
  });

  bool get ready => overlayPermission && accessibilityEnabled;
}

class OverlayBridge {
  static const _channel = MethodChannel('com.hieutm.readaloud/overlay');

  static Future<OverlayStatus> getStatus() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getStatus');
      if (raw == null) return const OverlayStatus();
      final rateRaw = raw['speechRate'];
      final rate = rateRaw is num && rateRaw > 0 ? rateRaw.toDouble() : null;
      return OverlayStatus(
        overlayPermission: raw['overlayPermission'] == true,
        accessibilityEnabled: raw['accessibilityEnabled'] == true,
        overlayVisible: raw['overlayVisible'] == true,
        isPlaying: raw['isPlaying'] == true,
        speechRate: rate,
      );
    } catch (_) {
      return const OverlayStatus();
    }
  }

  static Future<void> requestOverlayPermission() async {
    await _channel.invokeMethod('requestOverlayPermission');
  }

  static Future<void> openAccessibilitySettings() async {
    await _channel.invokeMethod('openAccessibilitySettings');
  }

  static Future<void> openAppDetails() async {
    await _channel.invokeMethod('openAppDetails');
  }

  static Future<bool> setOverlayVisible(bool visible) async {
    final ok = await _channel.invokeMethod<bool>(
      'setOverlayVisible',
      {'visible': visible},
    );
    return ok == true;
  }

  static Future<void> syncSettings(AppSettings s) async {
    try {
      await _channel.invokeMethod('syncSettings', {
        'speechRate': s.speechRate,
        'pitch': s.pitch,
        'cleanStorySymbols': s.cleanStorySymbols,
        'startFromChapter': s.startFromChapter,
        'autoScroll': s.autoScroll,
        'autoNextChapter': s.autoNextChapter,
        'selectedVoiceName': s.selectedVoiceName ?? '',
      });
    } catch (_) {}
  }
}
