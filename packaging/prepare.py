"""Prepare native runners using the CI-provided Flutter SDK."""
import pathlib
import shutil
import subprocess
import sys
from brand_icons import install_brand_icons

platform = sys.argv[1]
root = pathlib.Path(__file__).resolve().parent.parent
app = root / "buildapp"
subprocess.run(["flutter" + (".bat" if sys.platform == "win32" else ""), "create",
                "--platforms=" + platform, "--org", "io.flowdrop", "--project-name", "flowdrop",
                str(app)], check=True, shell=sys.platform == "win32")
for folder in ("lib", "test"):
    shutil.rmtree(app / folder, ignore_errors=True)
    shutil.copytree(root / folder, app / folder)
shutil.copyfile(root / "pubspec.yaml", app / "pubspec.yaml")
install_brand_icons(app, platform)
if platform == "android":
    gradle = app / "android/app/build.gradle.kts"
    if not gradle.exists():
        raise RuntimeError("Expected Flutter Kotlin Gradle template")
    source = gradle.read_text(encoding="utf-8")
    if source.count("android {") != 1:
        raise RuntimeError("Unexpected Flutter Gradle template")
    source = source.replace("android {", "android {\n    packaging {\n        jniLibs { useLegacyPackaging = true }\n    }", 1)
    gradle.write_text(source, encoding="utf-8")
    manifest = app / "android/app/src/main/AndroidManifest.xml"
    content = manifest.read_text(encoding="utf-8")
    content = content.replace("<application", '<uses-permission android:name="android.permission.INTERNET" />\n    <application android:usesCleartextTraffic="true"', 1)
    content = content.replace('android:label="flowdrop"', 'android:label="FlowDrop"')
    manifest.write_text(content, encoding="utf-8")
    content = manifest.read_text(encoding="utf-8")
    content = content.replace(
        '<application',
        '<uses-permission android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE" />\n'
        '    <uses-permission android:name="android.permission.ACCESS_LOCAL_NETWORK" />\n'
        '    <application', 1)
    content = content.replace(
        '</application>',
        '    <provider android:name=".ReceivedFileProvider" '
        'android:authorities="${applicationId}.received" '
        'android:exported="false" android:grantUriPermissions="true" />\n'
        '    </application>', 1)
    manifest.write_text(content, encoding="utf-8")
    activity = app / "android/app/src/main/kotlin/io/flowdrop/flowdrop/MainActivity.kt"
    activity.write_text("""package io.flowdrop.flowdrop

import android.content.Context
import android.content.ClipData
import android.content.Intent
import android.content.ActivityNotFoundException
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val permission = "android.permission.ACCESS_LOCAL_NETWORK"
    private val requestCode = 5318
    private var pending: MethodChannel.Result? = null
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flowdrop/files")
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                } else {
                    try {
                        val path = call.argument<String>("path") ?: throw IllegalArgumentException("Missing file")
                        val uri = ReceivedFileProvider.register(this, path)
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, contentResolver.getType(uri))
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            clipData = ClipData.newRawUri("FlowDrop file", uri)
                        }
                        startActivity(intent)
                        result.success(null)
                    } catch (_: ActivityNotFoundException) {
                        result.error("NO_VIEWER", "No installed app can open this file.", null)
                    } catch (_: Exception) {
                        result.error("OPEN_FAILED", "Could not open the saved file.", null)
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flowdrop/network")
            .setMethodCallHandler { call, result ->
                if (call.method != "ensurePermission") {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT < 37 ||
                           checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
                    result.success(true)
                } else if (pending != null) {
                    result.success(false)
                } else {
                    pending = result
                    requestPermissions(arrayOf(permission), requestCode)
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>,
                                            grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == this.requestCode) {
            pending?.success(grantResults.isNotEmpty() &&
                             grantResults[0] == PackageManager.PERMISSION_GRANTED)
            pending = null
        }
    }

    override fun onResume() {
        super.onResume()
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            multicastLock = wifi.createMulticastLock("flowdrop-discovery").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Exception) { }
    }

    override fun onPause() {
        try { if (multicastLock?.isHeld == true) multicastLock?.release() } catch (_: Exception) { }
        multicastLock = null
        super.onPause()
    }
}
""", encoding="utf-8")
    shutil.copyfile(root / "packaging/android/ReceivedFileProvider.kt", activity.parent / "ReceivedFileProvider.kt")
