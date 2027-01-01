package com.dw.scrobr

import android.app.Application
import androidx.work.Configuration

/**
 * The app's Application class. WorkManager is not initialised by its startup
 * provider (the manifest removes it), so it is configured here on demand: the
 * first call to [androidx.work.WorkManager.getInstance] asks the application
 * context for its configuration. That also happens when Android starts a
 * worker in a cold process (the scheduled backup, the calendar refresh, or a
 * watch mark retry), where the app's own code has not run yet.
 */
class ScrobrApplication : Application(), Configuration.Provider {
    override val workManagerConfiguration: Configuration
        get() = Configuration.Builder().build()
}
