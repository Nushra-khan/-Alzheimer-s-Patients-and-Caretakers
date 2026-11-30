package com.alzheimers.care

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.RingtoneManager

/**
 * Notification channels for caregiver alerts. Push messages name one of
 * these ids (see supabase/functions/send-notifications).
 *
 * The emergency channel plays the phone's alarm sound with alarm audio
 * usage. Android's Do Not Disturb lets alarms through by default, so SOS
 * and safe-zone alerts are heard on most phones even in DND. When the user
 * also grants Memora "Do Not Disturb access", the channel is recreated with
 * bypass turned on, which works even when alarms are muted in DND.
 */
object AlertChannels {
    const val EMERGENCY = "memora_emergency_alerts"
    const val CARE = "memora_care_alerts"
    const val INFO = "memora_info_alerts"

    fun ensureCreated(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val dndAccess = manager.isNotificationPolicyAccessGranted

        val existing = manager.getNotificationChannel(EMERGENCY)
        // An app cannot change bypass on an existing channel, so recreate it
        // once DND access has been granted.
        if (existing != null && dndAccess && !existing.canBypassDnd()) {
            manager.deleteNotificationChannel(EMERGENCY)
        }
        if (manager.getNotificationChannel(EMERGENCY) == null) {
            val alarmSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            manager.createNotificationChannel(
                NotificationChannel(
                    EMERGENCY,
                    "Emergency alerts",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "SOS and leaving the safe zone. Loud, and heard in Do Not Disturb."
                    setSound(
                        alarmSound,
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build(),
                    )
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 800, 400, 800, 400, 800)
                    enableLights(true)
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    if (dndAccess) setBypassDnd(true)
                },
            )
        }

        if (manager.getNotificationChannel(CARE) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CARE,
                    "Care alerts",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Missed medicines and the patient's phone going offline."
                    enableVibration(true)
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                },
            )
        }

        if (manager.getNotificationChannel(INFO) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    INFO,
                    "Updates",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = "Low battery on the patient's phone and other updates."
                },
            )
        }
    }

    fun emergencyBypassesDnd(context: Context): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java)
        return manager.getNotificationChannel(EMERGENCY)?.canBypassDnd() ?: false
    }
}
