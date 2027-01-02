"""Check NAV-2E on loopback or receive a selected route from an iPhone."""
import json
import sys
import subprocess

import verify_nav0 as receiver


def main():
    # Use the NAV-2 checkout's default SwiftPM products, separate from NAV-0.
    directory = receiver.ROOT / ".build/debug"
    demo = sys.argv[1:] == ["--demo"]
    if len(sys.argv) > 1 and not demo:
        return receiver.main(directory, __doc__, require_lan=True)
    try:
        for mode in ("live", "disconnect"):
            result = receiver.mac_case(mode, directory / "VideoInspector", directory / "Nav2Probe",
                                       preview=demo and mode == "live")
            print(json.dumps(result), flush=True)
        print("PASS: NAV-2E loopback")
        return 0
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"NAV-2E failed ({type(error).__name__})", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
