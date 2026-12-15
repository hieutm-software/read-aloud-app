package com.hieutm.readaloud.read_aloud_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class MediaPlaybackService : Service() {
    companion object {
        private const val CHANNEL_ID = "vocabook_audio_playback"
        private const val NOTIFICATION_ID = 4102
        const val EXTRA_TITLE = "title"
        const val EXTRA_IS_PLAYING = "isPlaying"
        const val ACTION_REWIND = "com.hieutm.vocabook.ACTION_REWIND"
        const val ACTION_TOGGLE = "com.hieutm.vocabook.ACTION_TOGGLE"
        const val ACTION_NEXT_CHAPTER = "com.hieutm.vocabook.ACTION_NEXT_CHAPTER"
        const val ACTION_STOP = "com.hieutm.vocabook.ACTION_STOP"

        @Volatile
        var onMediaAction: ((String) -> Unit)? = null

        fun start(context: Context, title: String, isPlaying: Boolean) {
            val intent = Intent(context, MediaPlaybackService::class.java).apply {
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_IS_PLAYING, isPlaying)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, MediaPlaybackService::class.java))
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var mediaSession: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val session = MediaSession(this, "VocaBookMediaSession").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    onMediaAction?.invoke("play")
                }

                override fun onPause() {
                    onMediaAction?.invoke("pause")
                }

                override fun onSkipToNext() {
                    onMediaAction?.invoke("nextChapter")
                }

                override fun onSkipToPrevious() {
                    onMediaAction?.invoke("rewind")
                }

                override fun onStop() {
                    onMediaAction?.invoke("stop")
                    stopSelf()
                }
            })
            isActive = true
        }
        mediaSession = session
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_REWIND -> {
                onMediaAction?.invoke("rewind")
                return START_NOT_STICKY
            }
            ACTION_TOGGLE -> {
                onMediaAction?.invoke("toggle")
                return START_NOT_STICKY
            }
            ACTION_NEXT_CHAPTER -> {
                onMediaAction?.invoke("nextChapter")
                return START_NOT_STICKY
            }
            ACTION_STOP -> {
                onMediaAction?.invoke("stop")
                stopSelf()
                return START_NOT_STICKY
            }
        }

        val title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }
            ?: "Đang đọc truyện"
        val isPlaying = intent?.getBooleanExtra(EXTRA_IS_PLAYING, true) ?: true

        updateMediaSession(title, isPlaying)
        ensureChannel()
        val notification = buildNotification(title, isPlaying)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        if (isPlaying) {
            acquireWakeLock()
        } else {
            releaseWakeLock()
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        releaseWakeLock()
        mediaSession?.let {
            it.isActive = false
            it.release()
        }
        mediaSession = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
    }

    private fun updateMediaSession(title: String, isPlaying: Boolean) {
        val session = mediaSession ?: return
        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_STOP

        val state = PlaybackState.Builder()
            .setActions(actions)
            .setState(
                if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN,
                if (isPlaying) 1.0f else 0.0f
            )
            .build()
        session.setPlaybackState(state)

        val artwork = runCatching {
            BitmapFactory.decodeResource(resources, R.mipmap.ic_launcher)
        }.getOrNull()
        val metadataBuilder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, "VocaBook")
        if (artwork != null) {
            metadataBuilder.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, artwork)
        }
        session.setMetadata(metadataBuilder.build())
        session.isActive = true
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "VocaBook Đang Đọc",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Điều khiển & giữ âm thanh đọc truyện khi tắt màn hình"
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun serviceActionPendingIntent(action: String, requestCode: Int): PendingIntent {
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val intent = Intent(this, MediaPlaybackService::class.java).apply {
            this.action = action
        }
        return PendingIntent.getService(this, requestCode, intent, piFlags)
    }

    private fun addNotifAction(
        builder: Notification.Builder,
        iconRes: Int,
        label: String,
        pendingIntent: PendingIntent
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            builder.addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(this, iconRes),
                    label,
                    pendingIntent
                ).build()
            )
        } else {
            @Suppress("DEPRECATION")
            builder.addAction(iconRes, label, pendingIntent)
        }
    }

    private fun buildNotification(subtitle: String, isPlaying: Boolean): Notification {
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(this, 0, openIntent, piFlags)

        val toggleIconRes = if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        val toggleLabel = if (isPlaying) "Tạm dừng" else "Tiếp tục"

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val mediaStyle = Notification.MediaStyle()
            .setShowActionsInCompactView(0, 1, 2)
        mediaSession?.sessionToken?.let { mediaStyle.setMediaSession(it) }

        builder
            .setContentTitle(subtitle)
            .setContentText("VocaBook")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(isPlaying)
            .setContentIntent(openPending)
            .setStyle(mediaStyle)

        addNotifAction(
            builder,
            android.R.drawable.ic_media_previous,
            "Lùi câu",
            serviceActionPendingIntent(ACTION_REWIND, 1)
        )
        addNotifAction(
            builder,
            toggleIconRes,
            toggleLabel,
            serviceActionPendingIntent(ACTION_TOGGLE, 2)
        )
        addNotifAction(
            builder,
            android.R.drawable.ic_media_next,
            "Chương tiếp",
            serviceActionPendingIntent(ACTION_NEXT_CHAPTER, 3)
        )
        addNotifAction(
            builder,
            android.R.drawable.ic_menu_close_clear_cancel,
            "Dừng",
            serviceActionPendingIntent(ACTION_STOP, 4)
        )

        return builder.build()
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "VocaBook::AudioWakeLock")
            }
            if (wakeLock?.isHeld == false) {
                wakeLock?.acquire(4 * 60 * 60 * 1000L)
            }
        } catch (_: Exception) {}
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {}
    }
}
