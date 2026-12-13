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

  final double speechRate;
  final bool cleanStorySymbols;
  final bool startFromChapter;
  final bool autoNextChapter;
  final bool keepScreenOn;
  final double readerFontSize;
  final String lastUrl;
  final String lastReadUrl;
  final int lastReadIndex;
  final List<BookmarkItem> bookmarks;

  const AppSettings({
    this.speechRate = 2.0,
    this.cleanStorySymbols = true,
    this.startFromChapter = true,
    this.autoNextChapter = true,
    this.keepScreenOn = true,
    this.readerFontSize = 18.0,
    this.lastUrl = defaultHomeUrl,
    this.lastReadUrl = '',
    this.lastReadIndex = 0,
    this.bookmarks = defaultBookmarks,
  });

  AppSettings copyWith({
    double? speechRate,
    bool? cleanStorySymbols,
    bool? startFromChapter,
    bool? autoNextChapter,
    bool? keepScreenOn,
    double? readerFontSize,
    String? lastUrl,
    String? lastReadUrl,
    int? lastReadIndex,
    List<BookmarkItem>? bookmarks,
  }) {
    return AppSettings(
      speechRate: speechRate ?? this.speechRate,
      cleanStorySymbols: cleanStorySymbols ?? this.cleanStorySymbols,
      startFromChapter: startFromChapter ?? this.startFromChapter,
      autoNextChapter: autoNextChapter ?? this.autoNextChapter,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      readerFontSize: readerFontSize ?? this.readerFontSize,
      lastUrl: lastUrl ?? this.lastUrl,
      lastReadUrl: lastReadUrl ?? this.lastReadUrl,
      lastReadIndex: lastReadIndex ?? this.lastReadIndex,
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
      speechRate: prefs.getDouble('speechRate') ?? 2.0,
      cleanStorySymbols: prefs.getBool('cleanStorySymbols') ?? true,
      startFromChapter: prefs.getBool('startFromChapter') ?? true,
      autoNextChapter: prefs.getBool('autoNextChapter') ?? true,
      keepScreenOn: prefs.getBool('keepScreenOn') ?? true,
      readerFontSize: prefs.getDouble('readerFontSize') ?? 18.0,
      lastUrl: prefs.getString('lastUrl') ?? defaultHomeUrl,
      lastReadUrl: prefs.getString('lastReadUrl') ?? '',
      lastReadIndex: prefs.getInt('lastReadIndex') ?? 0,
      bookmarks: bookmarks,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('speechRate', speechRate);
    await prefs.setBool('cleanStorySymbols', cleanStorySymbols);
    await prefs.setBool('startFromChapter', startFromChapter);
    await prefs.setBool('autoNextChapter', autoNextChapter);
    await prefs.setBool('keepScreenOn', keepScreenOn);
    await prefs.setDouble('readerFontSize', readerFontSize);
    await prefs.setString('lastUrl', lastUrl);
    await prefs.setString('lastReadUrl', lastReadUrl);
    await prefs.setInt('lastReadIndex', lastReadIndex);
    await prefs.setString(
      'bookmarks',
      jsonEncode(bookmarks.map((b) => b.toJson()).toList()),
    );
  }
}
