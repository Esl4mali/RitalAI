package com.ritalai.app.system

import android.animation.TimeInterpolator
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
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.PointF
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.view.animation.PathInterpolator
import java.lang.ref.WeakReference
import androidx.compose.ui.graphics.toArgb
import androidx.core.app.NotificationCompat
import com.ritalai.app.MainActivity
import com.ritalai.app.R
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.BubbleEdge
import com.ritalai.app.core.model.SmartParagraphExtractor
import com.ritalai.app.ui.theme.Springs
import com.ritalai.app.ui.theme.accessibleAccent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.hypot

/**
 * Lightweight native edge-peek floating bubble service with:
 * - Smart drag-and-drop paragraph hover highlight & capture (via opt-in RitalAccessibilityService)
 * - Smooth ValueAnimator edge snapping & half hidden idle mode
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

    private var opacity: Float = 1f
    private var hideWhenIdle: Boolean = true
    private var motionSeconds: Float = 0.9f
    private var appearanceMode: AppearanceMode = AppearanceMode.DARK
    private var currentEdge: BubbleEdge = BubbleEdge.RIGHT
    private var currentRatio: Float = 0.36f
    private var wasHidden: Boolean = false
    private var longPressed: Boolean = false
    private var dragToSelectEnabled: Boolean = true
    private var isDragging: Boolean = false
    private var suppressedByPopup: Boolean = false
    private var ignoreNextSettingsDockSync: Boolean = false

    private var lastHoverX: Float = -1f
    private var lastHoverY: Float = -1f
    /** Newest point still waiting for a scan; older ones are dropped. */
    private var pendingHover: PointF? = null
    private var lastHoveredTarget: CapturedTextTarget? = null
    private var lastHoveredPoint: PointF? = null
    private var hoverJob: Job? = null

    private val fadeRunnable = Runnable {
        if (!isDragging && !suppressedByPopup) {
            if (hideWhenIdle) bubbleView?.setCollapsed(true, animated = true)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        activeInstance = WeakReference(this)
        createNotificationChannel()
        if (!Settings.canDrawOverlays(this)) {
            // startForegroundService() still requires this call before stopping.
            startForegroundSafely()
            stopSelf()
            return
        }
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        // Android 15+ lets a background restart go to the foreground only while an overlay is visible,
        // so the bubble has to be on screen first, followed immediately by startForeground().
        val attached = attachBubble()
        if (!attached || !startForegroundSafely()) {
            if (!attached) startForegroundSafely()
            postRestoreNotification(this)
            stopSelf()
            return
        }
        observeSettings()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        bubbleView?.setDark(isDark(newConfig))
        if (!isDragging) {
            applyPosition(currentEdge, currentRatio, animated = false)
        }
    }

    private fun isDark(config: Configuration): Boolean = when (appearanceMode) {
        AppearanceMode.DARK -> true
        AppearanceMode.LIGHT -> false
        AppearanceMode.SYSTEM ->
            config.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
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
        return START_NOT_STICKY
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
        val accentRgb: Int,
        val appearanceMode: AppearanceMode,
        val hideWhenIdle: Boolean,
        val motionSeconds: Float,
    )

    private fun observeSettings() {
        val app = application as RitalApplication
        scope.launch {
            app.settingsStore.settings
                .map { s ->
                    val rgb = s.effectiveIconRGB()
                    val color = Color.rgb(
                        (rgb.r * 255f).toInt().coerceIn(0, 255),
                        (rgb.g * 255f).toInt().coerceIn(0, 255),
                        (rgb.b * 255f).toInt().coerceIn(0, 255),
                    )
                    BubbleConfig(s.bubbleEdge, s.bubbleVerticalRatio, s.opacity, s.dragBubbleToSelectText, color, s.appearanceMode, s.hideBubbleWhenIdle, s.motionSeconds)
                }
                .distinctUntilChanged()
                .collect { cfg ->
                    opacity = cfg.opacity
                    // On the window, so the view's own fades keep multiplying on top of it.
                    bubbleView?.let { view ->
                        (view.layoutParams as? WindowManager.LayoutParams)?.let { p ->
                            p.alpha = opacity
                            runCatching { windowManager?.updateViewLayout(view, p) }
                        }
                    }
                    hideWhenIdle = cfg.hideWhenIdle
                    motionSeconds = cfg.motionSeconds
                    dragToSelectEnabled = cfg.dragToSelect
                    bubbleView?.setAccentColor(cfg.accentRgb)
                    appearanceMode = cfg.appearanceMode
                    bubbleView?.setDark(isDark(resources.configuration))
                    highlightView?.setAccentColor(cfg.accentRgb)
                    if (ignoreNextSettingsDockSync && cfg.edge == currentEdge && abs(cfg.ratio - currentRatio) < 0.005f) {
                        ignoreNextSettingsDockSync = false
                        return@collect
                    }
                    currentEdge = cfg.edge
                    currentRatio = cfg.ratio.coerceIn(0.12f, 0.88f)
                    bubbleView?.setEdge(currentEdge)
                    if (!isDragging && !suppressedByPopup) {
                        applyPosition(currentEdge, currentRatio, animated = true)
                        scheduleFade()
                    }
                }
        }
    }

    private fun screenInsets(): Rect {
        val wm = windowManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && wm != null) {
            val ins = wm.currentWindowMetrics.windowInsets.getInsetsIgnoringVisibility(
                WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
            )
            Rect(ins.left, ins.top, ins.right, ins.bottom)
        } else {
            Rect(0, dp(24f), 0, dp(24f))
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
        return if (edge == BubbleEdge.RIGHT) screenW - sizePx else 0
    }

    @SuppressLint("ClickableViewAccessibility", "RtlHardcoded")
    private fun attachBubble(): Boolean {
        val sizePx = dp(BUBBLE_DP)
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
            // Physical left/right coordinates must stay fixed on RTL Arabic devices.
            gravity = Gravity.TOP or Gravity.LEFT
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

        val view = RitalBubbleOrbView(this).apply {
            setEdge(currentEdge)
            contentDescription = getString(R.string.bubble_open_label)
            // Also the only way in for TalkBack, which clicks instead of touching.
            setOnClickListener { openQuickPopup(dragDropMode = false) }
            setOnLongClickListener {
                openApp()
                true
            }
        }
        var startX = 0
        var startY = 0
        var touchX = 0f
        var touchY = 0f
        var dragged = false
        val dropReuseDistPx = dp(18f).toFloat()
        val longPress = Runnable {
            longPressed = true
            view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
            view.performLongClick()
        }

        view.setOnTouchListener { _, event ->
            val wm = windowManager ?: return@setOnTouchListener false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    snapAnimator?.cancel()
                    handler.removeCallbacks(fadeRunnable)
                    isDragging = true
                    wasHidden = view.isCollapsed
                    view.setCollapsed(false, animated = true)
                    view.animate().cancel()
                    view.alpha = 1f
                    startX = params.x
                    startY = params.y
                    touchX = event.rawX
                    touchY = event.rawY
                    dragged = false
                    longPressed = false
                    handler.postDelayed(longPress, ViewConfiguration.getLongPressTimeout().toLong())
                    stopHover()
                    lastHoverX = -1f
                    lastHoverY = -1f
                    true
                }

                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - touchX
                    val dy = event.rawY - touchY
                    // The app is already opening; a shaky finger must not start a drag.
                    if (longPressed) return@setOnTouchListener true
                    if (!dragged && hypot(dx, dy) > touchSlop) {
                        handler.removeCallbacks(longPress)
                        dragged = true
                        highlightView?.showDismiss(true, screenInsets().bottom)
                    }

                    val (curW, curH) = screenBounds()
                    params.x = (startX + dx.toInt()).coerceIn(0, (curW - sizePx).coerceAtLeast(0))
                    params.y = (startY + dy.toInt()).coerceIn(dp(36f), curH - sizePx - dp(36f))
                    runCatching { wm.updateViewLayout(view, params) }

                    val inEdge = SmartParagraphExtractor.isPointInEdgeDockZone(event.rawX, curW.toFloat(), edgeZonePx)
                    val overDismiss = dragged && highlightView?.hoverDismiss(event.rawX, event.rawY) == true
                    val targeting = dragged && dragToSelectEnabled && !inEdge && !overDismiss

                    if (targeting) {
                        val moved = abs(event.rawX - lastHoverX) >= hoverStepPx || abs(event.rawY - lastHoverY) >= hoverStepPx
                        if (moved) {
                            lastHoverX = event.rawX
                            lastHoverY = event.rawY
                            pendingHover = PointF(event.rawX, event.rawY)
                            startHoverScans(view)
                        }
                    } else {
                        stopHover()
                    }
                    true
                }

                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val cancelled = event.actionMasked == MotionEvent.ACTION_CANCEL
                    val dropX = event.rawX
                    val dropY = event.rawY
                    val cachedHover = lastHoveredTarget
                    val hoverDist = lastHoveredPoint?.let { hypot(dropX - it.x, dropY - it.y) } ?: Float.MAX_VALUE

                    handler.removeCallbacks(longPress)
                    isDragging = false
                    val overDismiss = dragged && highlightView?.hoverDismiss(dropX, dropY) == true
                    highlightView?.showDismiss(false, 0)
                    stopHover()

                    val (curW, curH) = screenBounds()
                    if (cancelled) {
                        applyPosition(currentEdge, currentRatio, animated = true)
                        scheduleFade()
                        return@setOnTouchListener true
                    }

                    if (overDismiss) {
                        view.visibility = View.GONE
                        val app = application as RitalApplication
                        scope.launch {
                            app.settingsStore.update { it.copy(showFloatingBubble = false) }
                            stopSelf()
                        }
                        return@setOnTouchListener true
                    }

                    // A press that stayed a press may have nudged the icon, or caught it on its way back.
                    if (!dragged) applyPosition(currentEdge, currentRatio, animated = true)

                    if (longPressed) {
                        scheduleFade()
                        return@setOnTouchListener true
                    }

                    if (!dragged) {
                        // The first tap on a half hidden icon only wakes it, ready to drag.
                        if (wasHidden) view.land(motionSeconds) else view.performClick()
                        scheduleFade()
                        return@setOnTouchListener true
                    }

                    val inEdge = SmartParagraphExtractor.isPointInEdgeDockZone(dropX, curW.toFloat(), edgeZonePx)
                    // Where the finger left it; used when there is no paragraph under the drop.
                    val dockHere = {
                        val edge = if (dropX >= curW / 2f) BubbleEdge.RIGHT else BubbleEdge.LEFT
                        val ratio = (params.y.toFloat() / curH.coerceAtLeast(1)).coerceIn(0.12f, 0.88f)
                        currentEdge = edge
                        currentRatio = ratio
                        ignoreNextSettingsDockSync = true
                        view.setEdge(edge)
                        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        animateToPosition(edgeXFor(edge, curW, sizePx), params.y)
                        view.land(motionSeconds)
                        val app = application as RitalApplication
                        scope.launch {
                            app.settingsStore.update { it.copy(bubbleEdge = edge, bubbleVerticalRatio = ratio) }
                        }
                    }
                    if (inEdge || !dragToSelectEnabled) {
                        dockHere()
                    } else if (!RitalAccessibilityService.isEnabled(this)) {
                        applyPosition(currentEdge, currentRatio, animated = true)
                        openQuickPopup(dragDropMode = true, a11yMissing = true)
                    } else {
                        val cached = cachedHover?.takeIf { hoverDist <= dropReuseDistPx }
                        // Perform final drop hit-test off the main thread to avoid UI jank
                        val previous = hoverJob
                        hoverJob = scope.launch {
                            previous?.join()
                            val captured = cached ?: scanAt(PointF(dropX, dropY))
                            if (captured != null) {
                                view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                                // Back to its edge, so it never covers the menu.
                                applyPosition(currentEdge, currentRatio, animated = true)
                                openQuickPopup(dragDropMode = true, captured = captured)
                            } else {
                                dockHere()
                            }
                        }
                    }

                    scheduleFade()
                    true
                }

                else -> false
            }
        }

        params.alpha = opacity
        val added = runCatching { windowManager?.addView(view, params) }.isSuccess
        if (!added) {
            detachHighlightOverlay()
            return false
        }
        layoutParams = params
        bubbleView = view
        scheduleFade()
        return true
    }

    /** One scan at a time: each round takes the newest point, so slow pages can't pile up work. */
    private fun startHoverScans(view: RitalBubbleOrbView) {
        if (hoverJob?.isActive == true) return
        val previous = hoverJob
        hoverJob = scope.launch {
            previous?.join()
            while (isActive) {
                val point = pendingHover ?: break
                pendingHover = null
                val found = scanAt(point)
                val changed = found?.text != lastHoveredTarget?.text
                lastHoveredTarget = found
                lastHoveredPoint = point
                updateHighlight(found)
                if (found != null && changed) view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                delay(HOVER_INTERVAL_MS)
            }
        }
    }

    private suspend fun scanAt(point: PointF): CapturedTextTarget? = withContext(Dispatchers.IO) {
        RitalAccessibilityService.findTextTargetAtPoint(
            screenX = point.x.toInt(),
            screenY = point.y.toInt(),
            ignorePackage = packageName,
            isCancelled = { !isActive },
        )
    }

    private fun stopHover() {
        hoverJob?.cancel()
        pendingHover = null
        lastHoveredTarget = null
        lastHoveredPoint = null
        updateHighlight(null)
    }

    @SuppressLint("RtlHardcoded")
    private fun attachHighlightOverlay() {
        val wm = windowManager ?: return
        if (highlightView != null) return
        val hv = HoverHighlightView(this).apply {
            visibility = View.GONE
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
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
            gravity = Gravity.TOP or Gravity.LEFT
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
        val targetY = dockedY(ratio, screenH, params.height)
        if (animated) {
            animateToPosition(targetX, targetY)
        } else {
            params.x = targetX
            params.y = targetY
            runCatching { windowManager?.updateViewLayout(view, params) }
        }
    }

    private fun dockedY(ratio: Float, screenH: Int, sizePx: Int): Int {
        val insets = screenInsets()
        val minY = insets.top + dp(12f)
        val maxY = (screenH - insets.bottom - sizePx - dp(12f)).coerceAtLeast(minY)
        return (screenH * ratio).toInt().coerceIn(minY, maxY)
    }

    private fun animateToPosition(targetX: Int, targetY: Int) {
        val view = bubbleView ?: return
        val params = layoutParams ?: return
        val wm = windowManager ?: return
        val startX = params.x
        val startY = params.y
        if (startX == targetX && startY == targetY) return

        snapAnimator?.cancel()
        if (!ValueAnimator.areAnimatorsEnabled()) {
            params.x = targetX
            params.y = targetY
            runCatching { wm.updateViewLayout(view, params) }
            return
        }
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

    private fun applySuppressedByPopup(suppressed: Boolean, land: Boolean = true) {
        val view = bubbleView ?: return
        if (suppressedByPopup == suppressed) return
        suppressedByPopup = suppressed

        if (suppressed) {
            // Finish the way back to the edge; cancelling would leave the icon mid screen.
            snapAnimator?.end()
            handler.removeCallbacks(fadeRunnable)
            view.animate().cancel()
            view.isEnabled = false
            view.visibility = View.GONE
        } else {
            view.animate().cancel()
            view.isEnabled = true
            view.setCollapsed(false, animated = false)
            view.visibility = View.VISIBLE
            view.alpha = 1f
            view.scaleX = 1f
            view.scaleY = 1f
            view.translationX = 0f
            applyPosition(currentEdge, currentRatio, animated = false)
            if (land) view.land(motionSeconds)
            scheduleFade()
        }
    }

    private fun scheduleFade() {
        handler.removeCallbacks(fadeRunnable)
        handler.postDelayed(fadeRunnable, IDLE_AFTER_MS)
    }

    private fun openApp() {
        val token = (application as RitalApplication).createHandoffToken(openHome = true)
        val intent = Intent(this, MainActivity::class.java)
            .putExtra(RitalApplication.EXTRA_HANDOFF_TOKEN, token)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        runCatching { startActivity(intent) }
    }

    private fun openQuickPopup(
        dragDropMode: Boolean,
        captured: CapturedTextTarget? = null,
        a11yMissing: Boolean = false,
    ) {
        // After a drop the bubble goes back to its edge, so the popup always belongs beside the docked spot.
        val (_, screenH) = screenBounds()
        val bubbleY = dockedY(currentRatio, screenH, dp(BUBBLE_DP)).toFloat() / screenH.coerceAtLeast(1)
        val intent = Intent(this, BubbleQuickActivity::class.java).apply {
            action = ProcessTextActivity.ACTION_BUBBLE_QUICK
            putExtra(ProcessTextActivity.EXTRA_FROM_BUBBLE, true)
            putExtra(ProcessTextActivity.EXTRA_DRAG_DROP_MODE, dragDropMode)
            putExtra(ProcessTextActivity.EXTRA_A11Y_MISSING, a11yMissing)
            putExtra(ProcessTextActivity.EXTRA_ANCHOR_ON_RIGHT, currentEdge == BubbleEdge.RIGHT)
            putExtra(ProcessTextActivity.EXTRA_ANCHOR_Y, bubbleY)
            putExtra(ProcessTextActivity.EXTRA_BUBBLE_HIDDEN, bubbleView?.isCollapsed == true)
            if (captured != null) {
                putExtra(ProcessTextActivity.EXTRA_CAPTURED_TEXT, captured.text)
                putExtra(ProcessTextActivity.EXTRA_CAPTURED_EDITABLE, captured.isEditable)
                putExtra(ProcessTextActivity.EXTRA_CAPTURED_PACKAGE, captured.packageName)
                putExtra(ProcessTextActivity.EXTRA_TARGET_TOP, captured.bounds.top)
                putExtra(ProcessTextActivity.EXTRA_TARGET_BOTTOM, captured.bounds.bottom)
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
        activeInstance = null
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

        private val dp1 = resources.displayMetrics.density
        private var dismissShown = false
        private var dismissHit = false
        private var dismissBottomInset = 0
        private val dismissPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val crossPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = 1.8f * dp1
            strokeCap = Paint.Cap.ROUND
        }

        fun showDismiss(show: Boolean, bottomInset: Int) {
            dismissShown = show
            dismissHit = false
            if (show) dismissBottomInset = bottomInset
            invalidate()
        }

        /** True while the screen point is on the X. */
        fun hoverDismiss(rawX: Float, rawY: Float): Boolean {
            if (!dismissShown) return false
            getLocationOnScreen(windowOrigin)
            val hit = hypot(rawX - windowOrigin[0] - width / 2f, rawY - windowOrigin[1] - dismissCentreY()) < 50f * dp1
            if (hit != dismissHit) {
                dismissHit = hit
                if (hit) performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                invalidate()
            }
            return hit
        }

        private fun dismissCentreY() = height - dismissBottomInset - 42f * dp1

        fun setAccentColor(color: Int) {
            val r = Color.red(color)
            val g = Color.green(color)
            val b = Color.blue(color)
            fillPaint.color = Color.argb(44, r, g, b)
            strokePaint.color = Color.argb(220, r, g, b)
            pillBorderPaint.color = Color.argb(175, r, g, b)
            invalidate()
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
            if (dismissShown) {
                val x = width / 2f
                val y = dismissCentreY()
                dismissPaint.color = if (dismissHit) Color.rgb(185, 28, 28) else Color.argb(204, 31, 41, 55)
                canvas.drawCircle(x, y, 28f * dp1 * if (dismissHit) 1.2f else 1f, dismissPaint)
                val a = 6f * dp1
                canvas.drawLine(x - a, y - a, x + a, y + a, crossPaint)
                canvas.drawLine(x - a, y + a, x + a, y - a, crossPaint)
            }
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
                val isRtl = previewText.any { ch ->
                    val d = Character.getDirectionality(ch)
                    d == Character.DIRECTIONALITY_RIGHT_TO_LEFT || d == Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC
                }
                canvas.save()
                canvas.clipRect(pillRect.left + pillPadH, pillRect.top, pillRect.right - pillPadH, pillRect.bottom)
                val drawX = if (isRtl) (pillRect.right - pillPadH - tw).coerceAtLeast(pillRect.left + pillPadH) else pillRect.left + pillPadH
                canvas.drawText(previewText, drawX, baseline, textPaint)
                canvas.restore()
            }
        }

        override fun onDetachedFromWindow() {
            rectAnimator?.cancel()
            super.onDetachedFromWindow()
        }
    }

    private class RitalBubbleOrbView(context: Context) : View(context) {
        private var edge: BubbleEdge = BubbleEdge.RIGHT
        private var collapsedProgress: Float = 0f
        private var collapseAnimator: ValueAnimator? = null
        private var landAnimator: ValueAnimator? = null
        private var landScale: Float = 1f
        private val dp1 = resources.displayMetrics.density

        var isCollapsed = false
            private set

        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = dp1
        }
        private val logoPath = Path().apply { fillType = Path.FillType.EVEN_ODD }
        private val starsPath = Path()
        private var isDark = true
        private var accentColor = Color.rgb(33, 212, 237)
        private val logoFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        private val logoStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeJoin = Paint.Join.ROUND
        }

        init {
            applyColors()
        }

        fun setEdge(newEdge: BubbleEdge) {
            if (edge != newEdge) {
                edge = newEdge
                invalidate()
            }
        }

        fun setAccentColor(color: Int) {
            accentColor = color
            applyColors()
        }

        // The mark sits on a dark/light orb, so lift colors that would vanish on it.
        private fun applyColors() {
            val surface = if (isDark) Color.rgb(21, 23, 28) else Color.WHITE
            val color = accessibleAccent(
                androidx.compose.ui.graphics.Color(accentColor),
                isDark = isDark,
                targetSurface = androidx.compose.ui.graphics.Color(surface),
            ).toArgb()
            bgPaint.color = surface
            borderPaint.color = if (isDark) Color.argb(42, 255, 255, 255) else Color.argb(32, 0, 0, 0)
            logoFillPaint.color = color
            logoStrokePaint.color = color
            invalidate()
        }

        fun setDark(dark: Boolean) {
            if (isDark != dark) {
                isDark = dark
                applyColors()
            }
        }

        fun setCollapsed(collapsed: Boolean, animated: Boolean = true) {
            isCollapsed = collapsed
            val target = if (collapsed) 1f else 0f
            collapseAnimator?.cancel()
            if (!animated || !ValueAnimator.areAnimatorsEnabled()) {
                collapsedProgress = target
                invalidate()
                return
            }
            if (abs(collapsedProgress - target) < 0.001f) return
            collapseAnimator = ValueAnimator.ofFloat(collapsedProgress, target).apply {
                duration = 450L
                interpolator = PathInterpolator(0.32f, 0.72f, 0f, 1f)
                addUpdateListener { anim ->
                    collapsedProgress = anim.animatedValue as Float
                    invalidate()
                }
                start()
            }
        }

        /** The small hop when it becomes a circle again or is put down. */
        fun land(seconds: Float) {
            landAnimator?.cancel()
            landScale = 1f
            if (!ValueAnimator.areAnimatorsEnabled()) return
            landAnimator = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = (seconds * 1000).toLong()
                interpolator = TimeInterpolator { Springs.bounce(it) }
                addUpdateListener { anim ->
                    landScale = 0.4f + 0.6f * (anim.animatedValue as Float)
                    invalidate()
                }
                start()
            }
        }

        override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
            super.onSizeChanged(w, h, oldw, oldh)
            // Speech-bubble R + 3 AI stars, same geometry as ui/components/RitalLogo.kt (circular).
            // 76% of the 46dp circle, drawn at 0.9 like docs/logo.svg in the drafts.
            val s = 46f * dp1 * 0.76f * 0.9f / 100f
            fun x(v: Float) = (v - 50f) * s
            fun y(v: Float) = (v - 50f) * s
            logoStrokePaint.strokeWidth = 3f * s

            logoPath.rewind()
            // rewind() drops the fill type, and without it the bowl of the R fills in over the stars.
            logoPath.fillType = Path.FillType.EVEN_ODD
            // Outer speech-bubble R
            logoPath.moveTo(x(21f), y(83f))
            logoPath.lineTo(x(21f), y(31f))
            logoPath.quadTo(x(21f), y(17f), x(35f), y(17f))
            logoPath.lineTo(x(57f), y(17f))
            logoPath.arcTo(RectF(x(34.5f), y(17f), x(79.5f), y(62f)), -90f, 177f, false)
            logoPath.cubicTo(x(62f), y(68f), x(70f), y(74f), x(79f), y(74f))
            logoPath.lineTo(x(79f), y(83f))
            logoPath.cubicTo(x(66f), y(83f), x(54f), y(75f), x(47.6f), y(62f))
            logoPath.lineTo(x(39.8f), y(62f))
            logoPath.lineTo(x(30.5f), y(70f))
            logoPath.lineTo(x(30.5f), y(83f))
            logoPath.close()
            // Inner cutout
            logoPath.moveTo(x(30.5f), y(57.5f))
            logoPath.lineTo(x(30.5f), y(31f))
            logoPath.quadTo(x(30.5f), y(26.5f), x(35f), y(26.5f))
            logoPath.lineTo(x(56f), y(26.5f))
            logoPath.arcTo(RectF(x(43f), y(26.5f), x(69f), y(52.5f)), -90f, 180f, false)
            logoPath.lineTo(x(40.5f), y(52.5f))
            logoPath.quadTo(x(39f), y(52.5f), x(37.8f), y(53.7f))
            logoPath.lineTo(x(31.8f), y(58.5f))
            logoPath.quadTo(x(30.5f), y(59.3f), x(30.5f), y(57.5f))
            logoPath.close()

            starsPath.rewind()
            fun star(cx: Float, cy: Float, r: Float) {
                val k = r * 0.24f
                starsPath.moveTo(x(cx), y(cy - r))
                starsPath.quadTo(x(cx + k), y(cy - k), x(cx + r), y(cy))
                starsPath.quadTo(x(cx + k), y(cy + k), x(cx), y(cy + r))
                starsPath.quadTo(x(cx - k), y(cy + k), x(cx - r), y(cy))
                starsPath.quadTo(x(cx - k), y(cy - k), x(cx), y(cy - r))
                starsPath.close()
            }
            star(41f, 39.5f, 3.5f)
            star(50f, 39.5f, 4.9f)
            star(59f, 39.5f, 3.5f)
        }

        override fun onDetachedFromWindow() {
            collapseAnimator?.cancel()
            landAnimator?.cancel()
            super.onDetachedFromWindow()
        }

        override fun onDraw(canvas: Canvas) {
            val r = 23f * dp1
            // Half of the circle slips past the screen edge, which is also the window edge.
            val out = width / 2f * collapsedProgress * if (edge == BubbleEdge.RIGHT) 1f else -1f
            canvas.save()
            canvas.translate(width / 2f + out, height / 2f)
            canvas.scale(landScale, landScale)
            canvas.drawCircle(0f, 0f, r, bgPaint)
            canvas.drawCircle(0f, 0f, r - borderPaint.strokeWidth / 2f, borderPaint)
            canvas.drawPath(logoPath, logoFillPaint)
            canvas.drawPath(logoPath, logoStrokePaint)
            canvas.drawPath(starsPath, logoFillPaint)
            canvas.restore()
        }
    }

    companion object {
        const val CHANNEL_ID = "rital_floating_bubble"
        const val NOTIF_ID = 4102
        const val BUBBLE_DP = 48f
        private const val IDLE_AFTER_MS = 2200L
        const val ACTION_STOP = "com.ritalai.app.action.STOP_BUBBLE"
        private const val RESTORE_NOTIF_ID = 4103
        private const val HOVER_INTERVAL_MS = 80L

        @Volatile
        private var isRunning = false

        @Volatile
        private var activeInstance: WeakReference<FloatingBubbleService>? = null

        /** [land] is off after the bar, which has already folded into the icon. */
        fun setSuppressedByPopup(suppressed: Boolean, land: Boolean = true) {
            val instance = activeInstance?.get() ?: return
            instance.handler.post { instance.applySuppressedByPopup(suppressed, land) }
        }

        /** Reveals the orb at t=0 of popup close so it morphs back without a blink delay. */
        fun requestPrepareMorphReturn() {
            val instance = activeInstance?.get() ?: return
            instance.handler.post {
                if (instance.suppressedByPopup) {
                    instance.applySuppressedByPopup(false)
                }
            }
        }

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
