class StoryTextProcessor {
  static final RegExp _chapterLinePattern = RegExp(
    r'^[\s【『「《(\[]*(?:(?:quyển|tập|phần|book|vol\.?|volume|part)\s+[^\s,:–—-]+[\s,:–—-]+)*(?:chương|chapter|ch\.|hồi|tiết|đệ|第)\s*(?:thứ\s*)?(?:\d+|[ivxlcdm]+\b|một\b|hai\b|ba\b|bốn\b|năm\b|sáu\b|bảy\b|tám\b|chín\b|mười\b|mở\s*đầu\b|ngoại\s*truyện\b|kết\b|cuối\b|prologue\b|epilogue\b)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _footerLinePattern = RegExp(
    r'^(?:bình\s*luận(?:\s*\(\d+\))?|viết\s*bình\s*luận|đăng\s*nhập\s*để\s*bình\s*luận|báo\s*lỗi(?:\s*chương)?|báo\s*cáo(?:\s*chương)?|truyện\s*(?:cùng\s*tác\s*giả|liên\s*quan|đề\s*cử|tương\s*tự)|có\s*thể\s*bạn\s*(?:cũng\s*)?thích|đề\s*cử\s*truyện|bạn\s*đang\s*đọc\s*truyện\s*tại\b|chúc\s*bạn\s*đọc\s*truyện\s*vui\s*vẻ|chương\s*(?:trước|sau|tiếp(?:\s*theo)?)|danh\s*sách\s*chương|mục\s*lục|comments?(?:\s*\(\d+\))?|related\s*(?:stories|novels)|report\s*chapter)\b',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _invisibleChars = RegExp(r'[\u200B\uFEFF\u00AD]');
  static final RegExp _urlPattern = RegExp(r'https?://\S+', caseSensitive: false);
  static final RegExp _dividerLinePattern = RegExp(
    r'^[\s~～*#=_^|\\<>+•·▪▫●○◆◇■□▲△▼▽★☆❖✦✧─━│┃┄┅┆┇┈┉┊┋═║\-–—]+$',
    multiLine: true,
  );
  static final RegExp _numericTildePattern = RegExp(r'(\d)\s*[~～]\s*(\d)');
  static final RegExp _tildePattern = RegExp(r'[~～]+');
  static final RegExp _inlineDividerPattern = RegExp(r'([*#=_^|\\─━═\-–—])\1+');
  static final RegExp _novelBracketsPattern = RegExp(r'[【】『』「」《》〈〉〔〕〖〗［］\[\]{}]');
  static final RegExp _emojiPattern = RegExp(
    r'[\u{1F300}-\u{1FAFF}\u{1F1E6}-\u{1F1FF}]',
    unicode: true,
  );
  static final RegExp _emojiJoinersPattern = RegExp(r'[\uFE0E\uFE0F\u200D]');
  static final RegExp _decorativeUnicodePattern = RegExp(
    r'[\u2190-\u21FF\u2500-\u25FF\u2600-\u27BF\u2022\u2023\u203B\u2042\u2043\u3003\u301C\u3030]',
  );
  static final RegExp _asciiSymbolsPattern = RegExp(r'[*#_^|\\<>+=@`]');
  static final RegExp _repeatedEndPunctPattern = RegExp(r'([?!])[?!]+');
  static final RegExp _horizontalWsPattern = RegExp(r'[ \t\u00A0]+');
  static final RegExp _spaceBeforePunctPattern = RegExp(r'\s+([,.;:!?])');
  static final RegExp _onlyPunctOrSymbolPattern = RegExp(r'^[\s\p{P}\p{S}]*$', unicode: true);
  static final RegExp _lineSplitPattern = RegExp(r'\r?\n');
  static final RegExp _multiNewlinePattern = RegExp(r'\r?\n+');
  static final RegExp _paddedNewlinePattern = RegExp(r' *\r?\n *');
  static final RegExp _excessNewlinePattern = RegExp(r'\n{3,}');
  static final RegExp _sentenceSplitPattern = RegExp(r'(?<=[.!?…]["”’)\]]*)\s+');
  static final RegExp _trailingWordCharPattern = RegExp(r'[\p{L}\p{N})”"’]$', unicode: true);

  static List<String> trimToChapterStart(List<String> texts) {
    if (texts.isEmpty) return texts;
    final maxScan = texts.length < 30 ? texts.length : 30;
    var matchIndex = -1;
    var matchLineOffset = -1;
    var seenProse = false;

    for (var i = 0; i < maxScan; i++) {
      final raw = texts[i];
      final lines = raw.split(_lineSplitPattern);
      var foundInPara = false;

      for (var j = 0; j < lines.length; j++) {
        final line = lines[j].replaceAll(_invisibleChars, '').trim();
        if (line.isEmpty) continue;
        if (line.length <= 160 && _chapterLinePattern.hasMatch(line)) {
          final hasMoreLines = lines.skip(j + 1).any((l) => l.trim().isNotEmpty);
          final hasMoreParas = i + 1 < texts.length &&
              texts.skip(i + 1).any((p) => p.trim().isNotEmpty);
          if ((hasMoreLines || hasMoreParas) && !seenProse) {
            matchIndex = i;
            matchLineOffset = j;
            foundInPara = true;
          }
          break;
        }
      }

      if (!foundInPara && matchIndex != -1 && raw.trim().length >= 120) {
        seenProse = true;
        break;
      }
    }

    if (matchIndex == -1) return texts;
    if (matchLineOffset > 0) {
      final keptFirst = texts[matchIndex]
          .split(_lineSplitPattern)
          .skip(matchLineOffset)
          .join('\n')
          .trim();
      return [
        if (keptFirst.isNotEmpty) keptFirst,
        ...texts.skip(matchIndex + 1),
      ];
    }
    return texts.sublist(matchIndex);
  }

  static List<String> trimChapterFooter(List<String> texts) {
    if (texts.length < 3) return texts;
    var charsSoFar = 0;

    for (var i = 0; i < texts.length; i++) {
      final raw = texts[i];
      final lines = raw.split(_lineSplitPattern);
      if (charsSoFar >= 200) {
        for (var j = 0; j < lines.length; j++) {
          final line = lines[j].replaceAll(_invisibleChars, '').trim();
          if (line.isEmpty) continue;
          if (line.length <= 120 && _footerLinePattern.hasMatch(line)) {
            if (j > 0) {
              final keptBefore = lines.take(j).join('\n').trim();
              return [
                ...texts.take(i),
                if (keptBefore.isNotEmpty) keptBefore,
              ];
            }
            return texts.sublist(0, i);
          }
        }
      }
      charsSoFar += raw.trim().length;
    }
    return texts;
  }

  static String cleanStorySymbols(String text, {bool isVietnamese = true}) {
    if (text.isEmpty) return '';
    final cleaned = text
        .replaceAll(_urlPattern, '')
        .replaceAll(_dividerLinePattern, '')
        .replaceAllMapped(
          _numericTildePattern,
          (m) => isVietnamese ? '${m[1]} đến ${m[2]}' : '${m[1]} - ${m[2]}',
        )
        .replaceAll(_tildePattern, '')
        .replaceAll(_inlineDividerPattern, ' ')
        .replaceAll(_novelBracketsPattern, ' ')
        .replaceAll(_emojiPattern, '')
        .replaceAll(_emojiJoinersPattern, '')
        .replaceAll(_decorativeUnicodePattern, ' ')
        .replaceAll(_asciiSymbolsPattern, ' ')
        .replaceAllMapped(_repeatedEndPunctPattern, (m) => m[1]!)
        .replaceAll(_horizontalWsPattern, ' ')
        .replaceAllMapped(_spaceBeforePunctPattern, (m) => m[1]!)
        .replaceAll(_paddedNewlinePattern, '\n')
        .replaceAll(_excessNewlinePattern, '\n\n')
        .trim();

    if (cleaned.isEmpty || _onlyPunctOrSymbolPattern.hasMatch(cleaned)) {
      return '';
    }
    return cleaned;
  }

  static List<String> processChapter(
    List<String> rawParagraphs, {
    bool startFromChapter = true,
    bool cleanSymbols = true,
    int maxChunkChars = 195,
  }) {
    var paragraphs = rawParagraphs
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();

    if (startFromChapter) {
      paragraphs = trimToChapterStart(paragraphs);
      paragraphs = trimChapterFooter(paragraphs);
    }

    if (cleanSymbols) {
      paragraphs = paragraphs
          .map((p) => cleanStorySymbols(p))
          .where((p) => p.isNotEmpty)
          .toList();
    }

    // Flatten to clean lines and ensure natural sentence-ending punctuation
    final lines = <String>[];
    for (final para in paragraphs) {
      for (final line in para.split(_multiNewlinePattern)) {
        var trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        if (_trailingWordCharPattern.hasMatch(trimmed)) {
          trimmed = '$trimmed.';
        }
        lines.add(trimmed);
      }
    }

    // Pack short consecutive paragraphs together up to maxChunkChars for smooth, continuous speech
    final chunks = <String>[];
    final pending = StringBuffer();

    void flushPending() {
      if (pending.isNotEmpty) {
        chunks.add(pending.toString());
        pending.clear();
      }
    }

    for (final line in lines) {
      if (line.length <= maxChunkChars) {
        if (pending.isEmpty) {
          pending.write(line);
        } else if (pending.length + 1 + line.length <= maxChunkChars) {
          pending.write('\n');
          pending.write(line);
        } else {
          flushPending();
          pending.write(line);
        }
      } else {
        flushPending();
        chunks.addAll(_splitLongParagraph(line, maxChunkChars));
      }
    }
    flushPending();
    return chunks;
  }

  static List<String> _splitLongParagraph(String text, int maxChars) {
    final sentences = text.split(_sentenceSplitPattern);
    final result = <String>[];
    var buffer = StringBuffer();

    for (final sentence in sentences) {
      final s = sentence.trim();
      if (s.isEmpty) continue;
      if (buffer.isEmpty) {
        if (s.length <= maxChars) {
          buffer.write(s);
        } else {
          result.addAll(_splitByCommaOrSpace(s, maxChars));
        }
      } else if (buffer.length + 1 + s.length <= maxChars) {
        buffer.write(' ');
        buffer.write(s);
      } else {
        result.add(buffer.toString());
        buffer = StringBuffer();
        if (s.length <= maxChars) {
          buffer.write(s);
        } else {
          result.addAll(_splitByCommaOrSpace(s, maxChars));
        }
      }
    }
    if (buffer.isNotEmpty) result.add(buffer.toString());
    return result;
  }

  static List<String> _splitByCommaOrSpace(String text, int maxChars) {
    final result = <String>[];
    var remaining = text.trim();
    while (remaining.length > maxChars) {
      // Aim for balanced halves instead of a full chunk + tiny awkward orphan tail
      final partsNeeded = (remaining.length / maxChars).ceil();
      final ideal = (remaining.length / partsNeeded).ceil().clamp(maxChars ~/ 2, maxChars);

      var splitAt = _findNearestDelimiter(remaining, ideal, maxChars, const ['; ', ': ', ' — ', ' - ', ', ']);
      if (splitAt <= 0) {
        splitAt = _findNearestDelimiter(remaining, ideal, maxChars, const [' ']);
      }
      if (splitAt <= 0) splitAt = maxChars;

      result.add(remaining.substring(0, splitAt).trim());
      remaining = remaining.substring(splitAt).trim();
    }
    if (remaining.isNotEmpty) result.add(remaining);
    return result;
  }

  static int _findNearestDelimiter(String text, int ideal, int maxChars, List<String> delimiters) {
    var bestPos = -1;
    var bestDist = 1 << 30;
    final minPos = (maxChars * 0.35).floor();

    for (final delim in delimiters) {
      var searchFrom = minPos;
      while (searchFrom < maxChars) {
        final idx = text.indexOf(delim, searchFrom);
        if (idx == -1 || idx + delim.length > maxChars) break;
        final cut = idx + delim.length;
        final dist = (cut - ideal).abs();
        if (dist < bestDist) {
          bestDist = dist;
          bestPos = cut;
        }
        searchFrom = idx + 1;
      }
      if (bestPos != -1) return bestPos;
    }
    return -1;
  }
}
