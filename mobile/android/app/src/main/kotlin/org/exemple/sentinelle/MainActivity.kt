package org.exemple.sentinelle

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "org.exemple.calc/platform"
    // Les alias du manifeste sont relatifs au namespace (org.exemple.sentinelle), pas à l'applicationId.
    private val classPackage = "org.exemple.sentinelle"
    private val aliases = mapOf(
        "calculator" to "AliasCalculator",
        "notes" to "AliasNotes",
        "weather" to "AliasWeather",
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        // Interdit captures d'écran, enregistrement d'écran et aperçu dans les applications récentes.
        // Seule exception : un build de débogage (essais sur émulateur), jamais la version diffusée.
        val debuggable = (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (!debuggable) {
            window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "setDisguise" -> {
                    val key = call.arguments as? String
                    if (key == null || !aliases.containsKey(key)) {
                        result.error("bad_arg", "déguisement inconnu", null)
                    } else {
                        setDisguise(key)
                        result.success(null)
                    }
                }
                "requestUninstall" -> {
                    // Une application ne peut pas se désinstaller seule : on ouvre la confirmation du système.
                    val intent = Intent(Intent.ACTION_DELETE, Uri.parse("package:$packageName"))
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Active l'alias demandé avant de désactiver les autres, pour qu'il y en ait toujours un. */
    private fun setDisguise(key: String) {
        val pm = packageManager
        aliases.forEach { (k, name) ->
            if (k == key) {
                pm.setComponentEnabledSetting(
                    ComponentName(this, "$classPackage.$name"),
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
            }
        }
        aliases.forEach { (k, name) ->
            if (k != key) {
                pm.setComponentEnabledSetting(
                    ComponentName(this, "$classPackage.$name"),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
            }
        }
    }
}
