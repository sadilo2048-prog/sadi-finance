from pathlib import Path
import re

APPLICATION_ID = "com.sadilo.sadifinance"

manifest = Path("android/app/src/main/AndroidManifest.xml")
text = manifest.read_text(encoding="utf-8")
permission = '    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>'
if "android.permission.RECEIVE_BOOT_COMPLETED" not in text:
    text = text.replace("<application", permission + "\n    <application", 1)

receivers = """        <receiver
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"
            android:exported="false" />
        <receiver
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver"
            android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
"""
if "ScheduledNotificationReceiver" not in text:
    text = text.replace("</application>", receivers + "    </application>", 1)
manifest.write_text(text, encoding="utf-8")

kts = Path("android/app/build.gradle.kts")
groovy = Path("android/app/build.gradle")
if kts.exists():
    gradle_path = kts
    gradle = kts.read_text(encoding="utf-8")
    if "isCoreLibraryDesugaringEnabled" not in gradle:
        gradle = re.sub(r"(compileOptions\s*\{)", r"\1\n        isCoreLibraryDesugaringEnabled = true", gradle, count=1)
    if "desugar_jdk_libs" not in gradle:
        gradle += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
elif groovy.exists():
    gradle_path = groovy
    gradle = groovy.read_text(encoding="utf-8")
    if "coreLibraryDesugaringEnabled" not in gradle:
        gradle = re.sub(r"(compileOptions\s*\{)", r"\1\n        coreLibraryDesugaringEnabled true", gradle, count=1)
    if "desugar_jdk_libs" not in gradle:
        gradle += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n}\n'
else:
    raise SystemExit("Android app Gradle file not found")

# Workmanager's Android implementation requires API 23 or newer.
if "minSdk = flutter.minSdkVersion" in gradle:
    gradle = gradle.replace("minSdk = flutter.minSdkVersion", "minSdk = 23")
if "minSdkVersion flutter.minSdkVersion" in gradle:
    gradle = gradle.replace("minSdkVersion flutter.minSdkVersion", "minSdkVersion 23")

pattern = r'applicationId\s*(?:=\s*)?["\'][^"\']+["\']'
gradle, count = re.subn(pattern, f'applicationId = "{APPLICATION_ID}"', gradle, count=1)
if count != 1:
    raise SystemExit("Could not set exactly one Android applicationId")
gradle_path.write_text(gradle, encoding="utf-8")

print(f"Android notifications configured; applicationId={APPLICATION_ID}")
