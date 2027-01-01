"""Integrated host checks, unsigned native builds, simulator UI and permission validation."""
import plistlib
from pathlib import Path
import subprocess
import sys

from verify_repository import app_permission_errors

ROOT = Path(__file__).resolve().parents[1]


def verify_info(path):
    with path.open("rb") as file:
        info = plistlib.load(file)
    errors = app_permission_errors(info)
    if errors:
        raise RuntimeError(f"Invalid built app permissions in {path}: {', '.join(errors)}")


def main():
    for command in [[sys.executable, "Tools/verify_repository.py"],
                    [sys.executable, "-m", "unittest", "discover", "-s", "Tests", "-p", "test_*.py", "-v"],
                    [sys.executable, "Tools/verify_capture_sdk.py"],
                    [sys.executable, "Tools/verify_gate2.py"],
                    [sys.executable, "Tools/verify_capture_receiver.py"],
                    [sys.executable, "Tools/verify_easyconnect.py"],
                    [sys.executable, "Tools/verify_recovery.py"],
                    [sys.executable, "Tools/verify_xcode.py"]]:
        subprocess.run(command, cwd=ROOT, check=True)
    subprocess.run(["xcodebuild", "-project", "OpenCFMoto.xcodeproj", "-scheme", "OpenCFMoto",
                    "-derivedDataPath", "build/DeviceDerivedData", "CODE_SIGNING_ALLOWED=NO",
                    "-destination", "generic/platform=iOS", "build", "analyze"], cwd=ROOT, check=True)
    for folder, platform in [("DerivedData", "iphonesimulator"), ("DeviceDerivedData", "iphoneos")]:
        verify_info(ROOT / f"build/{folder}/Build/Products/Debug-{platform}/OpenCFMoto.app/Info.plist")
    print("PASS: host protocols, loopback video, capture SDK, built app permissions, unsigned builds and simulator UI.")
    print("Hardware, endurance, signed installation and independent acceptance require separate evidence.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
