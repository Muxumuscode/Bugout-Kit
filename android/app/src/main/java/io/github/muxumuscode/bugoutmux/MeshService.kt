package io.github.muxumuscode.bugoutmux

import android.app.*
import android.content.Intent
import android.os.*

/** Opt-in only. The room still belongs to the activity. */
class MeshService : Service() {
    companion object {
        @Volatile var until = 0L
            private set
        private const val LIMIT = 2 * 60 * 60 * 1000L
    }
    private val handler = Handler(Looper.getMainLooper())
    private var lock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "END_BOOST") {
            stopSelf()
            return START_NOT_STICKY
        }
        val channel = "mesh_host"
        getSystemService(NotificationManager::class.java)!!.createNotificationChannel(
            NotificationChannel(channel, "Bugout Mesh", NotificationManager.IMPORTANCE_LOW))
        val flagsPi = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val open = PendingIntent.getActivity(this, 1,
            Intent(this, MainActivity::class.java).setAction("$packageName.OPEN_MESH"), flagsPi)
        val end = PendingIntent.getService(this, 2,
            Intent(this, MeshService::class.java).setAction("END_BOOST"), flagsPi)
        val notice = Notification.Builder(this, channel)
            .setSmallIcon(android.R.drawable.stat_notify_chat)
            .setContentTitle("Bugout Mesh · Wi-Fi")
            .setContentText("Screen-off hosting · 2h max. Tap to manage room.")
            .setContentIntent(open).setOngoing(true)
            .addAction(Notification.Action.Builder(null as android.graphics.drawable.Icon?, "End boost", end).build())
            .build()
        startForeground(8401, notice)
        if (!BuildConfig.MESH_FIELD || !MainActivity.roomOpen()) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (lock == null) {
            lock = getSystemService(PowerManager::class.java)!!
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Bugout:MeshHost")
            lock!!.acquire(LIMIT)
            until = SystemClock.elapsedRealtime() + LIMIT
            handler.postDelayed({ stopSelf() }, LIMIT)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        until = 0L
        lock?.let { if (it.isHeld) it.release() }
        lock = null
        super.onDestroy()
    }
}
