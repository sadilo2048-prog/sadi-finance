from pathlib import Path
import re

root = Path("android/app/src/main")
manifest = root / "AndroidManifest.xml"
if not manifest.exists():
    raise SystemExit("AndroidManifest.xml not found")

text = manifest.read_text(encoding="utf-8")
permission = '    <uses-permission android:name="android.permission.RECEIVE_SMS"/>'
if "android.permission.RECEIVE_SMS" not in text:
    marker = re.search(r"<application\\b", text)
    if not marker:
        raise SystemExit("application tag not found")
    text = text[:marker.start()] + permission + "\\n    " + text[marker.start():]

receiver = """        <receiver
            android:name=".BankSmsReceiver"
            android:enabled="true"
            android:exported="true"
            android:permission="android.permission.BROADCAST_SMS">
            <intent-filter android:priority="500">
                <action android:name="android.provider.Telephony.SMS_RECEIVED" />
            </intent-filter>
        </receiver>
"""
if "BankSmsReceiver" not in text:
    text = text.replace("</application>", receiver + "    </application>", 1)
manifest.write_text(text, encoding="utf-8")

activity = next(root.rglob("MainActivity.kt"), None)
if activity is None:
    raise SystemExit("MainActivity.kt not found")
match = re.search(
    r"^\\s*package\\s+([A-Za-z0-9_.]+)",
    activity.read_text(encoding="utf-8"),
    re.M,
)
if not match:
    raise SystemExit("MainActivity package not found")
package = match.group(1)

activity_source = """package PACKAGE_NAME
import android.Manifest
import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray

class MainActivity : FlutterActivity() {
    private val channelName = "com.sadi.finance/bank_sms"
    private val requestCode = 7301
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasSmsPermission" -> result.success(
                        checkSelfPermission(Manifest.permission.RECEIVE_SMS) ==
                            PackageManager.PERMISSION_GRANTED
                    )
                    "requestSmsPermission" -> {
                        if (checkSelfPermission(Manifest.permission.RECEIVE_SMS) ==
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            result.success(true)
                        } else if (permissionResult != null) {
                            result.error(
                                "REQUEST_IN_PROGRESS",
                                "Permission request already active.",
                                null
                            )
                        } else {
                            permissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECEIVE_SMS),
                                requestCode
                            )
                        }
                    }
                    "peekPendingMessages" -> {
                        val prefs = getSharedPreferences(
                            "FlutterSharedPreferences",
                            MODE_PRIVATE
                        )
                        result.success(
                            prefs.getString("flutter.sf_pending_bank_sms_v1", "[]") ?: "[]"
                        )
                    }
                    "ackPendingMessages" -> {
                        val ids = (call.argument<List<String>>("ids") ?: emptyList()).toSet()
                        if (ids.isEmpty()) {
                            result.success(true)
                        } else {
                            val prefs = getSharedPreferences(
                                "FlutterSharedPreferences",
                                MODE_PRIVATE
                            )
                            val key = "flutter.sf_pending_bank_sms_v1"
                            val current = try {
                                JSONArray(prefs.getString(key, "[]") ?: "[]")
                            } catch (_: Exception) {
                                JSONArray()
                            }
                            val remaining = JSONArray()
                            for (index in 0 until current.length()) {
                                val message = current.optJSONObject(index) ?: continue
                                if (!ids.contains(message.optString("id"))) {
                                    remaining.put(message)
                                }
                            }
                            result.success(
                                prefs.edit().putString(key, remaining.toString()).commit()
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == this.requestCode) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            permissionResult?.success(granted)
            permissionResult = null
        }
    }
}
""".replace("PACKAGE_NAME", package)
activity.write_text(activity_source, encoding="utf-8")

receiver_source = """package PACKAGE_NAME
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest

class BankSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if (messages.isNullOrEmpty()) return

        val sender = messages.firstOrNull()?.originatingAddress?.trim().orEmpty()
        val body = messages.joinToString(separator = "") { it.messageBody.orEmpty() }
        if (sender.isBlank() || body.isBlank()) return

        // Keep unrelated personal SMS out of the local finance inbox.
        val bankTerms = listOf(
            "مانده", "موجودی", "برداشت", "واریز", "حساب",
            "تراکنش", "پرداخت", "بانک"
        )
        if (bankTerms.none { body.contains(it, ignoreCase = true) }) return

        val receivedAt = messages.firstOrNull()?.timestampMillis
            ?: System.currentTimeMillis()
        val id = MessageDigest.getInstance("SHA-256")
            .digest("$sender|$receivedAt|$body".toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }

        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences",
            Context.MODE_PRIVATE
        )
        val key = "flutter.sf_pending_bank_sms_v1"
        val current = try {
            JSONArray(prefs.getString(key, "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        for (index in 0 until current.length()) {
            if (current.optJSONObject(index)?.optString("id") == id) return
        }

        current.put(JSONObject().apply {
            put("id", id)
            put("sender", sender)
            put("body", body)
            put("receivedAt", receivedAt)
        })
        // Do not discard older unprocessed messages. The app acknowledges each
        // item only after its local inbox copy has been committed.
        if (!prefs.edit().putString(key, current.toString()).commit()) {
            android.util.Log.e("BankSmsReceiver", "Could not persist incoming bank SMS")
        }
    }
}
""".replace("PACKAGE_NAME", package)
(activity.parent / "BankSmsReceiver.kt").write_text(receiver_source, encoding="utf-8")
print("Android SMS receiver and durable local queue configured.")
