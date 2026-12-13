package com.hieutm.readaloud.read_aloud_app

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Context
import android.graphics.Path
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Toast
import java.util.Locale
import java.util.UUID

class ReadAloudAccessibilityService : AccessibilityService(), TextToSpeech.OnInitListener {

    companion object {
        const val PREFS_NAME = "read_aloud_native_prefs"
        private val ALLOWED_BROWSER_PACKAGES = setOf(
            "com.brave.browser",
            "com.android.chrome",
            "org.mozilla.firefox",
            "com.microsoft.emmx",
            "com.opera.browser",
            "com.kiwibrowser.browser",
            "com.lemurbrowser.exts",
            "com.sec.android.app.sbrowser"
        )
        @Volatile
        var instance: ReadAloudAccessibilityService? = null
            private set
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var overlay: FloatingOverlayManager? = null
    private var wakeLock: PowerManager.WakeLock? = null

    private var isPlaying = false
    private var isFirstScreenOfChapter = true
    private var currentQueue = mutableListOf<String>()
    private var currentIndex = 0
    private val spokenHistory = LinkedHashSet<String>()
    private var emptyScrollCount = 0
    private var sessionToken = 0

    // Settings
    private var speechRate = 1.0f
    private var pitch = 1.0f
    private var cleanSymbols = true
    private var startFromChapter = true
    private var autoScroll = true
    private var autoNextChapter = true
    private var selectedVoiceName = ""

    private val nextChapterStrongPattern = Regex(
        """^(?:chương\s*(?:tiếp(?:\s*theo)?|sau|kế(?:\s*tiếp)?)|tập\s*(?:tiếp(?:\s*theo)?|sau)|next\s*chapter|next\s*ch\.?)(?:\s*[»›>→]+)?$""",
        RegexOption.IGNORE_CASE
    )
    private val nextChapterLoosePattern = Regex(
        """(?:chương\s*(?:tiếp|sau|kế)|tập\s*(?:tiếp|sau)|next\s*chapter)""",
        RegexOption.IGNORE_CASE
    )
    private val prevChapterPattern = Regex(
        """(?:chương\s*trước|tập\s*trước|prev(?:ious)?|quay\s*lại|mục\s*lục|danh\s*sách)""",
        RegexOption.IGNORE_CASE
    )
    private val fingerprintStripPattern = Regex("""[\s\p{P}\p{S}]+""")

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        loadSettings()
        tts = TextToSpeech(this, this)
        overlay = FloatingOverlayManager(
            context = this,
            onPlayPause = { togglePlayPause() },
            onStop = { stopReading() },
            onNextChapter = { triggerNextChapter(autoResume = true) },
            onCycleSpeed = { cycleSpeed() },
            onClose = { stopReading() }
        )
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "VocaBook::ReadingWakeLock")
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            ttsReady = true
            applyTtsSettings()
            tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {}
                override fun onDone(utteranceId: String?) {
                    mainHandler.post { onChunkDone() }
                }
                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    mainHandler.post { onChunkDone() }
                }
            })
        }
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // On-demand reading triggered by floating overlay button.
    }

    override fun onInterrupt() {
        stopReading()
    }

    override fun onDestroy() {
        stopReading()
        overlay?.hide()
        tts?.shutdown()
        instance = null
        super.onDestroy()
    }

    fun isOverlayVisible(): Boolean = overlay?.isVisible == true
    fun isCurrentlyPlaying(): Boolean = isPlaying
    fun currentSpeechRate(): Float = speechRate

    fun setOverlayVisible(visible: Boolean): Boolean {
        val mgr = overlay ?: return false
        return if (visible) {
            val ok = mgr.show()
            if (ok) mgr.updateState(isPlaying, speechRate)
            ok
        } else {
            stopReading()
            mgr.hide()
            true
        }
    }

    fun loadSettings() {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        speechRate = prefs.getFloat("speechRate", 1.0f).coerceIn(0.5f, 2.5f)
        pitch = prefs.getFloat("pitch", 1.0f).coerceIn(0.5f, 2.0f)
        cleanSymbols = prefs.getBoolean("cleanStorySymbols", true)
        startFromChapter = prefs.getBoolean("startFromChapter", true)
        autoScroll = prefs.getBoolean("autoScroll", true)
        autoNextChapter = prefs.getBoolean("autoNextChapter", true)
        selectedVoiceName = prefs.getString("selectedVoiceName", "") ?: ""
        applyTtsSettings()
        mainHandler.post { overlay?.updateState(isPlaying, speechRate) }
    }

    private fun applyTtsSettings() {
        val engine = tts ?: return
        if (!ttsReady) return
        engine.setSpeechRate(speechRate)
        engine.setPitch(pitch)
        if (selectedVoiceName.isNotEmpty()) {
            val voice = engine.voices?.firstOrNull { it.name == selectedVoiceName }
            if (voice != null) {
                engine.voice = voice
                return
            }
        }
        engine.language = Locale("vi", "VN")
    }

    private fun cycleSpeed() {
        val presets = listOf(1.0f, 1.15f, 1.25f, 1.4f, 1.6f, 1.8f)
        val next = presets.firstOrNull { it > speechRate + 0.02f } ?: presets.first()
        speechRate = next
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putFloat("speechRate", speechRate)
            .apply()
        applyTtsSettings()
        overlay?.updateState(isPlaying, speechRate)
        if (isPlaying && currentIndex in currentQueue.indices) {
            speakCurrentChunk()
        }
    }

    private fun togglePlayPause() {
        if (isPlaying) {
            pauseReading()
        } else {
            if (currentQueue.isNotEmpty() && currentIndex < currentQueue.size) {
                resumeReading()
            } else {
                startReadingCurrentScreen(resetChapter = true)
            }
        }
    }

    private fun startReadingCurrentScreen(resetChapter: Boolean) {
        if (!ttsReady) {
            Toast.makeText(this, "TTS chưa sẵn sàng, thử lại sau 1 giây", Toast.LENGTH_SHORT).show()
            return
        }
        val activeRoot = findReadableRoot()
        if (activeRoot == null) {
            Toast.makeText(this, "Hãy mở trang truyện trên Brave/Chrome trước", Toast.LENGTH_SHORT).show()
            return
        }

        if (resetChapter) {
            spokenHistory.clear()
            isFirstScreenOfChapter = true
            emptyScrollCount = 0
        }

        val rawBlocks = extractVisibleTextBlocks(activeRoot)
        val processed = StoryTextProcessor.processBlocks(
            rawBlocks = rawBlocks,
            trimStart = isFirstScreenOfChapter && startFromChapter,
            trimFooter = startFromChapter,
            cleanSymbols = cleanSymbols
        )
        val newChunks = processed.filter { chunk ->
            val fp = fingerprint(chunk)
            fp.isNotEmpty() && !spokenHistory.contains(fp)
        }

        if (newChunks.isEmpty()) {
            if (resetChapter) {
                Toast.makeText(this, "Không tìm thấy nội dung truyện trên màn hình", Toast.LENGTH_SHORT).show()
                stopReading()
            } else {
                emptyScrollCount++
                if (emptyScrollCount >= 2) {
                    if (autoNextChapter) {
                        triggerNextChapter(autoResume = true)
                    } else {
                        stopReading()
                    }
                } else {
                    scrollForwardAndRead()
                }
            }
            return
        }

        isFirstScreenOfChapter = false
        emptyScrollCount = 0
        currentQueue = newChunks.toMutableList()
        currentIndex = 0
        isPlaying = true
        acquireWakeLock()
        overlay?.updateState(true, speechRate)
        speakCurrentChunk()
    }

    private fun speakCurrentChunk() {
        if (!isPlaying || currentIndex !in currentQueue.indices) return
        val text = currentQueue[currentIndex]
        val fp = fingerprint(text)
        if (fp.isNotEmpty()) {
            spokenHistory.add(fp)
            if (spokenHistory.size > 200) {
                val it = spokenHistory.iterator()
                if (it.hasNext()) { it.next(); it.remove() }
            }
        }
        val uttId = "${sessionToken}_${UUID.randomUUID()}"
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, uttId)
    }

    private fun onChunkDone() {
        if (!isPlaying) return
        if (currentIndex + 1 < currentQueue.size) {
            currentIndex++
            speakCurrentChunk()
        } else if (autoScroll) {
            scrollForwardAndRead()
        } else if (autoNextChapter) {
            triggerNextChapter(autoResume = true)
        } else {
            stopReading()
        }
    }

    private fun scrollForwardAndRead() {
        val token = sessionToken
        val root = findReadableRoot()
        if (root == null) {
            stopReading()
            return
        }
        val scrolled = tryScrollNode(root)
        if (!scrolled) {
            performSwipeUpGesture()
        }
        mainHandler.postDelayed({
            if (isPlaying && token == sessionToken) {
                startReadingCurrentScreen(resetChapter = false)
            }
        }, 750)
    }

    private fun triggerNextChapter(autoResume: Boolean) {
        val token = ++sessionToken
        tts?.stop()
        val root = findReadableRoot()
        if (root == null) {
            Toast.makeText(this, "Không đọc được màn hình hiện tại", Toast.LENGTH_SHORT).show()
            stopReading()
            return
        }
        val nextNode = findNextChapterNode(root)
        if (nextNode == null) {
            Toast.makeText(this, "Không tìm thấy nút Chương tiếp", Toast.LENGTH_SHORT).show()
            stopReading()
            return
        }

        var clicked = nextNode.performAction(AccessibilityNodeInfo.ACTION_CLICK)
        if (!clicked) {
            val rect = Rect()
            nextNode.getBoundsInScreen(rect)
            if (!rect.isEmpty) {
                performTapGesture(rect.centerX().toFloat(), rect.centerY().toFloat())
                clicked = true
            }
        }

        if (!clicked) {
            stopReading()
            return
        }

        if (autoResume) {
            isPlaying = true
            overlay?.updateState(true, speechRate)
            mainHandler.postDelayed({
                if (isPlaying && token == sessionToken) {
                    startReadingCurrentScreen(resetChapter = true)
                }
            }, 2200)
        } else {
            stopReading()
        }
    }

    private fun pauseReading() {
        isPlaying = false
        sessionToken++
        tts?.stop()
        releaseWakeLock()
        overlay?.updateState(false, speechRate)
    }

    private fun resumeReading() {
        isPlaying = true
        sessionToken++
        acquireWakeLock()
        overlay?.updateState(true, speechRate)
        speakCurrentChunk()
    }

    fun stopReading() {
        isPlaying = false
        sessionToken++
        currentQueue.clear()
        currentIndex = 0
        tts?.stop()
        releaseWakeLock()
        overlay?.updateState(false, speechRate)
    }

    private fun findReadableRoot(): AccessibilityNodeInfo? {
        val active = rootInActiveWindow
        val activePkg = active?.packageName?.toString()
        if (active != null && activePkg in ALLOWED_BROWSER_PACKAGES) {
            return active
        }
        for (win in windows) {
            val root = win.root ?: continue
            val pkg = root.packageName?.toString() ?: continue
            if (pkg in ALLOWED_BROWSER_PACKAGES) {
                return root
            }
        }
        return null
    }

    private fun extractVisibleTextBlocks(root: AccessibilityNodeInfo): List<String> {
        val blocks = mutableListOf<String>()
        val dm = resources.displayMetrics
        val minTop = (dm.heightPixels * 0.08).toInt()
        val maxBottom = (dm.heightPixels * 0.96).toInt()

        fun walk(node: AccessibilityNodeInfo?, depth: Int) {
            if (node == null || depth > 45 || !node.isVisibleToUser || node.isPassword) return
            val cls = node.className?.toString() ?: ""
            // Skip browser URL bar / search inputs / password fields
            if (cls.endsWith("EditText")) return

            val rect = Rect()
            node.getBoundsInScreen(rect)
            val inReadingArea = rect.bottom > minTop && rect.top < maxBottom

            val text = node.text?.toString()?.trim() ?: ""
            if (inReadingArea && text.length >= 2 && node.childCount == 0) {
                // Avoid short browser UI chrome buttons (like single icons or tab counts)
                val isShortButton = (cls.endsWith("Button") || cls.endsWith("ImageButton")) && text.length < 15
                if (!isShortButton) {
                    if (blocks.isEmpty() || blocks.last() != text) {
                        blocks.add(text)
                    }
                }
            }

            for (i in 0 until node.childCount) {
                walk(node.getChild(i), depth + 1)
            }
        }

        walk(root, 0)
        return blocks
    }

    private fun tryScrollNode(root: AccessibilityNodeInfo): Boolean {
        var scrollable: AccessibilityNodeInfo? = null
        fun findScrollable(node: AccessibilityNodeInfo?, depth: Int) {
            if (node == null || depth > 45 || !node.isVisibleToUser) return
            val cls = node.className?.toString() ?: ""
            if (node.isScrollable && !cls.contains("Horizontal")) {
                val rect = Rect()
                node.getBoundsInScreen(rect)
                if (rect.height() > resources.displayMetrics.heightPixels / 3) {
                    scrollable = node
                }
            }
            for (i in 0 until node.childCount) {
                findScrollable(node.getChild(i), depth + 1)
            }
        }
        findScrollable(root, 0)
        return scrollable?.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD) == true
    }

    private fun performSwipeUpGesture() {
        val dm = resources.displayMetrics
        val x = dm.widthPixels * 0.5f
        val startY = dm.heightPixels * 0.78f
        val endY = dm.heightPixels * 0.24f
        val path = Path().apply {
            moveTo(x, startY)
            lineTo(x, endY)
        }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, 320))
            .build()
        dispatchGesture(gesture, null, null)
    }

    private fun performTapGesture(x: Float, y: Float) {
        val path = Path().apply { moveTo(x, y) }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, 60))
            .build()
        dispatchGesture(gesture, null, null)
    }

    private fun findNextChapterNode(root: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        var bestNode: AccessibilityNodeInfo? = null
        var bestScore = 0

        fun walk(node: AccessibilityNodeInfo?, depth: Int) {
            if (node == null || depth > 45 || !node.isVisibleToUser || !node.isEnabled) return
            val labels = listOfNotNull(
                node.text?.toString()?.trim(),
                node.contentDescription?.toString()?.trim()
            ).filter { it.isNotEmpty() && it.length <= 45 }

            var score = 0
            for (label in labels) {
                if (prevChapterPattern.containsMatchIn(label)) continue
                if (nextChapterStrongPattern.matches(label)) score = maxOf(score, 2)
                else if (nextChapterLoosePattern.containsMatchIn(label)) score = maxOf(score, 1)
            }
            if (score > bestScore) {
                val target = findClickableAncestor(node) ?: node
                bestNode = target
                bestScore = score
            }
            for (i in 0 until node.childCount) {
                walk(node.getChild(i), depth + 1)
            }
        }
        walk(root, 0)
        return bestNode
    }

    private fun findClickableAncestor(node: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        var cur: AccessibilityNodeInfo? = node
        var depth = 0
        while (cur != null && depth < 4) {
            if (cur.isClickable) return cur
            cur = cur.parent
            depth++
        }
        return null
    }

    private fun fingerprint(text: String): String {
        return text.lowercase(Locale.ROOT).replace(fingerprintStripPattern, "")
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock?.isHeld == false) wakeLock?.acquire(2 * 60 * 60 * 1000L)
        } catch (_: Exception) {}
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {}
    }
}
