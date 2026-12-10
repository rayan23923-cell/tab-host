package com.clinichost.app.service

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkerParameters
import androidx.work.WorkManager
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Runs [BackupManager.backup] on a schedule, with no one around to click "Backup now" —
 * see [ServerSettingsStore.autoBackupEnabled], off by default.
 *
 * [BackupManager] requires the server stopped (a plain file copy is only correct with no
 * concurrent writer — see its own doc comment), so a scheduled backup has to stop the server
 * first and restart it afterward if it was running. That means every automatic backup causes a
 * real, if brief (a few seconds), interruption for anyone connected at the time — an accepted
 * trade-off for "don't rely on a human remembering", not something to hide from the operator,
 * which is why the setting's own description says so up front.
 */
class BackupWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        val wasRunning = ClinicHostForegroundService.statusFlow.value is ServerStatus.Running
        if (wasRunning) {
            ClinicHostForegroundService.stop(applicationContext)
            val stopped = withTimeoutOrNull(30_000) {
                ClinicHostForegroundService.statusFlow.first { it is ServerStatus.Stopped }
            }
            if (stopped == null) return Result.retry() // didn't stop in time; try again later rather than risk a torn copy
        }

        val result = BackupManager.backup(applicationContext)
        BackupManager.pruneOldBackups(applicationContext, keep = KEEP_BACKUPS)

        if (wasRunning) {
            ClinicHostForegroundService.start(applicationContext)
        }

        return if (result.isSuccess) Result.success() else Result.retry()
    }

    companion object {
        private const val KEEP_BACKUPS = 7
        private const val UNIQUE_WORK_NAME = "clinic_host_auto_backup"

        fun schedule(context: Context) {
            val request = PeriodicWorkRequestBuilder<BackupWorker>(24, TimeUnit.HOURS).build()
            WorkManager.getInstance(context)
                .enqueueUniquePeriodicWork(UNIQUE_WORK_NAME, ExistingPeriodicWorkPolicy.KEEP, request)
        }

        fun cancel(context: Context) {
            WorkManager.getInstance(context).cancelUniqueWork(UNIQUE_WORK_NAME)
        }
    }
}
