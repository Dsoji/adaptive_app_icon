package com.sojku.adaptive_app_icon

import android.app.Activity
import android.app.Application
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Bundle
import io.flutter.embedding.engine.plugins.FlutterPlugin

/**
 * Android implementation of the `adaptive_app_icon` plugin.
 *
 * Icon switching toggles `<activity-alias>` components with
 * [PackageManager.setComponentEnabledSetting]; exactly one launcher component is
 * enabled at a time. The main `<activity>` is never toggled.
 *
 * Because Android finishes the current task when the launcher component it was
 * launched through is disabled, the switch is (by default) deferred until the
 * app is next backgrounded — so the app never visibly closes. Callers can opt
 * into [AndroidApplyMode.IMMEDIATELY] instead.
 */
class DynamicAppIconPlugin :
    FlutterPlugin,
    DynamicAppIconHostApi,
    Application.ActivityLifecycleCallbacks {
    private lateinit var context: Context
    private var application: Application? = null
    private var startedActivities = 0
    private var pending: PendingSwitch? = null

    private data class PendingSwitch(
        val components: List<AndroidIconComponent>,
        val target: AndroidIconComponent,
    )

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        (context.applicationContext as? Application)?.let {
            application = it
            it.registerActivityLifecycleCallbacks(this)
        }
        DynamicAppIconHostApi.setUp(binding.binaryMessenger, this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        application?.unregisterActivityLifecycleCallbacks(this)
        application = null
        DynamicAppIconHostApi.setUp(binding.binaryMessenger, null)
    }

    override fun setIcon(
        request: SetIconRequest,
        callback: (Result<Unit>) -> Unit,
    ) {
        val components = request.androidComponents
        if (components.isNullOrEmpty()) {
            callback(
                Result.failure(
                    FlutterError("UNSUPPORTED", "No icon components were provided.", null),
                ),
            )
            return
        }

        val target =
            if (request.iconName == null) {
                components.firstOrNull { it.isDefault }
            } else {
                components.firstOrNull { it.iconName == request.iconName }
            }
        if (target == null) {
            callback(
                Result.failure(
                    FlutterError("BAD_ARGS", "Unknown icon '${request.iconName}'.", null),
                ),
            )
            return
        }

        when (request.applyMode) {
            AndroidApplyMode.IMMEDIATELY -> {
                try {
                    applyNow(components, target)
                    pending = null
                    callback(Result.success(Unit))
                } catch (e: Exception) {
                    callback(
                        Result.failure(
                            FlutterError(
                                "SET_FAILED",
                                e.message ?: "Failed to set icon.",
                                e.toString(),
                            ),
                        ),
                    )
                }
            }
            AndroidApplyMode.WHEN_BACKGROUNDED -> {
                // Queue the change; it is applied in onActivityStopped once the
                // app is no longer visible. If we're already backgrounded, apply
                // straight away.
                pending = PendingSwitch(components, target)
                if (startedActivities <= 0) {
                    runCatching { applyNow(components, target) }
                    pending = null
                }
                callback(Result.success(Unit))
            }
        }
    }

    private fun applyNow(
        components: List<AndroidIconComponent>,
        target: AndroidIconComponent,
    ) {
        val pm = context.packageManager
        val pkg = context.packageName
        for (component in components) {
            val enable = component.componentName == target.componentName
            val newState =
                if (enable) {
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                } else {
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                }
            val name = ComponentName(pkg, component.componentName)
            if (pm.getComponentEnabledSetting(name) == newState) continue
            pm.setComponentEnabledSetting(name, newState, PackageManager.DONT_KILL_APP)
        }
    }

    override fun getIcon(androidComponents: List<AndroidIconComponent>?): String? {
        // Reflect a queued (not-yet-applied) change so the UI stays consistent.
        pending?.let { return if (it.target.isDefault) null else it.target.iconName }

        val components = androidComponents ?: return null
        val pm = context.packageManager
        val pkg = context.packageName
        for (component in components) {
            val state = pm.getComponentEnabledSetting(ComponentName(pkg, component.componentName))
            val enabled =
                when (state) {
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
                    else -> component.isDefault
                }
            if (enabled) {
                return if (component.isDefault) null else component.iconName
            }
        }
        return null
    }

    override fun isSupported(): Boolean = true

    // --- Application.ActivityLifecycleCallbacks -------------------------------

    override fun onActivityStarted(activity: Activity) {
        startedActivities++
    }

    override fun onActivityStopped(activity: Activity) {
        startedActivities--
        if (startedActivities <= 0) {
            pending?.let {
                runCatching { applyNow(it.components, it.target) }
                pending = null
            }
        }
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}

    override fun onActivityResumed(activity: Activity) {}

    override fun onActivityPaused(activity: Activity) {}

    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}

    override fun onActivityDestroyed(activity: Activity) {}
}
