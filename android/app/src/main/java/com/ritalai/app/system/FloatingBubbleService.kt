package com.ritalai.app.system

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import androidx.core.app.NotificationCompat
import com.ritalai.app.MainActivity
import com.ritalai.app.R
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.model.BubbleEdge
import com.ritalai.app.core.model.SmartParagraphExtractor
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.hypot

/**
 * Lightweight native edge-peek floating bubble service with:
 * - Smart drag-and-drop paragraph hover highlight & capture (via opt-in RitalAccessibilityService)
 * - Smooth ValueAnimator edge snapping & crosshair targeting mode
 * - Single Canvas View (zero idle Compose recomposition) for minimal battery & RAM
 */
class FloatingBubbleService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var windowManager: WindowManager? = null
    private var bubbleView: RitalBubbleOrbView? = null
    private var layoutParams: WindowManager.LayoutParams? = null
    private var highlightView: HoverHighlightView? = null
    private var snapAnimator: ValueAnimator? = null
    private val handler = Handler(Looper.getMainLooper())

    private var idleOpacity: Float = 0.72f
    private var currentEdge: BubbleEdge = BubbleEdge.RIGHT
    private var currentRatio: Float = 0.36f
    private var dragToSelectEnabled: Boolean = true
    private var isDragging: Boolean = false

    private var lastHoverCheckMs: Long = 0L
    private var lastHoverX: Float = -1f
    private var lastHoverY: Float = -1f
    private var lastHoveredTarget: CapturedTextTarget? = null
    private var hoverJob: Job? = null

    private val fadeRunnable = Runnable {
        if (!isDragging) {
            bubbleView?.animate()?.alpha(idleOpacity)?.setDuration(260)?.start()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        createNotificationChannel()
        if (!Settings.canDrawOverlays(this)) {
            // startForegroundService() still requires this call before stopping.
            startForegroundSafely()
            stopSelf()
            return
        }
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        // Android 15+ lets a background restart go to the foreground only while an overlay is visible,
        // so the bubble has to be on screen first.
        attachBubble()
        enterForeground(attempt = 0)
        observeSettings()
    }

    private fun enterForeground(attempt: Int) {
        if (startForegroundSafely()) return
        val delayMs = FOREGROUND_RETRY_DELAYS_MS.getOrNull(attempt)
        if (delayMs != null) {
            handler.postDelayed({ enterForeground(attempt + 1) }, delayMs)
        } else {
            postRestoreNotification(this)
            stopSelf()
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (!isDragging) {
            applyPosition(currentEdge, currentRatio, animated = false)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            val app = application as RitalApplication
            scope.launch {
                app.settingsStore.update { it.copy(showFloatingBubble = false) }
                stopSelf()
            }
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    private fun startForegroundSafely(): Boolean {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stopIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, FloatingBubbleService::class.java).apply { action = ACTION_STOP },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_tile_rital)
            .setContentTitle(getString(R.string.bubble_notification_title))
            .setContentText(getString(R.string.bubble_notification_text))
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(openIntent)
            .addAction(0, getString(R.string.bubble_action_stop), stopIntent)
            .build()

        return runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(NOTIF_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(NOTIF_ID, notification)
            }
        }.isSuccess
    }

    private fun createNotificationChannel() {
        val nm = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.bubble_channel_name),
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }
        nm.createNotificationChannel(channel)
    }

    private data class BubbleConfig(
        val edge: BubbleEdge,
        val ratio: Float,
        val opacity: Float,
        val dragToSelect: Boolean,
    )

    private fun observeSettings() {
        val app = application as RitalApplication
        scope.launch {
            app.settingsStore.settings
                .map { BubbleConfig(it.bubbleEdge, it.bubbleVerticalRatio, it.bubbleIdleOpacity, it.dragBubbleToSelectText) }
                .distinctUntilChanged()
                .collect { cfg ->
                    idleOpacity = cfg.opacity.coerceIn(0.25f, 1.0f)
                    currentEdge = cfg.edge
                    currentRatio = cfg.ratio.coerceIn(0.12f, 0.88f)
                    dragToSelectEnabled = cfg.dragToSelect
                    if (!isDragging) {
                        applyPosition(currentEdge, currentRatio, animated = true)
                        scheduleFade()
                    }
                }
        }
    }

    private fun screenBounds(): Pair<Int, Int> {
        val wm = windowManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && wm != null) {
            val b = wm.currentWindowMetrics.bounds
            b.width() to b.height()
        } else {
            resources.displayMetrics.widthPixels to resources.displayMetrics.heightPixels
        }
    }

    private fun edgeXFor(edge: BubbleEdge, screenW: Int, sizePx: Int): Int {
        val peekInset = dp(8f)
        return if (edge == BubbleEdge.RIGHT) screenW - sizePx + peekInset else -peekInset
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun attachBubble() {
        val sizePx = dp(52f)
        val (screenW, screenH) = screenBounds()
        val touchSlop = ViewConfiguration.get(this).scaledTouchSlop.coerceAtLeast(dp(6f))
        val edgeZonePx = dp(52f).toFloat()
        val hoverStepPx = dp(8f).toFloat()

        val params = WindowManager.LayoutParams(
            sizePx,
            sizePx,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = edgeXFor(currentEdge, screenW, sizePx)
            y = (screenH * currentRatio).toInt()
            layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            } else {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }

        // Attach HoverHighlightView FIRST so it is always permanently underneath the bubble orb (no Z-order clash / no add-remove churn).
        attachHighlightOverlay()

        val view = RitalBubbleOrbView(this)
        var startX = 0
        var startY = 0
        var touchX = 0f
        var touchY = 0f
        var dragged = false
        val dropReuseDistPx = dp(18f).toFloat()

        view.setOnTouchListener { _, event ->
            val wm = windowManager ?: return@setOnTouchListener false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    snapAnimator?.cancel()
                    handler.removeCallbacks(fadeRunnable)
                    isDragging = true
                    view.animate().alpha(1f).scaleX(1.08f).scaleY(1.08f).setDuration(110).start()
                    startX = params.x
                    startY = params.y
                    touchX = event.rawX
                    touchY = event.rawY
                    dragged = false
                    lastHoveredTarget = null
                    lastHoverX = -1f
                    lastHoverY = -1f
                    true
                }

                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - touchX
                    val dy = event.rawY - touchY
                    if (!dragged && hypot(dx, dy) > touchSlop) {
                        dragged = true
                    }

                    val (curW, curH) = screenBounds()
                    params.x = (startX + dx.toInt()).coerceIn(-dp(8f), curW - sizePx + dp(8f))
                    params.y = (startY + dy.toInt()).coerceIn(dp(36f), curH - sizePx - dp(36f))
                    runCatching { wm.updateViewLayout(view, params) }

                    val inEdge = SmartParagraphExtractor.isPointInEdgeDockZone(event.rawX, curW.toFloat(), edgeZonePx)
                    val targeting = dragged && dragToSelectEnabled && !inEdge
                    view.setTargeting(targeting)

                    if (targeting) {
                        val now = SystemClock.uptimeMillis()
                        val moved = abs(event.rawX - lastHoverX) >= hoverStepPx || abs(event.rawY - lastHoverY) >= hoverStepPx
                        if (moved && now - lastHoverCheckMs >= 80L) {
                            lastHoverCheckMs = now
                            lastHoverX = event.rawX
                            lastHoverY = event.rawY
                            val qx = event.rawX.toInt()
                            val qy = event.rawY.toInt()
                            hoverJob?.cancel()
                            hoverJob = scope.launch {
                                val found = withContext(Dispatchers.Default) {
                                    RitalAccessibilityService.findTextTargetAtPoint(
                                        screenX = qx,
                                        screenY = qy,
                                        ignorePackage = packageName,
                                    )
                                }
                                if (isDragging) {
                                    val changed = found?.text != lastHoveredTarget?.text
                                    lastHoveredTarget = found
                                    view.setHasLockedTarget(found != null)
                                    updateHighlight(found)
                                    if (found != null && changed) {
                                        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                                    }
                                }
                            }
                        }
                    } else {
                        hoverJob?.cancel()
                        lastHoveredTarget = null
                        view.setHasLockedTarget(false)
                        updateHighlight(null)
                    }
                    true
                }

                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val cancelled = event.actionMasked == MotionEvent.ACTION_CANCEL
                    val dropX = event.rawX
                    val dropY = event.rawY
                    val cachedHover = lastHoveredTarget
                    val hoverDist = hypot(dropX - lastHoverX, dropY - lastHoverY)

                    isDragging = false
                    hoverJob?.cancel()
                    view.setTargeting(false)
                    view.setHasLockedTarget(false)
                    view.animate().scaleX(1f).scaleY(1f).setDuration(140).start()
                    updateHighlight(null)

                    val (curW, curH) = screenBounds()
                    if (cancelled) {
                        applyPosition(currentEdge, currentRatio, animated = true)
                        scheduleFade()
                        lastHoveredTarget = null
                        return@setOnTouchListener true
                    }

                    if (!dragged) {
                        openQuickPopup(
                            dragDropMode = false,
                            capturedText = null,
                            capturedEditable = false,
                            capturedPackage = null,
                            a11yMissing = false,
                        )
                        scheduleFade()
                        lastHoveredTarget = null
                        return@setOnTouchListener true
                    }

                    val inEdge = SmartParagraphExtractor.isPointInEdgeDockZone(dropX, curW.toFloat(), edgeZonePx)
                    if (!inEdge && dragToSelectEnabled) {
                        val a11yEnabled = RitalAccessibilityService.isEnabled(this)
                        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        // Return bubble immediately to its docked edge so it never blocks the popup
                        applyPosition(currentEdge, currentRatio, animated = true)

                        if (!a11yEnabled) {
                            openQuickPopup(
                                dragDropMode = true,
                                capturedText = null,
                                capturedEditable = false,
                                capturedPackage = null,
                                a11yMissing = true,
                            )
                        } else if (cachedHover != null && hoverDist <= dropReuseDistPx) {
                            openQuickPopup(
                                dragDropMode = true,
                                capturedText = cachedHover.text,
                                capturedEditable = cachedHover.isEditable,
                                capturedPackage = cachedHover.packageName,
                                a11yMissing = false,
                            )
                        } else {
                            // Perform final drop hit-test off the main thread to avoid UI jank
                            scope.launch {
                                val resolved = withContext(Dispatchers.Default) {
                                    RitalAccessibilityService.findTextTargetAtPoint(
                                        screenX = dropX.toInt(),
                                        screenY = dropY.toInt(),
                                        ignorePackage = packageName,
                                    )
                                } ?: cachedHover
                                openQuickPopup(
                                    dragDropMode = true,
                                    capturedText = resolved?.text,
                                    capturedEditable = resolved?.isEditable ?: false,
                                    capturedPackage = resolved?.packageName,
                                    a11yMissing = false,
                                )
                            }
                        }
                    } else {
                        // Dock repositioning: snap smoothly to nearest edge & persist
                        val snapRight = params.x + sizePx / 2 >= curW / 2
                        val edge = if (snapRight) BubbleEdge.RIGHT else BubbleEdge.LEFT
                        val ratio = (params.y.toFloat() / curH.coerceAtLeast(1)).coerceIn(0.12f, 0.88f)
                        currentEdge = edge
                        currentRatio = ratio
                        animateToPosition(edgeXFor(edge, curW, sizePx), params.y)
                        val app = application as RitalApplication
                        scope.launch {
                            app.settingsStore.update { it.copy(bubbleEdge = edge, bubbleVerticalRatio = ratio) }
                        }
                    }

                    lastHoveredTarget = null
                    scheduleFade()
                    true
                }

                else -> false
            }
        }

        layoutParams = params
        bubbleView = view
        runCatching { windowManager?.addView(view, params) }
        scheduleFade()
    }

    private fun attachHighlightOverlay() {
        val wm = windowManager ?: return
        if (highlightView != null) return
        val hv = HoverHighlightView(this).apply { visibility = View.GONE }
        val p = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            } else {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        if (runCatching { wm.addView(hv, p) }.isSuccess) {
            highlightView = hv
        }
    }

    private fun updateHighlight(target: CapturedTextTarget?) {
        val hv = highlightView ?: return
        if (target == null || target.bounds.isEmpty) {
            hv.setTarget(null, null)
            hv.visibility = View.GONE
            return
        }
        hv.visibility = View.VISIBLE
        hv.setTarget(target.bounds, target.text)
    }

    private fun detachHighlightOverlay() {
        val hv = highlightView ?: return
        highlightView = null
        runCatching { windowManager?.removeView(hv) }
    }

    private fun applyPosition(edge: BubbleEdge, ratio: Float, animated: Boolean) {
        val view = bubbleView ?: return
        val params = layoutParams ?: return
        val (screenW, screenH) = screenBounds()
        val targetX = edgeXFor(edge, screenW, params.width)
        val targetY = (screenH * ratio).toInt().coerceIn(dp(36f), screenH - params.height - dp(36f))
        if (animated) {
            animateToPosition(targetX, targetY)
        } else {
            params.x = targetX
            params.y = targetY
            runCatching { windowManager?.updateViewLayout(view, params) }
        }
    }

    private fun animateToPosition(targetX: Int, targetY: Int) {
        val view = bubbleView ?: return
        val params = layoutParams ?: return
        val wm = windowManager ?: return
        val startX = params.x
        val startY = params.y
        if (startX == targetX && startY == targetY) return

        snapAnimator?.cancel()
        snapAnimator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 220L
            interpolator = DecelerateInterpolator(1.6f)
            addUpdateListener { anim ->
                val t = anim.animatedValue as Float
                params.x = (startX + (targetX - startX) * t).toInt()
                params.y = (startY + (targetY - startY) * t).toInt()
                runCatching { wm.updateViewLayout(view, params) }
            }
            start()
        }
    }

    private fun scheduleFade() {
        handler.removeCallbacks(fadeRunnable)
        handler.postDelayed(fadeRunnable, 2400L)
    }

    private fun openQuickPopup(
        dragDropMode: Boolean,
        capturedText: String?,
        capturedEditable: Boolean,
        capturedPackage: String?,
        a11yMissing: Boolean,
    ) {
        val intent = Intent(this, BubbleQuickActivity::class.java).apply {
            action = ProcessTextActivity.ACTION_BUBBLE_QUICK
            putExtra(ProcessTextActivity.EXTRA_FROM_BUBBLE, true)
            putExtra(ProcessTextActivity.EXTRA_DRAG_DROP_MODE, dragDropMode)
            putExtra(ProcessTextActivity.EXTRA_CAPTURED_EDITABLE, capturedEditable)
            putExtra(ProcessTextActivity.EXTRA_A11Y_MISSING, a11yMissing)
            if (!capturedPackage.isNullOrBlank()) {
                putExtra(ProcessTextActivity.EXTRA_CAPTURED_PACKAGE, capturedPackage)
            }
            if (!capturedText.isNullOrBlank()) {
                putExtra(ProcessTextActivity.EXTRA_CAPTURED_TEXT, capturedText)
            }
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        runCatching { startActivity(intent) }
    }

    private fun dp(value: Float): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value,
        resources.displayMetrics,
    ).toInt()

    override fun onDestroy() {
        isRunning = false
        hoverJob?.cancel()
        snapAnimator?.cancel()
        handler.removeCallbacksAndMessages(null)
        detachHighlightOverlay()
        bubbleView?.let { v -> runCatching { windowManager?.removeView(v) } }
        bubbleView = null
        scope.cancel()
        super.onDestroy()
    }

    private class HoverHighlightView(context: Context) : View(context) {
        private var currentRect: RectF? = null
        private var animStartRect: RectF? = null
        private var animEndRect: RectF? = null
        private var rectAnimator: ValueAnimator? = null
        private var previewText: String = ""
        private val windowOrigin = IntArray(2)

        private val pad = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 6f, resources.displayMetrics)
        private val radius = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 12f, resources.displayMetrics)
        private val pillPadH = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 10f, resources.displayMetrics)
        private val pillHeight = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 24f, resources.displayMetrics)
        private val pillGap = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 7f, resources.displayMetrics)

        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(44, 34, 211, 238)
            style = Paint.Style.FILL
        }
        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(220, 34, 211, 238)
            style = Paint.Style.STROKE
            strokeWidth = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 2f, resources.displayMetrics)
        }
        private val pillBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(232, 12, 18, 30)
            style = Paint.Style.FILL
        }
        private val pillBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(175, 34, 211, 238)
            style = Paint.Style.STROKE
            strokeWidth = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 1f, resources.displayMetrics)
        }
        private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 11f, resources.displayMetrics)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }

        fun setTarget(screenRect: Rect?, text: String?) {
            if (screenRect == null || screenRect.isEmpty) {
                rectAnimator?.cancel()
                currentRect = null
                previewText = ""
                invalidate()
                return
            }

            // Subtract this overlay window's real screen origin to fix Android 15/16 cutout/statusBar Y offset.
            getLocationOnScreen(windowOrigin)
            val ox = windowOrigin[0].toFloat()
            val oy = windowOrigin[1].toFloat()
            val targetLocal = RectF(
                screenRect.left - ox - pad,
                screenRect.top - oy - pad,
                screenRect.right - ox + pad,
                screenRect.bottom - oy + pad,
            )

            val cleaned = text.orEmpty().replace('\n', ' ').trim()
            previewText = if (cleaned.length > 38) cleaned.take(38) + "…" else cleaned

            val prev = currentRect
            if (prev == null) {
                currentRect = targetLocal
                invalidate()
                return
            }
            if (prev == targetLocal) {
                invalidate()
                return
            }
            animStartRect = RectF(prev)
            animEndRect = targetLocal
            rectAnimator?.cancel()
            rectAnimator = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = 95L
                interpolator = DecelerateInterpolator(1.5f)
                addUpdateListener { anim ->
                    val t = anim.animatedValue as Float
                    val s = animStartRect ?: return@addUpdateListener
                    val e = animEndRect ?: return@addUpdateListener
                    currentRect = RectF(
                        s.left + (e.left - s.left) * t,
                        s.top + (e.top - s.top) * t,
                        s.right + (e.right - s.right) * t,
                        s.bottom + (e.bottom - s.bottom) * t,
                    )
                    invalidate()
                }
                start()
            }
        }

        override fun onDraw(canvas: Canvas) {
            val r = currentRect ?: return
            canvas.drawRoundRect(r, radius, radius, fillPaint)
            canvas.drawRoundRect(r, radius, radius, strokePaint)

            if (previewText.isNotEmpty()) {
                val tw = textPaint.measureText(previewText)
                val maxW = (width - pad * 4).coerceAtLeast(100f)
                val pillW = (tw + pillPadH * 2).coerceAtMost(maxW)
                val pillX = r.left.coerceIn(pad * 2, (width - pillW - pad * 2).coerceAtLeast(pad * 2))
                val pillY = if (r.top - pillHeight - pillGap > pad * 3) {
                    r.top - pillHeight - pillGap
                } else {
                    r.bottom + pillGap
                }
                val pillRect = RectF(pillX, pillY, pillX + pillW, pillY + pillHeight)
                canvas.drawRoundRect(pillRect, pillHeight / 2f, pillHeight / 2f, pillBgPaint)
                canvas.drawRoundRect(pillRect, pillHeight / 2f, pillHeight / 2f, pillBorderPaint)
                val baseline = pillRect.centerY() - (textPaint.descent() + textPaint.ascent()) / 2f
                canvas.save()
                canvas.clipRect(pillRect.left + pillPadH, pillRect.top, pillRect.right - pillPadH, pillRect.bottom)
                canvas.drawText(previewText, pillRect.left + pillPadH, baseline, textPaint)
                canvas.restore()
            }
        }

        override fun onDetachedFromWindow() {
            rectAnimator?.cancel()
            super.onDetachedFromWindow()
        }
    }

    private class RitalBubbleOrbView(context: Context) : View(context) {
        private var isTargeting: Boolean = false
        private var hasLockedTarget: Boolean = false

        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = Color.argb(145, 34, 211, 238)
            strokeWidth = 3f
        }
        private val crosshairPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = Color.rgb(34, 211, 238)
            strokeWidth = 3.5f
            strokeCap = Paint.Cap.ROUND
        }
        private val letterPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        private val wavePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(34, 211, 238)
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        private val sparkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(34, 211, 238)
            style = Paint.Style.FILL
        }

        fun setTargeting(targeting: Boolean) {
            if (isTargeting != targeting) {
                isTargeting = targeting
                invalidate()
            }
        }

        fun setHasLockedTarget(locked: Boolean) {
            if (hasLockedTarget != locked) {
                hasLockedTarget = locked
                invalidate()
            }
        }

        override fun onDraw(canvas: Canvas) {
            val w = width.toFloat()
            val h = height.toFloat()
            val cx = w / 2f
            val cy = h / 2f
            val r = minOf(w, h) / 2f - 4f

            if (isTargeting) {
                val activeColor = if (hasLockedTarget) Color.rgb(16, 185, 129) else Color.rgb(34, 211, 238)
                crosshairPaint.color = activeColor
                sparkPaint.color = activeColor
                bgPaint.shader = null
                bgPaint.color = if (hasLockedTarget) Color.argb(195, 10, 28, 24) else Color.argb(165, 12, 18, 30)
                canvas.drawCircle(cx, cy, r, bgPaint)
                canvas.drawCircle(cx, cy, r * 0.88f, crosshairPaint)
                canvas.drawCircle(cx, cy, r * 0.22f, sparkPaint)
                val gap = r * 0.42f
                val tip = r * 0.96f
                canvas.drawLine(cx - tip, cy, cx - gap, cy, crosshairPaint)
                canvas.drawLine(cx + gap, cy, cx + tip, cy, crosshairPaint)
                canvas.drawLine(cx, cy - tip, cx, cy - gap, crosshairPaint)
                canvas.drawLine(cx, cy + gap, cx, cy + tip, crosshairPaint)
                return
            }

            sparkPaint.color = Color.rgb(34, 211, 238)

            bgPaint.shader = LinearGradient(
                0f, 0f, w, h,
                Color.rgb(12, 18, 30),
                Color.rgb(19, 28, 48),
                Shader.TileMode.CLAMP,
            )
            canvas.drawCircle(cx, cy, r, bgPaint)
            canvas.drawCircle(cx, cy, r, borderPaint)

            // Stylized "R"
            letterPaint.strokeWidth = r * 0.16f
            val rPath = Path().apply {
                moveTo(cx - r * 0.28f, cy + r * 0.34f)
                lineTo(cx - r * 0.28f, cy - r * 0.34f)
                lineTo(cx + r * 0.08f, cy - r * 0.34f)
                quadTo(cx + r * 0.32f, cy - r * 0.34f, cx + r * 0.32f, cy - r * 0.10f)
                quadTo(cx + r * 0.32f, cy + r * 0.10f, cx + r * 0.04f, cy + r * 0.10f)
                lineTo(cx - r * 0.28f, cy + r * 0.10f)
            }
            canvas.drawPath(rPath, letterPaint)

            // Cyan wave leg
            wavePaint.strokeWidth = r * 0.15f
            val wPath = Path().apply {
                moveTo(cx - r * 0.02f, cy + r * 0.12f)
                cubicTo(
                    cx + r * 0.12f, cy + r * 0.08f,
                    cx + r * 0.14f, cy + r * 0.38f,
                    cx + r * 0.34f, cy + r * 0.32f,
                )
            }
            canvas.drawPath(wPath, wavePaint)

            // Small spark dot
            canvas.drawCircle(cx + r * 0.38f, cy - r * 0.36f, r * 0.10f, sparkPaint)
        }
    }

    companion object {
        const val CHANNEL_ID = "rital_floating_bubble"
        const val NOTIF_ID = 4102
        const val ACTION_STOP = "com.ritalai.app.action.STOP_BUBBLE"
        private const val RESTORE_NOTIF_ID = 4103
        private val FOREGROUND_RETRY_DELAYS_MS = listOf(500L, 1_000L)

        @Volatile
        private var isRunning = false

        fun start(context: Context): Boolean {
            if (!Settings.canDrawOverlays(context)) return false
            val intent = Intent(context, FloatingBubbleService::class.java)
            return runCatching {
                context.startForegroundService(intent)
                true
            }.getOrDefault(false)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, FloatingBubbleService::class.java))
        }

        suspend fun syncWithSettings(context: Context) {
            val app = context.applicationContext as RitalApplication
            val s = app.settingsStore.settings.first()
            if (s.showFloatingBubble && Settings.canDrawOverlays(context)) {
                if (!isRunning) start(context)
            } else if (isRunning) {
                stop(context)
            }
        }

        /** Shown when Android refuses to bring the bubble back; opening the app restores it. */
        fun postRestoreNotification(context: Context) {
            val nm = context.getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                context.getString(R.string.bubble_channel_name),
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                setShowBadge(false)
                setSound(null, null)
            }
            nm.createNotificationChannel(channel)
            val openPi = PendingIntent.getActivity(
                context,
                42,
                Intent(context, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val notif = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_tile_rital)
                .setContentTitle(context.getString(R.string.restore_bubble_title))
                .setContentText(context.getString(R.string.restore_bubble_text))
                .setAutoCancel(true)
                .setContentIntent(openPi)
                .build()
            runCatching { nm.notify(RESTORE_NOTIF_ID, notif) }
        }
    }
}
