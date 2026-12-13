#!/usr/bin/env python3
"""Install the exact approved Sadi Finance image as Android launcher icon."""
from pathlib import Path
import re
import shutil

ROOT = Path("android/app/src/main")
RES = ROOT / "res"
SOURCE = Path("assets/brand/android/sadi_launcher_exact.jpg")

if not SOURCE.is_file():
    raise SystemExit(f"Approved launcher image not found: {SOURCE}")

# The approved artwork is preserved as one image. Its black safe-area padding
# keeps the gold frame clear of Android's adaptive-icon mask.
for density in ("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"):
    target = RES / f"mipmap-{density}"
    target.mkdir(parents=True, exist_ok=True)
    # flutter create leaves a PNG with the same Android resource name;
    # remove it so the approved JPG is the sole ic_launcher resource.
    generated_png = target / "ic_launcher.png"
    if generated_png.exists():
        generated_png.unlink()
    shutil.copyfile(SOURCE, target / "ic_launcher.jpg")

foreground = RES / "drawable-nodpi"
foreground.mkdir(parents=True, exist_ok=True)
shutil.copyfile(SOURCE, foreground / "sadi_launcher_foreground.jpg")

adaptive = RES / "mipmap-anydpi-v26"
adaptive.mkdir(parents=True, exist_ok=True)
adaptive.joinpath("ic_launcher.xml").write_text(r'''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/sadi_icon_background"/>
    <foreground android:drawable="@drawable/sadi_launcher_foreground"/>
</adaptive-icon>
''', encoding="utf-8")

values = RES / "values"
values.mkdir(parents=True, exist_ok=True)
values.joinpath("sadi_launcher_colors.xml").write_text(r'''<?xml version="1.0" encoding="utf-8"?>
<resources><color name="sadi_icon_background">#000000</color></resources>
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
print("Exact approved Sadi Finance launcher image configured.")
