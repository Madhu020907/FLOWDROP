"""Prepare native runners using the CI-provided Flutter SDK."""
import pathlib
import shutil
import subprocess
import sys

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
if platform == "android":
    manifest = app / "android/app/src/main/AndroidManifest.xml"
    content = manifest.read_text(encoding="utf-8")
    content = content.replace("<application", '<uses-permission android:name="android.permission.INTERNET" />\n    <application android:usesCleartextTraffic="true"', 1)
    content = content.replace('android:label="flowdrop"', 'android:label="FlowDrop"')
    manifest.write_text(content, encoding="utf-8")
