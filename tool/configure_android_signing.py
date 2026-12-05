from pathlib import Path
import base64
import os
import re

encoded = os.environ.get("SADI_KEYSTORE_BASE64", "").strip()
password = os.environ.get("SADI_KEYSTORE_PASSWORD", "")
if not encoded or not password:
    raise SystemExit("Missing SADI_KEYSTORE_BASE64 or SADI_KEYSTORE_PASSWORD GitHub secret")

try:
    key_bytes = base64.b64decode(encoded, validate=True)
except Exception as exc:
    raise SystemExit(f"Invalid SADI_KEYSTORE_BASE64 secret: {exc}")
if len(key_bytes) < 1000:
    raise SystemExit("Decoded keystore is unexpectedly small")

key_path = Path("android/app/sadi-upload-key.jks")
key_path.write_bytes(key_bytes)
Path("android/key.properties").write_text(
    "storePassword=" + password + "\n"
    "keyPassword=" + password + "\n"
    "keyAlias=sadi-upload\n"
    "storeFile=app/sadi-upload-key.jks\n",
    encoding="utf-8",
)

kts = Path("android/app/build.gradle.kts")
groovy = Path("android/app/build.gradle")

if kts.exists():
    gradle_path = kts
    gradle = kts.read_text(encoding="utf-8")
    if "keystoreProperties" not in gradle:
        imports = "import java.io.FileInputStream\nimport java.util.Properties\n\n"
        gradle = imports + gradle
        marker = "android {"
        if marker not in gradle:
            raise SystemExit("Could not locate android block in build.gradle.kts")
        props = (
            'val keystoreProperties = Properties().apply {\n'
            '    load(FileInputStream(rootProject.file("key.properties")))\n'
            '}\n\n'
        )
        gradle = gradle.replace(marker, props + marker, 1)
    if "create(\"release\")" not in gradle:
        signing = '''    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
        }
    }

'''
        if "    buildTypes {" not in gradle:
            raise SystemExit("Could not locate buildTypes block in build.gradle.kts")
        gradle = gradle.replace("    buildTypes {", signing + "    buildTypes {", 1)
    gradle, count = re.subn(
        r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
        'signingConfig = signingConfigs.getByName("release")',
        gradle,
        count=1,
    )
    if count == 0 and 'signingConfig = signingConfigs.getByName("release")' not in gradle:
        gradle = re.sub(
            r'(buildTypes\s*\{\s*release\s*\{)',
            r'\1\n            signingConfig = signingConfigs.getByName("release")',
            gradle,
            count=1,
        )
        if 'signingConfig = signingConfigs.getByName("release")' not in gradle:
            raise SystemExit("Could not configure release signing in Kotlin Gradle file")
elif groovy.exists():
    gradle_path = groovy
    gradle = groovy.read_text(encoding="utf-8")
    if "keystoreProperties" not in gradle:
        imports = "import java.io.FileInputStream\nimport java.util.Properties\n\n"
        gradle = imports + gradle
        marker = "android {"
        if marker not in gradle:
            raise SystemExit("Could not locate android block in build.gradle")
        props = (
            "def keystoreProperties = new Properties()\n"
            'def keystorePropertiesFile = rootProject.file("key.properties")\n'
            "keystoreProperties.load(new FileInputStream(keystorePropertiesFile))\n\n"
        )
        gradle = gradle.replace(marker, props + marker, 1)
    if "signingConfigs {" not in gradle:
        signing = """    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile file(keystoreProperties['storeFile'])
            storePassword keystoreProperties['storePassword']
        }
    }

"""
        if "    buildTypes {" not in gradle:
            raise SystemExit("Could not locate buildTypes block in build.gradle")
        gradle = gradle.replace("    buildTypes {", signing + "    buildTypes {", 1)
    gradle, count = re.subn(
        r'signingConfig\s+signingConfigs\.debug',
        'signingConfig signingConfigs.release',
        gradle,
        count=1,
    )
    if count == 0 and "signingConfig signingConfigs.release" not in gradle:
        gradle = re.sub(
            r'(buildTypes\s*\{\s*release\s*\{)',
            r'\1\n            signingConfig signingConfigs.release',
            gradle,
            count=1,
        )
        if "signingConfig signingConfigs.release" not in gradle:
            raise SystemExit("Could not configure release signing in Groovy Gradle file")
else:
    raise SystemExit("Android app Gradle file not found")

gradle_path.write_text(gradle, encoding="utf-8")
print("Release signing configured; keystore decoded and Gradle release config updated.")
