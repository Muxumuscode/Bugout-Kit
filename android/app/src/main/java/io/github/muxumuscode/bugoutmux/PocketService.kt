package io.github.muxumuscode.bugoutmux

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.IBinder
import android.os.PowerManager

/** Keeps pocket downloads going with the screen off or the app in the background, with a progress notification. */
class PocketService : Service() {
    private var loop: Thread? = null
    private var lastId = 0
    override fun onBind(i: Intent?): IBinder? = null

    private fun note(text: String, title: String = "Bugout Kit: getting the pocket pack"): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("pocket", "Downloads", NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, "pocket").setSmallIcon(android.R.drawable.stat_sys_download).setContentTitle(title)
            .setContentText(text).setOngoing(true).setContentIntent(open).build()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Android 15 allows about 6 hours a day of this in the background; after that it refuses until the app is opened again.
        if (runCatching { startForeground(1, note("Starting…"), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) }.isFailure) { stopSelf(startId); return START_NOT_STICKY }
        synchronized(this) { lastId = startId; if (loop == null) loop = watcher().apply { isDaemon = true; start() } }
        return START_NOT_STICKY
    }

    /** Android's daily limit for background downloads is used up: stop the notification (else Android closes the app). Downloads go on while the app is open, and resume. */
    override fun onTimeout(startId: Int, fgsType: Int) { synchronized(this) { loop = null }; stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }

    private fun watcher() = Thread {
            val wake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "bugoutmux:pocket")
            @Suppress("DEPRECATION") val wifi = (applicationContext.getSystemService(WIFI_SERVICE) as WifiManager).createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "bugoutmux:pocket")
            wake.acquire(12 * 3600_000L); wifi.acquire()
            try {
                Thread.sleep(1500)   // the worker starts right after this service
                val nm = getSystemService(NotificationManager::class.java)
                while (busyOrDone()) { nm.notify(1, if (Pocket.busy) note(Pocket.summary()) else note("Ask Bugout is answering…", "Bugout Kit")); Thread.sleep(2000) }
            } finally { runCatching { wifi.release() }; runCatching { wake.release() } }
        }

    /** Nothing left to do: close, all in one step, so work that starts at this very moment gets a new watcher instead of none. */
    @Synchronized private fun busyOrDone(): Boolean {
        if (loop !== Thread.currentThread()) return false   // stopped by Android's limit
        if (Pocket.busy || Pocket.aiBusy) return true
        loop = null; stopForeground(STOP_FOREGROUND_REMOVE); stopSelf(lastId); return false
    }
}
