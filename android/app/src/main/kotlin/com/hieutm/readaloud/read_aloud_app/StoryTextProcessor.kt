package com.hieutm.readaloud.read_aloud_app

object StoryTextProcessor {
    private val chapterLinePattern = Regex(
        """^[\s【『「《(\[]*(?:(?:quyển|tập|phần|book|vol\.?|volume|part)\s+[^\s,:–—-]+[\s,:–—-]+)*(?:chương|chapter|ch\.|hồi|tiết|đệ|第)\s*(?:thứ\s*)?(?:\d+|[ivxlcdm]+\b|một\b|hai\b|ba\b|bốn\b|năm\b|sáu\b|bảy\b|tám\b|chín\b|mười\b|mở\s*đầu\b|ngoại\s*truyện\b|kết\b|cuối\b|prologue\b|epilogue\b)""",
        RegexOption.IGNORE_CASE
    )

    private val footerLinePattern = Regex(
        """^(?:bình\s*luận(?:\s*\(\d+\))?|viết\s*bình\s*luận|đăng\s*nhập\s*để\s*bình\s*luận|báo\s*lỗi(?:\s*chương)?|báo\s*cáo(?:\s*chương)?|truyện\s*(?:cùng\s*tác\s*giả|liên\s*quan|đề\s*cử|tương\s*tự)|có\s*thể\s*bạn\s*(?:cũng\s*)?thích|đề\s*cử\s*truyện|bạn\s*đang\s*đọc\s*truyện\s*tại\b|chúc\s*bạn\s*đọc\s*truyện\s*vui\s*vẻ|chương\s*(?:trước|sau|tiếp(?:\s*theo)?)|danh\s*sách\s*chương|mục\s*lục|comments?(?:\s*\(\d+\))?|related\s*(?:stories|novels)|report\s*chapter)\b""",
        RegexOption.IGNORE_CASE
    )

    private val invisibleChars = Regex("""[\u200B\uFEFF\u00AD]""")
    private val urlPattern = Regex("""https?://\S+""", RegexOption.IGNORE_CASE)
    private val dividerLinePattern = Regex(
        """^[\s~～*#=_^|\\<>+•·▪▫●○◆◇■□▲△▼▽★☆❖✦✧─━│┃┄┅┆┇┈┉┊┋═║\-–—]+$""",
        RegexOption.MULTILINE
    )
    private val numericTildePattern = Regex("""(\d)\s*[~～]\s*(\d)""")
    private val tildePattern = Regex("""[~～]+""")
    private val inlineDividerPattern = Regex("""([*#=_^|\\─━═\-–—])\1+""")
    private val novelBracketsPattern = Regex("""[【】『』「」《》〈〉〔〕〖〗［］\[\]{}]""")
    private val decorativeUnicodePattern = Regex(
        """[\u2190-\u21FF\u2500-\u25FF\u2600-\u27BF\u2022\u2023\u203B\u2042\u2043\u3003\u301C\u3030\uFE0E\uFE0F\u200D]"""
    )
    private val asciiSymbolsPattern = Regex("""[*#_^|\\<>+=@`]""")
    private val repeatedEndPunctPattern = Regex("""([?!])[?!]+""")
    private val horizontalWsPattern = Regex("""[ \t\u00A0]+""")
    private val spaceBeforePunctPattern = Regex("""\s+([,.;:!?])""")
    private val onlyPunctOrSymbolPattern = Regex("""^[\s\p{P}\p{S}]*$""")
    private val lineSplitPattern = Regex("""\r?\n""")
    private val multiNewlineSplitPattern = Regex("""\r?\n+""")
    private val paddedNewlinePattern = Regex(""" *\r?\n *""")
    private val excessNewlinePattern = Regex("""\n{3,}""")
    private val sentenceSplitPattern = Regex("""(?<=[.!?…])\s+""")

    fun stripEmoji(input: String): String {
        val sb = StringBuilder(input.length)
        var i = 0
        while (i < input.length) {
            val cp = input.codePointAt(i)
            val charCount = Character.charCount(cp)
            val isEmoji = (cp in 0x1F300..0x1FAFF) || (cp in 0x1F1E6..0x1F1FF)
            if (!isEmoji) {
                sb.appendCodePoint(cp)
            }
            i += charCount
        }
        return sb.toString()
    }

    fun trimToChapterStart(texts: List<String>): List<String> {
        if (texts.isEmpty()) return texts
        val maxScan = minOf(texts.size, 30)
        var matchIndex = -1
        var matchLineOffset = -1
        var seenProse = false

        for (i in 0 until maxScan) {
            val raw = texts[i]
            val lines = raw.split(lineSplitPattern)
            var foundInPara = false

            for (j in lines.indices) {
                val line = lines[j].replace(invisibleChars, "").trim()
                if (line.isEmpty()) continue
                if (line.length <= 160 && chapterLinePattern.containsMatchIn(line)) {
                    val hasMoreLines = lines.drop(j + 1).any { it.trim().isNotEmpty() }
                    val hasMoreParas = i + 1 < texts.size && texts.drop(i + 1).any { it.trim().isNotEmpty() }
                    if ((hasMoreLines || hasMoreParas) && !seenProse) {
                        matchIndex = i
                        matchLineOffset = j
                        foundInPara = true
                    }
                    break
                }
            }

            if (!foundInPara && matchIndex != -1 && raw.trim().length >= 120) {
                seenProse = true
                break
            }
        }

        if (matchIndex == -1) return texts
        if (matchLineOffset > 0) {
            val keptFirst = texts[matchIndex]
                .split(lineSplitPattern)
                .drop(matchLineOffset)
                .joinToString("\n")
                .trim()
            return buildList {
                if (keptFirst.isNotEmpty()) add(keptFirst)
                addAll(texts.drop(matchIndex + 1))
            }
        }
        return texts.drop(matchIndex)
    }

