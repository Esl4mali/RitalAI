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
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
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
        createNotificationChannel()
        startForegroundSafely()
        if (!Settings.canDrawOverlays(this)) {
            stopSelf()
            return
        }
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        attachBubble()
        observeSettings()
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

    private fun startForegroundSafely() {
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

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIF_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, notification)
        }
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
        }

        val view = RitalBubbleOrbView(this)
        var startX = 0
        var startY = 0
        var touchX = 0f
        var touchY = 0f
        var dragged = false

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
                        if (moved && now - lastHoverCheckMs >= 90L) {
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
                                    lastHoveredTarget = found
                                    updateHighlight(found?.bounds)
                                }
                            }
                        }
                    } else {
                        hoverJob?.cancel()
                        lastHoveredTarget = null
                        updateHighlight(null)
                    }
                    true
                }

                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val cancelled = event.actionMasked == MotionEvent.ACTION_CANCEL
                    isDragging = false
                    hoverJob?.cancel()
                    view.setTargeting(false)
                    view.animate().scaleX(1f).scaleY(1f).setDuration(140).start()
                    hideHighlight()

                    val (curW, curH) = screenBounds()
                    if (cancelled) {
                        applyPosition(currentEdge, currentRatio, animated = true)
                        scheduleFade()
                        return@setOnTouchListener true
                    }

                    if (!dragged) {
                        openQuickPopup(
                            dragDropMode = false,
                            capturedText = null,
                            capturedEditable = false,
                            a11yMissing = false,
                        )
                        scheduleFade()
                        return@setOnTouchListener true
                    }

                    val inEdge = SmartParagraphExtractor.isPointInEdgeDockZone(event.rawX, curW.toFloat(), edgeZonePx)
                    if (!inEdge && dragToSelectEnabled) {
                        // Drop over content: smartly capture the paragraph under the finger!
                        val a11yEnabled = RitalAccessibilityService.isEnabled(this)
                        val dropTarget = if (a11yEnabled) {
                            RitalAccessibilityService.findTextTargetAtPoint(
                                screenX = event.rawX.toInt(),
                                screenY = event.rawY.toInt(),
                                ignorePackage = packageName,
                            ) ?: lastHoveredTarget
                        } else null

                        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        // Smoothly return bubble to its docked edge so it never blocks the popup
                        applyPosition(currentEdge, currentRatio, animated = true)

                        openQuickPopup(
                            dragDropMode = true,
                            capturedText = dropTarget?.text,
                            capturedEditable = dropTarget?.isEditable ?: false,
                            a11yMissing = !a11yEnabled,
                        )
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

    private fun updateHighlight(bounds: Rect?) {
        val wm = windowManager ?: return
        if (bounds == null || bounds.isEmpty) {
            highlightView?.setTargetRect(null)
            return
        }
        val hv = highlightView ?: HoverHighlightView(this).also { created ->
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
            }
            if (runCatching { wm.addView(created, p) }.isSuccess) {
                highlightView = created
            } else {
                return
            }
        }
        hv.setTargetRect(bounds)
    }

    private fun hideHighlight() {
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
        a11yMissing: Boolean,
    ) {
        val intent = Intent(this, ProcessTextActivity::class.java).apply {
            action = ProcessTextActivity.ACTION_BUBBLE_QUICK
            putExtra(ProcessTextActivity.EXTRA_FROM_BUBBLE, true)
            putExtra(ProcessTextActivity.EXTRA_DRAG_DROP_MODE, dragDropMode)
            putExtra(ProcessTextActivity.EXTRA_CAPTURED_EDITABLE, capturedEditable)
            putExtra(ProcessTextActivity.EXTRA_A11Y_MISSING, a11yMissing)
            if (!capturedText.isNullOrBlank()) {
                putExtra(ProcessTextActivity.EXTRA_CAPTURED_TEXT, capturedText)
            }
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        startActivity(intent)
    }

    private fun dp(value: Float): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value,
        resources.displayMetrics,
    ).toInt()

    override fun onDestroy() {
        hoverJob?.cancel()
        snapAnimator?.cancel()
        handler.removeCallbacksAndMessages(null)
        hideHighlight()
        bubbleView?.let { v -> runCatching { windowManager?.removeView(v) } }
        bubbleView = null
        scope.cancel()
        super.onDestroy()
    }

    private class HoverHighlightView(context: Context) : View(context) {
        private var rectF: RectF? = null
        private val pad = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 5f, resources.displayMetrics)
        private val radius = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 12f, resources.displayMetrics)
        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(42, 34, 211, 238)
            style = Paint.Style.FILL
        }
        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(200, 34, 211, 238)
            style = Paint.Style.STROKE
            strokeWidth = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 1.8f, resources.displayMetrics)
        }

        fun setTargetRect(rect: Rect?) {
            rectF = if (rect == null || rect.isEmpty) null else RectF(
                rect.left - pad,
                rect.top - pad,
                rect.right + pad,
                rect.bottom + pad,
            )
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            val r = rectF ?: return
            canvas.drawRoundRect(r, radius, radius, fillPaint)
            canvas.drawRoundRect(r, radius, radius, strokePaint)
        }
    }

    private class RitalBubbleOrbView(context: Context) : View(context) {
        private var isTargeting: Boolean = false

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

        override fun onDraw(canvas: Canvas) {
            val w = width.toFloat()
            val h = height.toFloat()
            val cx = w / 2f
            val cy = h / 2f
            val r = minOf(w, h) / 2f - 4f

            if (isTargeting) {
                // Sleek crosshair targeting ring while dragging over text
                bgPaint.shader = null
                bgPaint.color = Color.argb(165, 12, 18, 30)
                canvas.drawCircle(cx, cy, r, bgPaint)
                canvas.drawCircle(cx, cy, r * 0.88f, crosshairPaint)
                canvas.drawCircle(cx, cy, r * 0.20f, sparkPaint)
                val gap = r * 0.42f
                val tip = r * 0.96f
                canvas.drawLine(cx - tip, cy, cx - gap, cy, crosshairPaint)
                canvas.drawLine(cx + gap, cy, cx + tip, cy, crosshairPaint)
                canvas.drawLine(cx, cy - tip, cx, cy - gap, crosshairPaint)
                canvas.drawLine(cx, cy + gap, cx, cy + tip, crosshairPaint)
                return
            }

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

        fun start(context: Context) {
            if (!Settings.canDrawOverlays(context)) return
            val intent = Intent(context, FloatingBubbleService::class.java)
            context.startForegroundService(intent)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, FloatingBubbleService::class.java))
        }

        suspend fun syncWithSettings(context: Context) {
            val app = context.applicationContext as RitalApplication
            val s = app.settingsStore.settings.first()
            if (s.showFloatingBubble && Settings.canDrawOverlays(context)) {
                start(context)
            } else {
                stop(context)
            }
        }
    }
}
