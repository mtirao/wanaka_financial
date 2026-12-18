package com.mtirao.personalfinancial

import android.app.Application
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import com.mtirao.personalfinancial.data.AppContainer
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.osmdroid.config.Configuration

class PersonalFinancialApplication : Application() {
    lateinit var container: AppContainer
        private set

    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onCreate() {
        super.onCreate()
        // Compliant User-Agent required by OpenStreetMap / osmdroid tile policy.
        Configuration.getInstance().userAgentValue = "PersonalFinancialAndroid/${BuildConfig.VERSION_NAME}"
        container = AppContainer(this)

        // Sync pending offline expenses whenever the app returns to the foreground.
        ProcessLifecycleOwner.get().lifecycle.addObserver(
            object : DefaultLifecycleObserver {
                override fun onStart(owner: LifecycleOwner) {
                    appScope.launch { container.syncService.syncNow() }
                }
            }
        )
    }
}
