import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class BookmarkItem {
  final String title;
  final String url;

  const BookmarkItem({required this.title, required this.url});

  Map<String, dynamic> toJson() => {'title': title, 'url': url};

  factory BookmarkItem.fromJson(Map<String, dynamic> json) => BookmarkItem(
        title: (json['title'] ?? '').toString(),
        url: (json['url'] ?? '').toString(),
      );
}

class AppSettings {
  static const String defaultHomeUrl = 'https://dichtienghoa.net/';

  static const List<BookmarkItem> defaultBookmarks = [
    BookmarkItem(title: 'Dịch Tiếng Hoa', url: 'https://dichtienghoa.net/'),
  ];

  final bool useGoogleTranslate;
  final double speechRate;
  final double pitch;
  final bool cleanStorySymbols;
  final bool startFromChapter;
  final bool autoNextChapter;
  final String nextChapterSelector;
  final bool keepScreenOn;
  final double readerFontSize;
  final String lastUrl;
  final String? selectedVoiceName;
  final String? selectedVoiceLocale;
  final List<BookmarkItem> bookmarks;

  const AppSettings({
    this.useGoogleTranslate = true,
    this.speechRate = 1.0,
    this.pitch = 1.0,
    this.cleanStorySymbols = true,
    this.startFromChapter = true,
    this.autoNextChapter = true,
    this.nextChapterSelector = '',
    this.keepScreenOn = true,
    this.readerFontSize = 18.0,
    this.lastUrl = defaultHomeUrl,
    this.selectedVoiceName,
    this.selectedVoiceLocale,
    this.bookmarks = defaultBookmarks,
  });

  AppSettings copyWith({
    bool? useGoogleTranslate,
    double? speechRate,
    double? pitch,
    bool? cleanStorySymbols,
    bool? startFromChapter,
    bool? autoNextChapter,
    String? nextChapterSelector,
    bool? keepScreenOn,
    double? readerFontSize,
    String? lastUrl,
    String? selectedVoiceName,
    String? selectedVoiceLocale,
    List<BookmarkItem>? bookmarks,
    bool clearVoice = false,
  }) {
    return AppSettings(
      useGoogleTranslate: useGoogleTranslate ?? this.useGoogleTranslate,
      speechRate: speechRate ?? this.speechRate,
      pitch: pitch ?? this.pitch,
      cleanStorySymbols: cleanStorySymbols ?? this.cleanStorySymbols,
      startFromChapter: startFromChapter ?? this.startFromChapter,
      autoNextChapter: autoNextChapter ?? this.autoNextChapter,
      nextChapterSelector: nextChapterSelector ?? this.nextChapterSelector,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      readerFontSize: readerFontSize ?? this.readerFontSize,
      lastUrl: lastUrl ?? this.lastUrl,
      selectedVoiceName: clearVoice ? null : (selectedVoiceName ?? this.selectedVoiceName),
      selectedVoiceLocale: clearVoice ? null : (selectedVoiceLocale ?? this.selectedVoiceLocale),
      bookmarks: bookmarks ?? this.bookmarks,
    );
  }

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    List<BookmarkItem> bookmarks = defaultBookmarks;
    final rawBm = prefs.getString('bookmarks');
    if (rawBm != null && rawBm.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawBm);
        if (decoded is List) {
          bookmarks = decoded
              .whereType<Map<String, dynamic>>()
              .map(BookmarkItem.fromJson)
              .where((b) => b.url.isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }

    return AppSettings(
      useGoogleTranslate: prefs.getBool('useGoogleTranslate') ?? true,
      speechRate: prefs.getDouble('speechRate') ?? 1.0,
      pitch: prefs.getDouble('pitch') ?? 1.0,
      cleanStorySymbols: prefs.getBool('cleanStorySymbols') ?? true,
      startFromChapter: prefs.getBool('startFromChapter') ?? true,
      autoNextChapter: prefs.getBool('autoNextChapter') ?? true,
      nextChapterSelector: prefs.getString('nextChapterSelector') ?? '',
      keepScreenOn: prefs.getBool('keepScreenOn') ?? true,
      readerFontSize: prefs.getDouble('readerFontSize') ?? 18.0,
      lastUrl: prefs.getString('lastUrl') ?? defaultHomeUrl,
      selectedVoiceName: prefs.getString('selectedVoiceName'),
      selectedVoiceLocale: prefs.getString('selectedVoiceLocale'),
      bookmarks: bookmarks,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('useGoogleTranslate', useGoogleTranslate);
    await prefs.setDouble('speechRate', speechRate);
    await prefs.setDouble('pitch', pitch);
    await prefs.setBool('cleanStorySymbols', cleanStorySymbols);
    await prefs.setBool('startFromChapter', startFromChapter);
    await prefs.setBool('autoNextChapter', autoNextChapter);
    await prefs.setString('nextChapterSelector', nextChapterSelector);
    await prefs.setBool('keepScreenOn', keepScreenOn);
    await prefs.setDouble('readerFontSize', readerFontSize);
    await prefs.setString('lastUrl', lastUrl);
    await prefs.setString(
      'bookmarks',
      jsonEncode(bookmarks.map((b) => b.toJson()).toList()),
    );
    if (selectedVoiceName != null && selectedVoiceLocale != null) {
      await prefs.setString('selectedVoiceName', selectedVoiceName!);
      await prefs.setString('selectedVoiceLocale', selectedVoiceLocale!);
    } else {
      await prefs.remove('selectedVoiceName');
      await prefs.remove('selectedVoiceLocale');
    }
  }
}
