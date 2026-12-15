import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/app_settings.dart';
import '../core/page_extractor_js.dart';
import '../core/story_text_processor.dart';
import '../core/tts_controller.dart';
import 'settings_sheet.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const String _chromeUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static final RegExp _trailingZeros = RegExp(r'\.?0+$');

  final TtsController _tts = TtsController();
  late final WebViewController _webController;
  final TextEditingController _urlCtrl = TextEditingController();
  final FocusNode _urlFocusNode = FocusNode();
  final ScrollController _readerScrollCtrl = ScrollController();
  final Map<int, GlobalKey> _chunkKeys = {};

  bool _showReader = false;
  bool _pageLoading = false;
  bool _pendingAutoRead = false;
  int _lastScrolledIndex = -1;
  String _currentUrl = AppSettings.defaultHomeUrl;
  String _currentTitle = 'VocaBook';

  @override
  void initState() {
    super.initState();
    _urlFocusNode.addListener(() {
      if (_urlFocusNode.hasFocus) {
        _urlCtrl.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _urlCtrl.text.length,
        );
      } else {
        _urlCtrl.text = _currentUrl;
      }
    });
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_chromeUserAgent)
      ..setBackgroundColor(AppTheme.bg)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            if (!mounted) return;
            final prevBase = _currentUrl.split('#').first;
            final nextBase = url.split('#').first;
            if (prevBase != nextBase && !_pendingAutoRead && _tts.chunks.isNotEmpty) {
              _tts.stop(clearQueue: true);
            }
            setState(() {
              _pageLoading = true;
              _currentUrl = url;
              if (!_urlFocusNode.hasFocus) _urlCtrl.text = url;
            });
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            final title = await _webController.getTitle() ?? url;
            if (!mounted) return;
            setState(() {
              _pageLoading = false;
              _currentUrl = url;
              _currentTitle = title;
              if (!_urlFocusNode.hasFocus) _urlCtrl.text = url;
            });
            _tts.saveLastUrl(url);
            if (_pendingAutoRead) {
              _pendingAutoRead = false;
              await Future<void>.delayed(const Duration(milliseconds: 650));
              if (mounted && _tts.state == PlaybackState.loading) {
                await _extractAndStartReading();
              }
            }
          },
          onWebResourceError: (err) {
            if (!mounted) return;
            if (err.isForMainFrame ?? false) {
              setState(() => _pageLoading = false);
            }
          },
        ),
      );

    _tts.onChapterCompleted = _handleChapterCompleted;
    _tts.onNextChapterRequested = _goToNextChapter;
    _tts.onPlaybackError = _showToast;
    _tts.addListener(_onTtsChanged);
    _initApp();
  }

  Future<void> _initApp() async {
    await _tts.init();
    final rawStart = _tts.settings.lastUrl.isNotEmpty
        ? _tts.settings.lastUrl
        : AppSettings.defaultHomeUrl;
    final parsed = Uri.tryParse(rawStart);
    final startUri = (parsed != null && (parsed.scheme == 'https' || parsed.scheme == 'http'))
        ? parsed
        : Uri.parse(AppSettings.defaultHomeUrl);
    _urlCtrl.text = startUri.toString();
    _currentUrl = startUri.toString();
    await _webController.loadRequest(startUri);
    if (mounted) setState(() {});
  }

  void _onTtsChanged() {
    if (!mounted) return;
    setState(() {});
    _scrollToCurrentChunk();
  }

  void _scrollToCurrentChunk({bool force = false}) {
    if (!_showReader || _tts.chunks.isEmpty || !_readerScrollCtrl.hasClients) return;
    if (!force && _tts.currentIndex == _lastScrolledIndex) return;
    final targetIdx = _tts.currentIndex;
    _lastScrolledIndex = targetIdx;

    final ctx = _chunkKeys[targetIdx]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: 0.28,
      );
      return;
    }

    final maxExtent = _readerScrollCtrl.position.maxScrollExtent;
    if (maxExtent <= 0) return;
    final ratio = _tts.chunks.length <= 1 ? 0.0 : targetIdx / (_tts.chunks.length - 1);
    final approx = (maxExtent * ratio).clamp(0.0, maxExtent);
    _readerScrollCtrl
        .animateTo(
          approx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        )
        .then((_) {
      if (!mounted || !_showReader || _tts.currentIndex != targetIdx) return;
      final refinedCtx = _chunkKeys[targetIdx]?.currentContext;
      if (refinedCtx != null && refinedCtx.mounted) {
        Scrollable.ensureVisible(
          refinedCtx,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: 0.28,
        );
      }
    });
  }

  @override
  void dispose() {
    _tts.removeListener(_onTtsChanged);
    _tts.dispose();
    _urlFocusNode.dispose();
    _urlCtrl.dispose();
    _readerScrollCtrl.dispose();
    super.dispose();
  }

  void _navigateToInput(String rawInput) {
    final input = rawInput.trim();
    if (input.isEmpty) return;
    FocusScope.of(context).unfocus();

    final looksLikeUrl = !input.contains(' ') &&
        (input.startsWith('http://') ||
            input.startsWith('https://') ||
            input.contains('.'));

    final candidate = looksLikeUrl
        ? (input.startsWith('http://') || input.startsWith('https://')
            ? input
            : 'https://$input')
        : 'https://www.google.com/search?q=${Uri.encodeComponent(input)}';
    final parsed = Uri.tryParse(candidate);
    final targetUri = (parsed != null && (parsed.scheme == 'https' || parsed.scheme == 'http'))
        ? parsed
        : Uri.parse('https://www.google.com/search?q=${Uri.encodeComponent(input)}');

    _pendingAutoRead = false;
    setState(() => _showReader = false);
    _webController.loadRequest(targetUri);
  }

  Future<void> _extractAndStartReading() async {
    _tts.setLoading();
    try {
      final rawResult = await _webController.runJavaScriptReturningResult(
        PageExtractorJs.extractParagraphsJs,
      );
      final decoded = _decodeJsJson(rawResult);
      if (decoded is! Map) {
        await _tts.stop();
        _showToast('Không đọc được nội dung trang này.');
        return;
      }

      final rawParas = (decoded['paragraphs'] as List? ?? const [])
          .map((e) => e.toString())
          .toList();

      final chunks = StoryTextProcessor.processChapter(
        rawParas,
        startFromChapter: _tts.settings.startFromChapter,
        cleanSymbols: _tts.settings.cleanStorySymbols,
        maxChunkChars: 195,
      );

      if (chunks.isEmpty) {
        await _tts.stop();
        _showToast('Không tìm thấy nội dung truyện trên trang này.');
        return;
      }

      final baseUrl = _currentUrl.split('#').first;
      final savedIndex = (_tts.settings.lastReadUrl == baseUrl &&
              _tts.settings.lastReadIndex > 0 &&
              _tts.settings.lastReadIndex < chunks.length - 1)
          ? _tts.settings.lastReadIndex
          : 0;

      _chunkKeys.clear();
      _lastScrolledIndex = -1;
      setState(() => _showReader = true);
      if (savedIndex > 0) {
        _showToast('Tiếp tục từ đoạn ${savedIndex + 1}/${chunks.length}');
      }
      await _tts.loadAndPlay(chunks, startIndex: savedIndex, chapterUrl: baseUrl);
    } catch (e) {
      await _tts.stop();
      _showToast('Lỗi đọc trang: $e');
    }
  }

  Future<void> _handleChapterCompleted() async {
    if (!_tts.settings.autoNextChapter) return;
    await _goToNextChapter();
  }

  Future<void> _goToNextChapter() async {
    try {
      final rawResult = await _webController.runJavaScriptReturningResult(
        PageExtractorJs.findNextChapterJs,
      );
      final decoded = _decodeJsJson(rawResult);
      if (decoded is! Map) {
        await _tts.stop();
        _showToast('Không tìm thấy nút Chương tiếp theo.');
        return;
      }

      final action = decoded['action']?.toString();
      if (action == 'navigate' && decoded['url'] != null) {
        final nextUri = Uri.tryParse(decoded['url'].toString());
        if (nextUri == null || (nextUri.scheme != 'https' && nextUri.scheme != 'http')) {
          await _tts.stop();
          return;
        }
        _pendingAutoRead = true;
        _tts.setLoading();
        await _webController.loadRequest(nextUri);
      } else if (action == 'click') {
        _tts.setLoading();
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        if (mounted && _tts.state == PlaybackState.loading) {
          await _extractAndStartReading();
        }
      } else {
        await _tts.stop();
      }
    } catch (e) {
      await _tts.stop();
      _showToast('Không thể chuyển chương: $e');
    }
  }

  dynamic _decodeJsJson(Object raw) {
    if (raw is String) {
      dynamic parsed = jsonDecode(raw);
      if (parsed is String) parsed = jsonDecode(parsed);
      return parsed;
    }
    return raw;
  }

  void _showToast(String msg) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: AppTheme.ink, fontSize: 13.5)),
        backgroundColor: AppTheme.surface2,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppTheme.border),
        ),
      ),
    );
  }

  void _cycleSpeed() {
    HapticFeedback.selectionClick();
    const presets = [1.0, 1.25, 1.5, 1.75, 2.0, 2.5];
    final current = _tts.settings.speechRate;
    final next = presets.firstWhere(
      (p) => p > current + 0.01,
      orElse: () => presets.first,
    );
    _tts.updateSettings(
      _tts.settings.copyWith(speechRate: next),
    );
  }

  String _formatSpeed(double rate) {
    final s = rate.toStringAsFixed(2).replaceFirst(_trailingZeros, '');
    return '$s×';
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SettingsSheet(controller: _tts),
    );
  }

  void _openBookmarks() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final bookmarks = _tts.settings.bookmarks;
            final alreadySaved = bookmarks.any((b) => b.url == _currentUrl);

            return Material(
              color: AppTheme.surface,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                side: BorderSide(color: AppTheme.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(top: 12, bottom: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Dấu trang truyện',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: alreadySaved
                                ? null
                                : () async {
                                    final updated = [
                                      BookmarkItem(
                                        title: _currentTitle.isNotEmpty
                                            ? _currentTitle
                                            : _currentUrl,
                                        url: _currentUrl,
                                      ),
                                      ...bookmarks,
                                    ];
                                    await _tts.updateSettings(
                                      _tts.settings.copyWith(bookmarks: updated),
                                    );
                                    setSheetState(() {});
                                  },
                            icon: Icon(
                              alreadySaved ? Icons.bookmark_added : Icons.bookmark_add_outlined,
                              size: 18,
                            ),
                            label: Text(alreadySaved ? 'Đã lưu' : 'Lưu trang này'),
                          ),
                        ],
                      ),
                    ),
                    const Divider(color: AppTheme.border, height: 1),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(ctx).size.height * 0.5,
                      ),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: bookmarks.length,
                        itemBuilder: (ctx, index) {
                          final item = bookmarks[index];
                          return ListTile(
                            leading: const Icon(Icons.public_rounded, color: AppTheme.accent),
                            title: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              item.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: AppTheme.inkMuted),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, color: AppTheme.inkMuted, size: 20),
                              onPressed: () async {
                                final updated = List<BookmarkItem>.from(bookmarks)
                                  ..removeAt(index);
                                await _tts.updateSettings(
                                  _tts.settings.copyWith(bookmarks: updated),
                                );
                                setSheetState(() {});
                              },
                            ),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              _navigateToInput(item.url);
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPlaying = _tts.state == PlaybackState.playing;
    final isPaused = _tts.state == PlaybackState.paused;
    final isLoading = _tts.state == PlaybackState.loading;
    final percent = (_tts.progress * 100).round();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_showReader) {
          setState(() => _showReader = false);
          return;
        }
        if (await _webController.canGoBack()) {
          await _webController.goBack();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _buildBrowserBar(),
              if (_pageLoading)
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: AppTheme.accent,
                  backgroundColor: AppTheme.border,
                ),
              Expanded(
                child: IndexedStack(
                  index: _showReader ? 1 : 0,
                  children: [
                    ExcludeFocus(
                      excluding: _showReader,
                      child: WebViewWidget(controller: _webController),
                    ),
                    ExcludeFocus(
                      excluding: !_showReader,
                      child: _buildReaderPane(),
                    ),
                  ],
                ),
              ),
              _buildTransportDock(
                isPlaying: isPlaying,
                isPaused: isPaused,
                isLoading: isLoading,
                percent: percent,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBrowserBar() {
    const compactBtn = BoxConstraints.tightFor(width: 36, height: 36);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Quay lại',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 17),
            color: AppTheme.inkMuted,
            padding: EdgeInsets.zero,
            constraints: compactBtn,
            onPressed: () async {
              if (_showReader) {
                setState(() => _showReader = false);
              } else if (await _webController.canGoBack()) {
                await _webController.goBack();
              }
            },
          ),
          const SizedBox(width: 2),
          Expanded(
            child: SizedBox(
              height: 38,
              child: TextField(
                controller: _urlCtrl,
                focusNode: _urlFocusNode,
                style: const TextStyle(fontSize: 13, color: AppTheme.ink),
                textInputAction: TextInputAction.go,
                onTapOutside: (_) => _urlFocusNode.unfocus(),
                onSubmitted: _navigateToInput,
                decoration: InputDecoration(
                  hintText: 'Nhập link hoặc tìm truyện...',
                  hintStyle: const TextStyle(color: AppTheme.inkMuted, fontSize: 13),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 0),
                  filled: true,
                  fillColor: AppTheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: const BorderSide(color: AppTheme.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: const BorderSide(color: AppTheme.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: const BorderSide(color: AppTheme.accent, width: 1.2),
                  ),
                  suffixIconConstraints: const BoxConstraints.tightFor(width: 34, height: 34),
                  suffixIcon: IconButton(
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.refresh_rounded, size: 17, color: AppTheme.inkMuted),
                    onPressed: () => _webController.reload(),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Dấu trang',
            icon: const Icon(Icons.bookmarks_rounded, size: 19, color: AppTheme.inkMuted),
            padding: EdgeInsets.zero,
            constraints: compactBtn,
            onPressed: _openBookmarks,
          ),
          IconButton(
            tooltip: _showReader ? 'Xem trang web' : 'Khung đọc Audio',
            icon: Icon(
              _showReader ? Icons.language_rounded : Icons.menu_book_rounded,
              size: 20,
              color: _showReader ? AppTheme.accent : AppTheme.inkMuted,
            ),
            padding: EdgeInsets.zero,
            constraints: compactBtn,
            onPressed: () {
              _urlFocusNode.unfocus();
              setState(() => _showReader = !_showReader);
              if (_showReader) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _scrollToCurrentChunk(force: true);
                });
              }
            },
          ),
          ValueListenableBuilder<Duration?>(
            valueListenable: _tts.sleepRemainingNotifier,
            builder: (context, remaining, _) {
              final active = remaining != null;
              return IconButton(
                tooltip: active
                    ? 'Hẹn giờ: ${formatSleepCountdown(remaining)}'
                    : 'Hẹn giờ tắt đọc',
                padding: EdgeInsets.zero,
                constraints: compactBtn,
                icon: active
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.bedtime_rounded, size: 16, color: AppTheme.accent),
                          Text(
                            '${(remaining.inSeconds / 60).ceil()}p',
                            style: const TextStyle(
                              fontSize: 9.5,
                              height: 1.0,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.accent,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      )
                    : const Icon(Icons.bedtime_outlined, size: 19, color: AppTheme.inkMuted),
                onPressed: () {
                  _urlFocusNode.unfocus();
                  showSleepTimerSheet(context, _tts);
                },
              );
            },
          ),
          IconButton(
            tooltip: 'Cài đặt',
            icon: const Icon(Icons.tune_rounded, size: 20, color: AppTheme.inkMuted),
            padding: EdgeInsets.zero,
            constraints: compactBtn,
            onPressed: _openSettings,
          ),
        ],
      ),
    );
  }

  Widget _buildReaderPane() {
    final chunks = _tts.chunks;
    if (chunks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.headphones_rounded, size: 48, color: AppTheme.inkMuted),
              const SizedBox(height: 12),
              const Text(
                'Mở một chương truyện trên trình duyệt rồi bấm nút ▶ bên dưới để nghe.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.inkMuted, fontSize: 15, height: 1.5),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => setState(() => _showReader = false),
                icon: const Icon(Icons.language_rounded),
                label: const Text('Quay lại trình duyệt'),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppTheme.border)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Đoạn ${_tts.currentIndex + 1} / ${chunks.length}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkMuted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                GestureDetector(
                  onTap: () => _scrollToCurrentChunk(force: true),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.my_location_rounded, size: 14, color: AppTheme.accent),
                      SizedBox(width: 4),
                      Text(
                        'Về câu đang đọc',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _readerScrollCtrl,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
              itemCount: chunks.length,
              itemBuilder: (context, index) {
                final isActive = index == _tts.currentIndex;
                final itemKey = _chunkKeys.putIfAbsent(index, GlobalKey.new);
                return GestureDetector(
                  key: itemKey,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _tts.seekTo(index);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    decoration: BoxDecoration(
                      color: isActive ? AppTheme.accentSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border(
                        left: BorderSide(
                          color: isActive ? AppTheme.accent : Colors.transparent,
                          width: 3,
                        ),
                      ),
                    ),
                    child: Text(
                      chunks[index],
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: _tts.settings.readerFontSize,
                        height: 1.7,
                        color: isActive ? AppTheme.accentSoftInk : AppTheme.inkSoft,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransportDock({
    required bool isPlaying,
    required bool isPaused,
    required bool isLoading,
    required int percent,
  }) {
    final hasChunks = _tts.chunks.isNotEmpty;
    final canStop = isPlaying || isPaused || isLoading;

    return FocusScope(
      canRequestFocus: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: AppTheme.border),
          boxShadow: const [
            BoxShadow(color: Color(0x55000000), blurRadius: 16, offset: Offset(0, 6)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasChunks)
                LinearProgressIndicator(
                  value: _tts.progress,
                  minHeight: 2,
                  color: AppTheme.accent,
                  backgroundColor: AppTheme.surface2,
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 52,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          focusColor: Colors.transparent,
                          onTap: _cycleSpeed,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppTheme.surface2,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _formatSpeed(_tts.settings.speechRate),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.ink,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Lùi câu',
                            icon: const Icon(Icons.fast_rewind_rounded, size: 24),
                            color: AppTheme.inkMuted,
                            disabledColor: AppTheme.inkMuted.withValues(alpha: 0.35),
                            focusColor: Colors.transparent,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
                            onPressed: hasChunks
                                ? () {
                                    HapticFeedback.selectionClick();
                                    _tts.rewind();
                                  }
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: AppTheme.accent.withValues(alpha: 0.22),
                                  blurRadius: 12,
                                ),
                              ],
                            ),
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                padding: EdgeInsets.zero,
                                shape: const CircleBorder(),
                                backgroundColor: AppTheme.accent,
                                foregroundColor: AppTheme.accentInk,
                              ).copyWith(
                                overlayColor: WidgetStateProperty.resolveWith((states) {
                                  if (states.contains(WidgetState.pressed)) {
                                    return AppTheme.accentInk.withValues(alpha: 0.12);
                                  }
                                  return Colors.transparent;
                                }),
                              ),
                              onPressed: isLoading
                                  ? null
                                  : () {
                                      HapticFeedback.lightImpact();
                                      _urlFocusNode.unfocus();
                                      if (isPlaying) {
                                        _tts.pause();
                                      } else if (isPaused && hasChunks) {
                                        _tts.resume();
                                      } else {
                                        _extractAndStartReading();
                                      }
                                    },
                              child: isLoading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: AppTheme.accentInk,
                                      ),
                                    )
                                  : Icon(
                                      isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                      size: 28,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Dừng đọc',
                            icon: const Icon(Icons.stop_rounded, size: 24),
                            color: AppTheme.inkMuted,
                            disabledColor: AppTheme.inkMuted.withValues(alpha: 0.35),
                            focusColor: Colors.transparent,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
                            onPressed: canStop
                                ? () {
                                    HapticFeedback.selectionClick();
                                    _pendingAutoRead = false;
                                    _tts.stop(resetSavedPosition: true);
                                  }
                                : null,
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Tua câu',
                            icon: const Icon(Icons.fast_forward_rounded, size: 24),
                            color: AppTheme.inkMuted,
                            disabledColor: AppTheme.inkMuted.withValues(alpha: 0.35),
                            focusColor: Colors.transparent,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
                            onPressed: hasChunks
                                ? () {
                                    HapticFeedback.selectionClick();
                                    _tts.forward();
                                  }
                                : null,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          hasChunks ? '$percent%' : '0%',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.inkMuted,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
