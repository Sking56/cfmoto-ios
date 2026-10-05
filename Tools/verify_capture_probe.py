"""Consent/metadata probe compilation and regression checks, never physical capture proof."""
import plistlib
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def verify_info(path):
    with path.open("rb") as file:
        info = plistlib.load(file)
    if info.get("UIBackgroundModes") != ["screen-capture"] or not info.get("NSScreenCaptureUsageDescription"):
        raise RuntimeError("Built capture background mode/usage explanation missing")
    if any(key in info for key in ["NSMicrophoneUsageDescription", "NSCameraUsageDescription"]):
        raise RuntimeError("Built probe unexpectedly requests microphone/camera")
    if not info.get("NSLocalNetworkUsageDescription") or "NSBonjourServices" in info:
        raise RuntimeError("Built explicit LAN receiver usage explanation missing or discovery enabled")


def main():
    for command in [[sys.executable, "Tools/verify_repository.py"],
                    [sys.executable, "-m", "unittest", "discover", "-s", "Tests", "-p", "test_*.py", "-v"],
                    [sys.executable, "Tools/verify_capture_sdk.py"],
                    [sys.executable, "Tools/verify_gate2.py"],
                    [sys.executable, "Tools/verify_capture_receiver.py"],
                    [sys.executable, "Tools/verify_xcode.py"]]:
        subprocess.run(command, cwd=ROOT, check=True)
    subprocess.run(["xcodebuild", "-project", "OpenCFMoto.xcodeproj", "-scheme", "OpenCFMoto",
                    "-derivedDataPath", "build/DeviceDerivedData", "CODE_SIGNING_ALLOWED=NO",
                    "-destination", "generic/platform=iOS", "build", "analyze"], cwd=ROOT, check=True)
    for folder, platform in [("DerivedData", "iphonesimulator"), ("DeviceDerivedData", "iphoneos")]:
        verify_info(ROOT / f"build/{folder}/Build/Products/Debug-{platform}/OpenCFMoto.app/Info.plist")
    print("PASS: capture SDK/device-target compilation, built plist, host TLS/NV12 fixtures, lifecycle/metadata and unavailable-only simulator UI.")
    print("NOT RUN: this revision's signed physical install, consent, actual phone-to-receiver decode/content or background navigation; Gate 3 remains open.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
