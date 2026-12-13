import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  final double speechRate;
  final double pitch;
  final bool cleanStorySymbols;
  final bool startFromChapter;
  final bool autoScroll;
  final bool autoNextChapter;
  final String? selectedVoiceName;
  final String? selectedVoiceLocale;

  const AppSettings({
    this.speechRate = 1.0,
    this.pitch = 1.0,
    this.cleanStorySymbols = true,
    this.startFromChapter = true,
    this.autoScroll = true,
    this.autoNextChapter = true,
    this.selectedVoiceName,
    this.selectedVoiceLocale,
  });

  AppSettings copyWith({
    double? speechRate,
    double? pitch,
    bool? cleanStorySymbols,
    bool? startFromChapter,
    bool? autoScroll,
    bool? autoNextChapter,
    String? selectedVoiceName,
    String? selectedVoiceLocale,
    bool clearVoice = false,
  }) {
    return AppSettings(
      speechRate: speechRate ?? this.speechRate,
      pitch: pitch ?? this.pitch,
      cleanStorySymbols: cleanStorySymbols ?? this.cleanStorySymbols,
      startFromChapter: startFromChapter ?? this.startFromChapter,
      autoScroll: autoScroll ?? this.autoScroll,
      autoNextChapter: autoNextChapter ?? this.autoNextChapter,
      selectedVoiceName: clearVoice ? null : (selectedVoiceName ?? this.selectedVoiceName),
      selectedVoiceLocale: clearVoice ? null : (selectedVoiceLocale ?? this.selectedVoiceLocale),
    );
  }

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppSettings(
      speechRate: prefs.getDouble('speechRate') ?? 1.0,
      pitch: prefs.getDouble('pitch') ?? 1.0,
      cleanStorySymbols: prefs.getBool('cleanStorySymbols') ?? true,
      startFromChapter: prefs.getBool('startFromChapter') ?? true,
      autoScroll: prefs.getBool('autoScroll') ?? true,
      autoNextChapter: prefs.getBool('autoNextChapter') ?? true,
      selectedVoiceName: prefs.getString('selectedVoiceName'),
      selectedVoiceLocale: prefs.getString('selectedVoiceLocale'),
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('speechRate', speechRate);
    await prefs.setDouble('pitch', pitch);
    await prefs.setBool('cleanStorySymbols', cleanStorySymbols);
    await prefs.setBool('startFromChapter', startFromChapter);
    await prefs.setBool('autoScroll', autoScroll);
    await prefs.setBool('autoNextChapter', autoNextChapter);
    if (selectedVoiceName != null && selectedVoiceLocale != null) {
      await prefs.setString('selectedVoiceName', selectedVoiceName!);
      await prefs.setString('selectedVoiceLocale', selectedVoiceLocale!);
    } else {
      await prefs.remove('selectedVoiceName');
      await prefs.remove('selectedVoiceLocale');
    }
  }
}
