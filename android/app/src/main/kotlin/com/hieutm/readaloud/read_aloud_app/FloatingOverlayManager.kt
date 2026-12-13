package com.hieutm.readaloud.read_aloud_app

import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import java.util.Locale
import kotlin.math.abs

class FloatingOverlayManager(
    private val context: Context,
    private val onPlayPause: () -> Unit,
    private val onStop: () -> Unit,
    private val onNextChapter: () -> Unit,
    private val onCycleSpeed: () -> Unit,
    private val onClose: () -> Unit
) {
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private var rootView: LinearLayout? = null
    private var layoutParams: WindowManager.LayoutParams? = null
    private var expandedPanel: LinearLayout? = null
    private var playPauseBtn: TextView? = null
    private var expandToggleBtn: TextView? = null
    private var speedBtn: TextView? = null
    private var isExpanded = false
    private var isPlaying = false
    private var currentSpeed = 1.0f

    val isVisible: Boolean
        get() = rootView != null

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value.toFloat(),
        context.resources.displayMetrics
    ).toInt()

    private fun formatSpeed(speed: Float): String {
        return if (speed == speed.toInt().toFloat()) {
            "${speed.toInt()}×"
        } else {
            String.format(Locale.US, "%.2g×", speed)
        }
    }

    fun show(): Boolean {
        if (rootView != null) return true
        if (!Settings.canDrawOverlays(context)) return false

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = dp(12)
            y = dp(240)
        }

        val container = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), dp(6), dp(6), dp(6))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F21A1F28"))
                cornerRadius = dp(28).toFloat()
                setStroke(dp(1), Color.parseColor("#2E3849"))
            }
            elevation = dp(10).toFloat()
        }

        val playBtn = makeCircleButton(
            label = if (isPlaying) "❚❚" else "▶",
            bgColor = "#2DD4BF",
            textColor = "#0B1414",
            sizeDp = 42,
            textSizeSp = if (isPlaying) 13f else 15f
        ).apply {
            setPadding(if (isPlaying) 0 else dp(2), 0, 0, 0)
        }
        playPauseBtn = playBtn

        val extras = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = if (isExpanded) View.VISIBLE else View.GONE
        }
        expandedPanel = extras

        val stopBtn = makeCircleButton("■", "#232A36", "#FF8A80", 36, 13f).apply {
            setOnClickListener { onStop() }
        }
        val nextBtn = makeCircleButton("⏭", "#232A36", "#E6EAF0", 36, 14f).apply {
            setOnClickListener { onNextChapter() }
        }
        val spdBtn = TextView(context).apply {
            text = formatSpeed(currentSpeed)
            setTextColor(Color.parseColor("#E6EAF0"))
            textSize = 12.5f
            typeface = Typeface.DEFAULT_BOLD
            includeFontPadding = false
            gravity = Gravity.CENTER
            minWidth = dp(48)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                dp(36)
            )
            setPadding(dp(12), 0, dp(12), 0)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#232A36"))
                cornerRadius = dp(18).toFloat()
            }
            setOnClickListener { onCycleSpeed() }
        }
        speedBtn = spdBtn

        val closeBtn = makeCircleButton("✕", "#232A36", "#8F9BB0", 36, 13f).apply {
            setOnClickListener {
                hide()
                onClose()
            }
        }

        val expandToggle = makeCircleButton(
            label = if (isExpanded) "‹" else "›",
            bgColor = "#232A36",
            textColor = "#8F9BB0",
            sizeDp = 36,
            textSizeSp = 18f
        )
        expandToggleBtn = expandToggle

        fun addWithGap(parent: LinearLayout, child: View) {
            val lp = (child.layoutParams as? LinearLayout.LayoutParams)
                ?: LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                )
            lp.leftMargin = dp(6)
            parent.addView(child, lp)
        }

        addWithGap(extras, stopBtn)
        addWithGap(extras, nextBtn)
        addWithGap(extras, spdBtn)
        addWithGap(extras, closeBtn)

        container.addView(playBtn)
        addWithGap(container, expandToggle)
        container.addView(extras)

        attachDragAndClick(playBtn, params) {
            onPlayPause()
        }
        attachDragAndClick(expandToggle, params) {
            isExpanded = !isExpanded
            extras.visibility = if (isExpanded) View.VISIBLE else View.GONE
            expandToggle.text = if (isExpanded) "‹" else "›"
        }
        attachDragOnly(container, params)

        rootView = container
        layoutParams = params
        windowManager.addView(container, params)
        return true
    }

    fun hide() {
        val view = rootView ?: return
        try {
            windowManager.removeView(view)
        } catch (_: Exception) {
        }
        rootView = null
        layoutParams = null
        expandedPanel = null
        playPauseBtn = null
        expandToggleBtn = null
        speedBtn = null
    }

    fun updateState(playing: Boolean, speed: Float) {
        isPlaying = playing
        currentSpeed = speed
        playPauseBtn?.apply {
            text = if (playing) "❚❚" else "▶"
            textSize = if (playing) 13f else 15f
            setPadding(if (playing) 0 else dp(2), 0, 0, 0)
        }
        speedBtn?.text = formatSpeed(speed)
        (rootView?.background as? GradientDrawable)?.setStroke(
            dp(1),
            Color.parseColor(if (playing) "#2DD4BF" else "#2E3849")
        )
    }

    private fun makeCircleButton(
        label: String,
        bgColor: String,
        textColor: String,
        sizeDp: Int,
        textSizeSp: Float
    ): TextView {
        val sizePx = dp(sizeDp)
        return TextView(context).apply {
            text = label
            setTextColor(Color.parseColor(textColor))
            textSize = textSizeSp
            typeface = Typeface.DEFAULT_BOLD
            includeFontPadding = false
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(sizePx, sizePx)
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor(bgColor))
            }
        }
    }

    private fun updatePosition(params: WindowManager.LayoutParams, newX: Int, newY: Int) {
        val dm = context.resources.displayMetrics
        val viewW = rootView?.width ?: dp(60)
        val viewH = rootView?.height ?: dp(56)
        params.x = newX.coerceIn(0, (dm.widthPixels - viewW).coerceAtLeast(0))
        params.y = newY.coerceIn(dp(24), (dm.heightPixels - viewH - dp(24)).coerceAtLeast(dp(24)))
        rootView?.let { windowManager.updateViewLayout(it, params) }
    }

    private fun attachDragAndClick(
        view: View,
        params: WindowManager.LayoutParams,
        onClick: () -> Unit
    ) {
        var initialX = 0
        var initialY = 0
        var touchX = 0f
        var touchY = 0f
        var moved = false

        view.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = params.x
                    initialY = params.y
                    touchX = event.rawX
                    touchY = event.rawY
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - touchX).toInt()
                    val dy = (event.rawY - touchY).toInt()
                    if (abs(dx) > 10 || abs(dy) > 10) {
                        moved = true
                        updatePosition(params, initialX + dx, initialY + dy)
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) onClick()
                    true
                }
                else -> false
            }
        }
    }

    private fun attachDragOnly(view: View, params: WindowManager.LayoutParams) {
        var initialX = 0
        var initialY = 0
        var touchX = 0f
        var touchY = 0f

        view.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = params.x
                    initialY = params.y
                    touchX = event.rawX
                    touchY = event.rawY
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    updatePosition(
                        params,
                        initialX + (event.rawX - touchX).toInt(),
                        initialY + (event.rawY - touchY).toInt()
                    )
                    true
                }
                else -> false
            }
        }
    }
}
