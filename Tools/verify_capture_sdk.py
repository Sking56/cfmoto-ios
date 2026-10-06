"""Compile iOS capture declarations and require macOS-only member rejection."""
import json
from pathlib import Path
import platform
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FORBIDDEN = {
    "allowedPickerModes": "var value = SCContentSharingPickerConfiguration(); _ = value.allowedPickerModes",
    "singleDisplay": "_ = SCContentSharingPickerMode.singleDisplay",
    "queueDepth": "_ = SCStreamConfiguration().queueDepth",
    "pixelFormat": "_ = SCStreamConfiguration().pixelFormat",
    "minimumFrameInterval": "_ = SCStreamConfiguration().minimumFrameInterval",
    "updateContentFilter": "stream.updateContentFilter(filter) { _ in }",
    "updateConfiguration": "stream.updateConfiguration(SCStreamConfiguration()) { _ in }",
}


def main():
    if platform.system() != "Darwin":
        print("UNVERIFIED: installed iOS SDK audit requires Xcode on macOS.")
        return 2
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
    build = ROOT / "build/CaptureSDK"
    build.mkdir(parents=True, exist_ok=True)
    command = ["xcrun", "--sdk", "iphoneos", "swiftc", "-typecheck", "-target", "arm64-apple-ios27.0",
               "-swift-version", "6", "-sdk", sdk, "-module-cache-path", str(build / "ModuleCache")]
    sources = [ROOT / "Tools/CaptureSDK/Available.swift"] + sorted(path for folder in ["Capture", "Video", "Network", "EasyConnect", "Identity", "Pairing"]
        for path in (ROOT / f"OpenCFMoto/{folder}").glob("*.swift"))
    positive = subprocess.run(command + [str(source) for source in sources], capture_output=True, text=True, timeout=120)
    (build / "available.log").write_text(positive.stdout + positive.stderr, encoding="utf-8")
    if positive.returncode != 0:
        raise RuntimeError("iOS capture declarations failed; see build/CaptureSDK/available.log")
    with tempfile.TemporaryDirectory(dir=build) as temporary:
        for member, body in FORBIDDEN.items():
            source = Path(temporary) / f"{member}.swift"
            source.write_text("import ScreenCaptureKit\nfunc probe(stream: SCStream, filter: SCContentFilter) {\n" + body + "\n}\n", encoding="utf-8")
            result = subprocess.run(command + [str(source)], capture_output=True, text=True, timeout=60)
            (build / f"{member}.log").write_text(result.stdout + result.stderr, encoding="utf-8")
            if result.returncode == 0 or member not in result.stderr or "unavailable in iOS" not in result.stderr:
                raise RuntimeError(f"Expected explicit iOS unavailability for {member}; inspect audit log")
    print(json.dumps({"result": "PASS", "target": "arm64-apple-ios27.0", "available_probe": True,
                      "unavailable_members": list(FORBIDDEN), "runtime_capture": "NOT RUN"}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
