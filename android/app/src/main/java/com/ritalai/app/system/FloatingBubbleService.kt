package com.ritalai.app.system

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
import android.graphics.Shader
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import androidx.core.app.NotificationCompat
import com.ritalai.app.MainActivity
import com.ritalai.app.R
import com.ritalai.app.RitalApplication
import com.ritalai.app.core.model.BubbleEdge
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlin.math.abs

/**
 * Ultra-lightweight native edge-peek floating bubble service.
 * Uses a single Canvas View (no background Compose recomposition) for minimal battery & RAM.
 */
class FloatingBubbleService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var windowManager: WindowManager? = null
    private var bubbleView: View? = null
    private var layoutParams: WindowManager.LayoutParams? = null
    private val handler = Handler(Looper.getMainLooper())
    private var idleOpacity: Float = 0.72f
    private var currentEdge: BubbleEdge = BubbleEdge.RIGHT

    private val fadeRunnable = Runnable {
        bubbleView?.animate()?.alpha(idleOpacity)?.setDuration(260)?.start()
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

    private fun observeSettings() {
        val app = application as RitalApplication
        scope.launch {
            app.settingsStore.settings.collect { s ->
                idleOpacity = s.bubbleIdleOpacity.coerceIn(0.25f, 1.0f)
                currentEdge = s.bubbleEdge
                applyPosition(s.bubbleEdge, s.bubbleVerticalRatio)
                scheduleFade()
            }
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun attachBubble() {
        val sizePx = dp(50f)
        val metrics = resources.displayMetrics
        val screenW = metrics.widthPixels
        val screenH = metrics.heightPixels

        val params = WindowManager.LayoutParams(
            sizePx,
            sizePx,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = screenW - sizePx
            y = (screenH * 0.36f).toInt()
        }

        val view = RitalBubbleOrbView(this)
        var startX = 0
        var startY = 0
        var touchX = 0f
        var touchY = 0f
        var dragged = false

        view.setOnTouchListener { _, event ->
            val wm = windowManager ?: return@setOnTouchListener false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    handler.removeCallbacks(fadeRunnable)
                    view.animate().alpha(1f).scaleX(1.06f).scaleY(1.06f).setDuration(100).start()
                    startX = params.x
                    startY = params.y
                    touchX = event.rawX
                    touchY = event.rawY
                    dragged = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - touchX).toInt()
                    val dy = (event.rawY - touchY).toInt()
                    if (abs(dx) > 10 || abs(dy) > 10) dragged = true
                    params.x = (startX + dx).coerceIn(0, resources.displayMetrics.widthPixels - sizePx)
                    params.y = (startY + dy).coerceIn(dp(40f), resources.displayMetrics.heightPixels - sizePx - dp(40f))
                    runCatching { wm.updateViewLayout(view, params) }
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    view.animate().scaleX(1f).scaleY(1f).setDuration(120).start()
                    if (!dragged) {
                        openQuickPopup()
                    } else {
                        val curW = resources.displayMetrics.widthPixels
                        val curH = resources.displayMetrics.heightPixels.coerceAtLeast(1)
                        val snapRight = params.x + sizePx / 2 >= curW / 2
                        val edge = if (snapRight) BubbleEdge.RIGHT else BubbleEdge.LEFT
                        currentEdge = edge
                        params.x = if (snapRight) curW - sizePx + dp(8f) else -dp(8f)
                        runCatching { wm.updateViewLayout(view, params) }
                        val ratio = (params.y.toFloat() / curH).coerceIn(0.12f, 0.88f)
                        val app = application as RitalApplication
                        scope.launch {
                            app.settingsStore.update { it.copy(bubbleEdge = edge, bubbleVerticalRatio = ratio) }
                        }
                    }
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

    private fun applyPosition(edge: BubbleEdge, ratio: Float) {
        val view = bubbleView ?: return
        val params = layoutParams ?: return
        val sizePx = params.width
        val screenW = resources.displayMetrics.widthPixels
        val screenH = resources.displayMetrics.heightPixels
        params.x = if (edge == BubbleEdge.RIGHT) screenW - sizePx + dp(8f) else -dp(8f)
        params.y = (screenH * ratio).toInt().coerceIn(dp(40f), screenH - sizePx - dp(40f))
        runCatching { windowManager?.updateViewLayout(view, params) }
    }

    private fun scheduleFade() {
        handler.removeCallbacks(fadeRunnable)
        handler.postDelayed(fadeRunnable, 2400L)
    }

    private fun openQuickPopup() {
        val intent = Intent(this, ProcessTextActivity::class.java).apply {
            action = ProcessTextActivity.ACTION_BUBBLE_QUICK
            putExtra(ProcessTextActivity.EXTRA_FROM_BUBBLE, true)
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
        handler.removeCallbacksAndMessages(null)
        bubbleView?.let { v -> runCatching { windowManager?.removeView(v) } }
        bubbleView = null
        scope.cancel()
        super.onDestroy()
    }

    private class RitalBubbleOrbView(context: Context) : View(context) {
        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = Color.argb(145, 34, 211, 238)
            strokeWidth = 3f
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

        override fun onDraw(canvas: Canvas) {
            val w = width.toFloat()
            val h = height.toFloat()
            val cx = w / 2f
            val cy = h / 2f
            val r = minOf(w, h) / 2f - 4f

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
