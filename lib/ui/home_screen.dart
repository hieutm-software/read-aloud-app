import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_settings.dart';
import '../core/overlay_bridge.dart';
import 'theme.dart';

class _VoiceOption {
  final String name;
  final String locale;
  const _VoiceOption(this.name, this.locale);
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final FlutterTts _testTts = FlutterTts();
  AppSettings _settings = const AppSettings();
  OverlayStatus _status = const OverlayStatus();
  List<_VoiceOption> _voices = const [];
  bool _showPermissionsExpanded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _testTts.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
    }
  }

  Future<void> _initAll() async {
    _settings = await AppSettings.load();
    await OverlayBridge.syncSettings(_settings);
    await _loadVoices();
    await _refreshStatus();
  }

  Future<void> _loadVoices() async {
    try {
      final raw = await _testTts.getVoices;
      if (raw is List) {
        final list = <_VoiceOption>[];
        for (final item in raw) {
          if (item is Map) {
            final name = item['name']?.toString() ?? '';
            final locale = item['locale']?.toString() ?? '';
            if (name.isNotEmpty && locale.toLowerCase().startsWith('vi')) {
              list.add(_VoiceOption(name, locale));
            }
          }
        }
        list.sort((a, b) => a.name.compareTo(b.name));
        if (mounted) setState(() => _voices = list);
      }
    } catch (_) {}
  }

  Future<void> _refreshStatus() async {
    final s = await OverlayBridge.getStatus();
    if (!mounted) return;
    setState(() {
      _status = s;
      // Sync speed back if changed directly from the floating overlay pill
      if (s.speechRate != null && (s.speechRate! - _settings.speechRate).abs() > 0.01) {
        _settings = _settings.copyWith(speechRate: s.speechRate);
        _settings.save();
      }
    });
  }

  Future<void> _updateSettings(AppSettings next) async {
    setState(() => _settings = next);
    await next.save();
    await OverlayBridge.syncSettings(next);
  }

  Future<void> _toggleOverlay() async {
    if (!_status.overlayPermission) {
      await OverlayBridge.requestOverlayPermission();
      return;
    }
    if (!_status.accessibilityEnabled) {
      await OverlayBridge.openAccessibilitySettings();
      return;
    }
    await OverlayBridge.setOverlayVisible(!_status.overlayVisible);
    await _refreshStatus();
  }

  Future<void> _speakSample() async {
    await _testTts.stop();
    await _testTts.setSpeechRate((_settings.speechRate * 0.5).clamp(0.25, 1.5));
    await _testTts.setPitch(_settings.pitch.clamp(0.5, 2.0));
    if (_settings.selectedVoiceName != null && _settings.selectedVoiceLocale != null) {
      await _testTts.setVoice({
        'name': _settings.selectedVoiceName!,
        'locale': _settings.selectedVoiceLocale!,
      });
    } else {
      await _testTts.setLanguage('vi-VN');
    }
    await _testTts.speak('Chương một: Giọng đọc truyện đã sẵn sàng trên điện thoại của bạn.');
  }

  @override
  Widget build(BuildContext context) {
    final ready = _status.ready;
    final active = _status.overlayVisible;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 32),
          children: [
            _buildHeader(active),
            const SizedBox(height: 18),
            _buildHeroCard(ready: ready, active: active),
            const SizedBox(height: 18),
            _buildPermissionsSection(ready),
            const SizedBox(height: 22),
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 10),
              child: Text(
                'Giọng đọc & bộ lọc truyện',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.inkMuted,
                ),
              ),
            ),
            _buildSettingsCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(bool active) {
    return Row(
      children: [
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'VocaBook',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: AppTheme.ink,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Nghe truyện nổi trên trình duyệt · Không cần quyền mạng',
                style: TextStyle(fontSize: 12.5, color: AppTheme.inkMuted),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: active ? AppTheme.accent.withValues(alpha: 0.14) : AppTheme.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? AppTheme.accent.withValues(alpha: 0.45) : AppTheme.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active ? AppTheme.accent : AppTheme.inkMuted,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                active ? 'Đang chạy' : 'Đang tắt',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: active ? AppTheme.accent : AppTheme.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHeroCard({required bool ready, required bool active}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: active ? AppTheme.accent.withValues(alpha: 0.65) : AppTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            active ? 'Thanh nổi đã sẵn sàng trên màn hình' : 'Bật thanh nổi đọc truyện',
            style: const TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Mở chương truyện trên Brave hoặc Chrome, sau đó chạm nút ▶ trên thanh nổi để nghe, tự cuộn trang và tự sang chương mới.',
            style: TextStyle(fontSize: 13, color: AppTheme.inkMuted, height: 1.5),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: active ? AppTheme.surface2 : AppTheme.accent,
                foregroundColor: active ? AppTheme.danger : AppTheme.accentInk,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: _toggleOverlay,
              icon: Icon(
                active ? Icons.visibility_off_rounded : Icons.play_arrow_rounded,
                size: 22,
              ),
              label: Text(
                !ready
                    ? 'Cấp đủ 2 quyền bên dưới để bật'
                    : (active ? 'Tắt thanh nổi đọc truyện' : 'Bật thanh nổi đọc truyện'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionsSection(bool ready) {
    if (ready && !_showPermissionsExpanded) {
      return InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _showPermissionsExpanded = true),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.accent.withValues(alpha: 0.35)),
          ),
          child: const Row(
            children: [
              Icon(Icons.verified_user_rounded, size: 19, color: AppTheme.accent),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Đã cấp đủ quyền nổi & Trợ năng (chỉ đọc trình duyệt)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.ink),
                ),
              ),
              Icon(Icons.expand_more_rounded, size: 20, color: AppTheme.inkMuted),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Quyền hệ thống (cần cấp 1 lần)',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.inkMuted,
                ),
              ),
              if (ready)
                InkWell(
                  onTap: () => setState(() => _showPermissionsExpanded = false),
                  child: const Text(
                    'Thu gọn',
                    style: TextStyle(fontSize: 12.5, color: AppTheme.accent),
                  ),
                ),
            ],
          ),
        ),
        _buildPermissionCard(
          title: '1. Hiển thị trên ứng dụng khác',
          subtitle: 'Hiện thanh điều khiển nổi trên Brave / Chrome',
          granted: _status.overlayPermission,
          onTap: OverlayBridge.requestOverlayPermission,
        ),
        const SizedBox(height: 10),
        _buildPermissionCard(
          title: '2. Trợ năng (VocaBook Đọc Truyện)',
          subtitle: 'Đọc văn bản trên trình duyệt, tự cuộn & chuyển chương',
          granted: _status.accessibilityEnabled,
          onTap: OverlayBridge.openAccessibilitySettings,
          extraActionLabel: _status.accessibilityEnabled
              ? null
              : 'Android 13+ bị khóa? Mở Thông tin app → ⋮ → Cho phép cài đặt bị hạn chế',
          onExtraAction: OverlayBridge.openAppDetails,
        ),
      ],
    );
  }

  Widget _buildSettingsCard() {
    return Material(
      color: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AppTheme.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          if (_voices.isNotEmpty) ...[
            const Text('Giọng đọc tiếng Việt', style: TextStyle(fontSize: 13, color: AppTheme.inkMuted)),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: _voices.any((v) => v.name == _settings.selectedVoiceName)
                  ? _settings.selectedVoiceName
                  : '',
              dropdownColor: AppTheme.surface2,
              items: [
                const DropdownMenuItem(value: '', child: Text('Mặc định hệ thống (vi-VN)')),
                ..._voices.map(
                  (v) => DropdownMenuItem(
                    value: v.name,
                    child: Text(v.name, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
              onChanged: (val) {
                if (val == null || val.isEmpty) {
                  _updateSettings(_settings.copyWith(clearVoice: true));
                } else {
                  final v = _voices.firstWhere((e) => e.name == val);
                  _updateSettings(_settings.copyWith(
                    selectedVoiceName: v.name,
                    selectedVoiceLocale: v.locale,
                  ));
                }
              },
            ),
            const SizedBox(height: 14),
          ],

          _buildSlider(
            label: 'Tốc độ đọc',
            valueText: '${_settings.speechRate.toStringAsFixed(2)}×',
            value: _settings.speechRate,
            min: 0.6,
            max: 2.2,
            divisions: 32,
            onChanged: (v) => _updateSettings(
              _settings.copyWith(speechRate: double.parse(v.toStringAsFixed(2))),
            ),
          ),
          _buildSlider(
            label: 'Cao độ giọng (Pitch)',
            valueText: _settings.pitch.toStringAsFixed(2),
            value: _settings.pitch,
            min: 0.7,
            max: 1.5,
            divisions: 16,
            onChanged: (v) => _updateSettings(
              _settings.copyWith(pitch: double.parse(v.toStringAsFixed(2))),
            ),
          ),

          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.accent,
                side: const BorderSide(color: AppTheme.border),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: _speakSample,
              icon: const Icon(Icons.volume_up_rounded, size: 18),
              label: const Text('Nghe thử giọng'),
            ),
          ),

          const Divider(color: AppTheme.border, height: 24),

          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lọc ký hiệu đọc truyện', style: TextStyle(fontSize: 14.5)),
            subtitle: const Text(
              'Bỏ ~, *, ***, 【】, emoji; giữ 10~20 → 10 đến 20',
              style: TextStyle(fontSize: 12.5, color: AppTheme.inkMuted),
            ),
            value: _settings.cleanStorySymbols,
            onChanged: (v) => _updateSettings(_settings.copyWith(cleanStorySymbols: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bắt đầu từ tiêu đề chương & cắt đuôi', style: TextStyle(fontSize: 14.5)),
            subtitle: const Text(
              'Bỏ quảng cáo đầu trang và bình luận cuối chương',
              style: TextStyle(fontSize: 12.5, color: AppTheme.inkMuted),
            ),
            value: _settings.startFromChapter,
            onChanged: (v) => _updateSettings(_settings.copyWith(startFromChapter: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tự động cuộn trang khi đọc hết màn hình', style: TextStyle(fontSize: 14.5)),
            value: _settings.autoScroll,
            onChanged: (v) => _updateSettings(_settings.copyWith(autoScroll: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tự động bấm nút Chương tiếp', style: TextStyle(fontSize: 14.5)),
            subtitle: const Text(
              'Cuộn hết chương tự tìm và bấm Chương tiếp trên trình duyệt',
              style: TextStyle(fontSize: 12.5, color: AppTheme.inkMuted),
            ),
            value: _settings.autoNextChapter,
            onChanged: (v) => _updateSettings(_settings.copyWith(autoNextChapter: v)),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildPermissionCard({
    required String title,
    required String subtitle,
    required bool granted,
    required VoidCallback onTap,
    String? extraActionLabel,
    VoidCallback? onExtraAction,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: granted ? AppTheme.accent.withValues(alpha: 0.4) : AppTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                granted ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                color: granted ? AppTheme.accent : AppTheme.inkMuted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(fontSize: 12.5, color: AppTheme.inkMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: onTap,
                child: Text(granted ? 'Đã bật' : 'Mở cài đặt'),
              ),
            ],
          ),
          if (extraActionLabel != null && onExtraAction != null) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: onExtraAction,
              child: Text(
                extraActionLabel,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.accent,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ],
      ),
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
