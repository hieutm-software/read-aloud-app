import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/tts_controller.dart';
import 'theme.dart';

String formatSleepCountdown(Duration d) {
  final totalSec = d.inSeconds.clamp(0, 86400);
  final hours = totalSec ~/ 3600;
  final mins = (totalSec % 3600) ~/ 60;
  final secs = totalSec % 60;
  final mm = mins.toString().padLeft(2, '0');
  final ss = secs.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

void showSleepTimerSheet(BuildContext context, TtsController controller) {
  const presets = [15, 30, 45, 60, 90];
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return ValueListenableBuilder<Duration?>(
        valueListenable: controller.sleepRemainingNotifier,
        builder: (ctx, remaining, _) {
          return Material(
            color: AppTheme.surface,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              side: BorderSide(color: AppTheme.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: AppTheme.border,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.bedtime_rounded, color: AppTheme.accent, size: 22),
                            SizedBox(width: 8),
                            Text(
                              'Hẹn giờ tắt đọc',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.ink,
                              ),
                            ),
                          ],
                        ),
                        if (remaining != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppTheme.accentSoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              formatSleepCountdown(remaining),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.accent,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Tắt'),
                          selected: remaining == null,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            controller.setSleepTimer(null);
                            Navigator.of(ctx).pop();
                          },
                        ),
                        for (final mins in presets)
                          ActionChip(
                            label: Text('$mins phút'),
                            backgroundColor: AppTheme.surface2,
                            side: const BorderSide(color: AppTheme.border),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              controller.setSleepTimer(Duration(minutes: mins));
                              Navigator.of(ctx).pop();
                            },
                          ),
                        if (remaining != null)
                          ActionChip(
                            label: const Text('+10 phút'),
                            backgroundColor: AppTheme.accentSoft,
                            side: const BorderSide(color: AppTheme.accent),
                            labelStyle: const TextStyle(
                              color: AppTheme.accent,
                              fontWeight: FontWeight.w600,
                            ),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              controller.extendSleepTimer(const Duration(minutes: 10));
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class SettingsSheet extends StatelessWidget {
  final TtsController controller;

  const SettingsSheet({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final s = controller.settings;

        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.45,
          maxChildSize: 0.85,
          expand: false,
          builder: (context, scrollController) {
            return Material(
              color: AppTheme.surface,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                side: BorderSide(color: AppTheme.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: AppTheme.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Cài đặt VocaBook',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.ink,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: AppTheme.inkMuted),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  _buildSlider(
                    label: 'Tốc độ đọc',
                    valueText: '${s.speechRate.toStringAsFixed(2)}×',
                    value: s.speechRate,
                    min: 0.6,
                    max: 3.0,
                    divisions: 48,
                    onChanged: (v) => controller.updateSettings(
                      s.copyWith(speechRate: double.parse(v.toStringAsFixed(2))),
                      debounceSave: true,
                    ),
                  ),
                  _buildSlider(
                    label: 'Cỡ chữ khung đọc',
                    valueText: '${s.readerFontSize.round()} px',
                    value: s.readerFontSize,
                    min: 14,
                    max: 26,
                    divisions: 12,
                    onChanged: (v) => controller.updateSettings(
                      s.copyWith(readerFontSize: v),
                      debounceSave: true,
                    ),
                  ),

                  const Divider(color: AppTheme.border, height: 26),

                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Lọc ký hiệu đọc truyện', style: TextStyle(fontSize: 14.5)),
                    subtitle: const Text(
                      'Bỏ ~, *, ***, 【】, emoji; giữ 10~20 → 10 đến 20',
                      style: TextStyle(fontSize: 12.5, color: AppTheme.inkMuted),
                    ),
                    value: s.cleanStorySymbols,
                    onChanged: (v) => controller.updateSettings(
                      s.copyWith(cleanStorySymbols: v),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Bắt đầu từ tiêu đề chương & cắt đuôi', style: TextStyle(fontSize: 14.5)),
                    subtitle: const Text(
                      'Bỏ quảng cáo đầu trang và bình luận cuối chương',
                      style: TextStyle(fontSize: 12.5, color: AppTheme.inkMuted),
                    ),
                    value: s.startFromChapter,
                    onChanged: (v) => controller.updateSettings(
                      s.copyWith(startFromChapter: v),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tự động chuyển chương tiếp theo', style: TextStyle(fontSize: 14.5)),
                    subtitle: const Text(
                      'Đọc hết chương sẽ tự sang chương mới và đọc tiếp',
                      style: TextStyle(fontSize: 12.5, color: AppTheme.inkMuted),
                    ),
                    value: s.autoNextChapter,
                    onChanged: (v) => controller.updateSettings(
                      s.copyWith(autoNextChapter: v),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Giữ màn hình sáng khi đang đọc', style: TextStyle(fontSize: 14.5)),
                    value: s.keepScreenOn,
                    onChanged: (v) => controller.updateSettings(
                      s.copyWith(keepScreenOn: v),
                    ),
                  ),
                  ValueListenableBuilder<Duration?>(
                    valueListenable: controller.sleepRemainingNotifier,
                    builder: (context, remaining, _) {
                      final active = remaining != null;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          active ? Icons.bedtime_rounded : Icons.bedtime_outlined,
                          color: active ? AppTheme.accent : AppTheme.inkMuted,
                        ),
                        title: const Text('Hẹn giờ tắt đọc', style: TextStyle(fontSize: 14.5)),
                        subtitle: Text(
                          active
                              ? 'Tự dừng sau ${formatSleepCountdown(remaining)}'
                              : 'Đang tắt',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: active ? AppTheme.accent : AppTheme.inkMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.inkMuted),
                        onTap: () => showSleepTimerSheet(context, controller),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSlider({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 14, color: AppTheme.ink)),
            Text(
              valueText,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.accent,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
