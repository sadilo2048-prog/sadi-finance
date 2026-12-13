#!/usr/bin/env python3
"""Install the Sadi Finance launcher icon into the generated Android project."""
from pathlib import Path
import re

ROOT = Path("android/app/src/main")
RES = ROOT / "res"
(RES / "drawable").mkdir(parents=True, exist_ok=True)
(RES / "mipmap-anydpi").mkdir(parents=True, exist_ok=True)
(RES / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
(RES / "values").mkdir(parents=True, exist_ok=True)

(RES / "drawable/sadi_launcher_foreground.xml").write_text(r'''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#B87918" android:pathData="M25,76 L25,57 Q25,55 27,54 L36,51 Q38,50 38,53 L38,76 Z"/>
    <path android:fillColor="#C88A25" android:pathData="M40,76 L40,48 Q40,46 42,45 L51,42 Q53,41 53,44 L53,76 Z"/>
    <path android:fillColor="#E7B94F" android:pathData="M55,76 L55,39 Q55,37 57,36 L66,33 Q68,32 68,35 L68,76 Z"/>
    <path android:fillColor="#F2D477" android:pathData="M70,76 L70,30 Q70,28 72,27 L81,24 Q83,23 83,26 L83,76 Z"/>
    <path android:fillColor="#FFF0A0" android:pathData="M18,57 C27,42 41,34 54,30 C66,26 78,25 88,17 C81,29 74,37 63,42 C49,48 34,53 25,66 Z"/>
    <path android:fillColor="#E7B94F" android:pathData="M78,15 L91,12 L87,26 Z"/>
    <path android:fillColor="#FFF0A0" android:pathData="M17,72 C34,82 57,81 74,71 C83,66 88,59 91,50 L95,52 C92,64 85,73 76,78 C57,89 33,89 15,77 Z"/>
</vector>''', encoding="utf-8")
(RES / "drawable/sadi_launcher_legacy.xml").write_text(r'''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#101114" android:pathData="M0,0 H108 V108 H0 Z"/>
    <path android:fillColor="#D7A13A" android:pathData="M8,8 H100 V100 H8 Z"/>
    <path android:fillColor="#17191E" android:pathData="M10,10 H98 V98 H10 Z"/>
    <path android:fillColor="#B87918" android:pathData="M25,76 L25,57 Q25,55 27,54 L36,51 Q38,50 38,53 L38,76 Z"/>
    <path android:fillColor="#C88A25" android:pathData="M40,76 L40,48 Q40,46 42,45 L51,42 Q53,41 53,44 L53,76 Z"/>
    <path android:fillColor="#E7B94F" android:pathData="M55,76 L55,39 Q55,37 57,36 L66,33 Q68,32 68,35 L68,76 Z"/>
    <path android:fillColor="#F2D477" android:pathData="M70,76 L70,30 Q70,28 72,27 L81,24 Q83,23 83,26 L83,76 Z"/>
    <path android:fillColor="#FFF0A0" android:pathData="M18,57 C27,42 41,34 54,30 C66,26 78,25 88,17 C81,29 74,37 63,42 C49,48 34,53 25,66 Z"/>
    <path android:fillColor="#E7B94F" android:pathData="M78,15 L91,12 L87,26 Z"/>
    <path android:fillColor="#FFF0A0" android:pathData="M17,72 C34,82 57,81 74,71 C83,66 88,59 91,50 L95,52 C92,64 85,73 76,78 C57,89 33,89 15,77 Z"/>
    <path android:fillColor="#FFF0A0" android:fillType="evenOdd" android:pathData="M8,8 H100 V100 H8 Z M11,11 V97 H97 V11 Z"/>
</vector>''', encoding="utf-8")
(RES / "mipmap-anydpi/ic_launcher.xml").write_text(r'''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#101114" android:pathData="M0,0 H108 V108 H0 Z"/>
    <path android:fillColor="#D7A13A" android:pathData="M8,8 H100 V100 H8 Z"/>
    <path android:fillColor="#17191E" android:pathData="M10,10 H98 V98 H10 Z"/>
    <path android:fillColor="#B87918" android:pathData="M25,76 L25,57 Q25,55 27,54 L36,51 Q38,50 38,53 L38,76 Z"/>
    <path android:fillColor="#C88A25" android:pathData="M40,76 L40,48 Q40,46 42,45 L51,42 Q53,41 53,44 L53,76 Z"/>
    <path android:fillColor="#E7B94F" android:pathData="M55,76 L55,39 Q55,37 57,36 L66,33 Q68,32 68,35 L68,76 Z"/>
    <path android:fillColor="#F2D477" android:pathData="M70,76 L70,30 Q70,28 72,27 L81,24 Q83,23 83,26 L83,76 Z"/>
    <path android:fillColor="#FFF0A0" android:pathData="M18,57 C27,42 41,34 54,30 C66,26 78,25 88,17 C81,29 74,37 63,42 C49,48 34,53 25,66 Z"/>
    <path android:fillColor="#E7B94F" android:pathData="M78,15 L91,12 L87,26 Z"/>
    <path android:fillColor="#FFF0A0" android:pathData="M17,72 C34,82 57,81 74,71 C83,66 88,59 91,50 L95,52 C92,64 85,73 76,78 C57,89 33,89 15,77 Z"/>
</vector>''', encoding="utf-8")
(RES / "mipmap-anydpi-v26/ic_launcher.xml").write_text(r'''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/sadi_icon_background"/>
    <foreground android:drawable="@drawable/sadi_launcher_foreground"/>
</adaptive-icon>
''', encoding="utf-8")
(RES / "values/sadi_launcher_colors.xml").write_text(r'''<?xml version="1.0" encoding="utf-8"?>
<resources><color name="sadi_icon_background">#101114</color></resources>
''', encoding="utf-8")

manifest = ROOT / "AndroidManifest.xml"
if not manifest.exists():
    raise SystemExit("AndroidManifest.xml not found after flutter create")
content = manifest.read_text(encoding="utf-8")
app = re.search(r"<application\b[^>]*>", content, flags=re.DOTALL)
if not app:
    raise SystemExit("application tag not found in AndroidManifest.xml")
tag = app.group(0)
if re.search(r'android:icon\s*=', tag):
    tag = re.sub(r'android:icon\s*=\s*"[^"]+"', 'android:icon="@mipmap/ic_launcher"', tag)
else:
    tag = tag[:-1] + ' android:icon="@mipmap/ic_launcher">'
manifest.write_text(content[:app.start()] + tag + content[app.end():], encoding="utf-8")
print("Sadi Finance launcher icon configured (legacy + adaptive).")