    fun trimChapterFooter(texts: List<String>): List<String> {
        if (texts.size < 3) return texts
        var charsSoFar = 0

        for (i in texts.indices) {
            val raw = texts[i]
            val lines = raw.split(lineSplitPattern)
            if (charsSoFar >= 200) {
                for (j in lines.indices) {
                    val line = lines[j].replace(invisibleChars, "").trim()
                    if (line.isEmpty()) continue
                    if (line.length <= 120 && footerLinePattern.containsMatchIn(line)) {
                        if (j > 0) {
                            val keptBefore = lines.take(j).joinToString("\n").trim()
                            return buildList {
                                addAll(texts.take(i))
                                if (keptBefore.isNotEmpty()) add(keptBefore)
                            }
                        }
                        return texts.take(i)
                    }
                }
            }
            charsSoFar += raw.trim().length
        }
        return texts
    }

    fun cleanStorySymbols(text: String): String {
        if (text.isEmpty()) return ""
        var cleaned = stripEmoji(text)
            .replace(urlPattern, "")
            .replace(dividerLinePattern, "")
            .replace(numericTildePattern, "$1 đến $2")
            .replace(tildePattern, "")
            .replace(inlineDividerPattern, " ")
            .replace(novelBracketsPattern, " ")
            .replace(decorativeUnicodePattern, " ")
            .replace(asciiSymbolsPattern, " ")
            .replace(repeatedEndPunctPattern, "$1")
            .replace(horizontalWsPattern, " ")
            .replace(spaceBeforePunctPattern, "$1")
            .replace(paddedNewlinePattern, "\n")
            .replace(excessNewlinePattern, "\n\n")
            .trim()

        if (cleaned.isEmpty() || onlyPunctOrSymbolPattern.matches(cleaned)) return ""
        return cleaned
    }

    fun processBlocks(
        rawBlocks: List<String>,
        trimStart: Boolean,
        trimFooter: Boolean,
        cleanSymbols: Boolean,
        maxChunkChars: Int = 320
    ): List<String> {
        var paragraphs = rawBlocks.map { it.trim() }.filter { it.isNotEmpty() }
        if (trimStart) paragraphs = trimToChapterStart(paragraphs)
        if (trimFooter) paragraphs = trimChapterFooter(paragraphs)
        if (cleanSymbols) {
            paragraphs = paragraphs.map { cleanStorySymbols(it) }.filter { it.isNotEmpty() }
        }

        val chunks = mutableListOf<String>()
        for (para in paragraphs) {
            for (line in para.split(multiNewlineSplitPattern)) {
                val trimmed = line.trim()
                if (trimmed.isEmpty()) continue
                if (trimmed.length <= maxChunkChars) {
                    chunks.add(trimmed)
                } else {
                    chunks.addAll(splitLongParagraph(trimmed, maxChunkChars))
                }
            }
        }
        return chunks
    }

    private fun splitLongParagraph(text: String, maxChars: Int): List<String> {
        val sentences = text.split(sentenceSplitPattern)
        val result = mutableListOf<String>()
        val buffer = StringBuilder()

        for (sentence in sentences) {
            val s = sentence.trim()
            if (s.isEmpty()) continue
            if (buffer.isEmpty()) {
                if (s.length <= maxChars) buffer.append(s)
                else result.addAll(splitByCommaOrSpace(s, maxChars))
            } else if (buffer.length + 1 + s.length <= maxChars) {
                buffer.append(' ').append(s)
            } else {
                result.add(buffer.toString())
                buffer.clear()
                if (s.length <= maxChars) buffer.append(s)
                else result.addAll(splitByCommaOrSpace(s, maxChars))
            }
        }
        if (buffer.isNotEmpty()) result.add(buffer.toString())
        return result
    }

    private fun splitByCommaOrSpace(text: String, maxChars: Int): List<String> {
        val result = mutableListOf<String>()
        var remaining = text
        while (remaining.length > maxChars) {
            var splitAt = remaining.lastIndexOf(", ", maxChars)
            if (splitAt < maxChars / 3) splitAt = remaining.lastIndexOf(' ', maxChars)
            if (splitAt <= 0) splitAt = maxChars
            result.add(remaining.substring(0, splitAt + 1).trim())
            remaining = remaining.substring(splitAt + 1).trim()
        }
        if (remaining.isNotEmpty()) result.add(remaining)
        return result
    }
}
