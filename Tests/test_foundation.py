"""Exercise portable verification failure paths and simulator selection."""
from pathlib import Path
import contextlib
import io
import shutil
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "Tools"))
from verify_repository import validate
from verify_capture_probe import verify_info
from verify_xcode import choose_destination
import verify_easyconnect


class EnduranceCommandTests(unittest.TestCase):
    def test_invalid_duration_never_falls_back_to_short_suite(self):
        with patch.object(verify_easyconnect, "exchange") as exchange, contextlib.redirect_stderr(io.StringIO()):
            for args in [["--minutes", "0"], ["--minutes", "5"], ["--minutes"], ["--min", "30"],
                         ["--minutes", "30", "unexpected"]]:
                with self.subTest(args=args), self.assertRaises(SystemExit) as exit_code:
                    verify_easyconnect.main(args)
                self.assertEqual(exit_code.exception.code, 2)
            exchange.assert_not_called()

    def test_duration_selects_only_split_channel_exchange(self):
        for minutes in (1, 30):
            with patch.object(verify_easyconnect, "exchange") as exchange:
                verify_easyconnect.main(["--minutes", str(minutes)])
                exchange.assert_called_once_with(bike=True, chunk_size=65536, nk_route="split", minutes=minutes)


class TesterGuideTests(unittest.TestCase):
    def test_mirroring_defaults_to_manual_duration(self):
        session = (ROOT / "OpenCFMoto/Network/EasyConnectSession.swift").read_text(encoding="utf-8")
        model = (ROOT / "OpenCFMoto/Network/WiFiConnectionModel.swift").read_text(encoding="utf-8")
        self.assertRegex(session, r"case\s+manual\s*=\s*0\b")
        self.assertRegex(model, r"mirrorDuration\s*:\s*MirrorDuration\s*=\s*\.manual\b")

    def test_pairing_scanner_respects_view_visibility(self):
        source = (ROOT / "OpenCFMoto/App/PairingView.swift").read_text(encoding="utf-8")
        controller = source.split("private final class PairingScanController", 1)[1].split("\nprivate struct ", 1)[0]
        self.assertRegex(controller, r"func appear\(active: Bool\)\s*\{\s*visible\s*=\s*true")
        self.assertRegex(controller, r"func disappear\(\)\s*\{\s*visible\s*=\s*false\s*cancel\(\)")
        self.assertRegex(controller, r"guard generation == request, visible else")
        self.assertRegex(controller, r"guard visible, active, pendingPresentation else")
        self.assertRegex(source, r"\.onAppear\s*\{\s*scanner\.appear\(")
        self.assertRegex(source, r"\.onDisappear\s*\{\s*scanner\.disappear\(\)")

    def test_documented_controls_match_app_labels(self):
        for guide, screen, controls in [
            ("SETUP_GUIDE", "PairingView", ["Advanced Pairing", "Scan QR", "Import", "Join Wi-Fi", "Verify Current Wi-Fi",
                                           "Find Dashboard"]),
            ("SETUP_GUIDE", "OpenCFMotoApp", ["Start HELLO 450NK"]),
            ("USER_GUIDE", "PairingView", ["Mirror Display to Bike", "Continue to Screen Sharing",
                                          "Retry once if disconnected", "Stop", "Export Diagnostics",
                                          "Forget App Configuration"]),
        ]:
            instructions = (ROOT / f"docs/product/{guide}.md").read_text(encoding="utf-8")
            source = (ROOT / f"OpenCFMoto/App/{screen}.swift").read_text(encoding="utf-8")
            for label in controls:
                with self.subTest(label=label):
                    self.assertIn(f"**{label}**", instructions)
                    self.assertIn(f'"{label}"', source)

class RepositoryValidationTests(unittest.TestCase):
    def test_binary_app_permissions_match_source_contract(self):
        path = self.root / "BuiltInfo.plist"
        valid = plistlib.loads((self.root / "OpenCFMoto/App/Info.plist").read_bytes())
        path.write_bytes(plistlib.dumps(valid, fmt=plistlib.FMT_BINARY))
        verify_info(path)
        for key, value in [
            ("UIBackgroundModes", ["screen-capture", "audio"]),
            ("NSMicrophoneUsageDescription", "Unexpected"),
            ("NSBonjourServices", ["_EasyConn._tcp", "_other._tcp"]),
            ("NSCameraUsageDescription", "   "),
            ("NSLocalNetworkUsageDescription", True),
            ("NSScreenCaptureUsageDescription", ""),
        ]:
            with self.subTest(key=key):
                path.write_bytes(plistlib.dumps({**valid, key: value}, fmt=plistlib.FMT_BINARY))
                with self.assertRaises(RuntimeError):
                    verify_info(path)

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        # Research documents link to their portable generators/tests as well as fixtures.
        for name in ["docs", "NavigationExperiment", "OpenCFMoto", "OpenCFMotoUITests", "OpenCFMoto.xcodeproj", "Tests", "Tools", ".github"]:
            shutil.copytree(ROOT / name, self.root / name, ignore=shutil.ignore_patterns("__pycache__"))
        for name in ["CFMoto_IOS_MVP_V1.md", "Post_MVP_Extension.md", "README.md", "CONTRIBUTING.md",
                     "LICENSE", ".gitignore", "CHANGELOG.md"]:
            shutil.copy2(ROOT / name, self.root / name)

    def test_current_foundation_is_valid(self):
        self.assertEqual(validate(self.root), [])

    def test_missing_required_document_is_rejected(self):
        (self.root / "docs/engineering/STATUS.md").unlink()
        self.assertTrue(any("STATUS.md" in error for error in validate(self.root)))

    def test_broken_local_document_link_is_rejected(self):
        with (self.root / "README.md").open("a", encoding="utf-8") as file:
            file.write("\n[bad](docs/absent.md)\n")
        self.assertTrue(any("Broken local link" in error for error in validate(self.root)))

    def test_unresolved_xcode_reference_is_rejected(self):
        path = self.root / "OpenCFMoto.xcodeproj/project.pbxproj"
        path.write_text(path.read_text(encoding="utf-8").replace("rootObject = A00000000000000000000050", "rootObject = F00000000000000000000050"), encoding="utf-8")
        self.assertTrue(any("Unresolved Xcode object" in error for error in validate(self.root)))

    def test_invalid_scheme_is_rejected(self):
        (self.root / "OpenCFMoto.xcodeproj/xcshareddata/xcschemes/OpenCFMoto.xcscheme").write_text("<Scheme>", encoding="utf-8")
        self.assertTrue(any("Invalid shared scheme" in error for error in validate(self.root)))

    def test_xcode_comments_and_nested_target_attributes_are_not_objects(self):
        path = self.root / "OpenCFMoto.xcodeproj/project.pbxproj"
        text = path.read_text(encoding="utf-8").replace("A00000000000000000000050 =", "A00000000000000000000050 /* Project object */ =")
        text = text.replace("attributes = {", "attributes = { TargetAttributes = {\n A00000000000000000000040 = { ProvisioningStyle = Automatic; };\n }; ")
        path.write_text(text, encoding="utf-8")
        self.assertEqual(validate(self.root), [])

    def test_lan_permission_is_required_and_only_easyconnect_discovery_allowed(self):
        path = self.root / "OpenCFMoto/App/Info.plist"
        text = path.read_text(encoding="utf-8")
        path.write_text(text.replace("NSLocalNetworkUsageDescription", "MissingPurpose"), encoding="utf-8")
        self.assertTrue(any("LAN receiver" in error for error in validate(self.root)))
        for services in [[], ["_other._tcp"], ["_EasyConn._tcp", "_other._tcp"]]:
            info = plistlib.loads(text.encode())
            info["NSBonjourServices"] = services
            path.write_bytes(plistlib.dumps(info))
            self.assertTrue(any("Bonjour" in error for error in validate(self.root)))

    def test_core_source_missing_from_xcode_is_rejected(self):
        path = self.root / "OpenCFMoto.xcodeproj/project.pbxproj"
        path.write_text(path.read_text(encoding="utf-8").replace(
            "path = OpenCFMoto/EasyConnect/WireCodec.swift;", "path = omitted.swift;"), encoding="utf-8")
        self.assertTrue(any("Core Swift source missing from Xcode" in error for error in validate(self.root)))

    def test_video_source_missing_from_xcode_is_rejected(self):
        path = self.root / "OpenCFMoto.xcodeproj/project.pbxproj"
        path.write_text(path.read_text(encoding="utf-8").replace(
            "path = OpenCFMoto/Video/H264Encoder.swift;", "path = omitted-video.swift;"), encoding="utf-8")
        self.assertTrue(any("Core Swift source missing from Xcode" in error for error in validate(self.root)))

    def test_capture_source_missing_from_xcode_is_rejected(self):
        path = self.root / "OpenCFMoto.xcodeproj/project.pbxproj"
        path.write_text(path.read_text(encoding="utf-8").replace(
            "path = OpenCFMoto/Capture/ScreenCaptureProbe.swift;", "path = omitted-capture.swift;"), encoding="utf-8")
        self.assertTrue(any("Core Swift source missing from Xcode" in error for error in validate(self.root)))

    def test_audio_background_mode_is_rejected(self):
        path = self.root / "OpenCFMoto/App/Info.plist"
        path.write_text(path.read_text(encoding="utf-8").replace("<string>screen-capture</string>", "<string>audio</string>"), encoding="utf-8")
        self.assertTrue(any("Capture-only background" in error for error in validate(self.root)))

    def test_qr_camera_usage_is_required_but_microphone_is_forbidden(self):
        path = self.root / "OpenCFMoto/App/Info.plist"
        path.write_text(path.read_text(encoding="utf-8").replace("NSCameraUsageDescription", "NSMicrophoneUsageDescription"), encoding="utf-8")
        errors = validate(self.root)
        self.assertTrue(any("QR camera" in error for error in errors))
        self.assertTrue(any("microphone" in error for error in errors))

    def test_hotspot_entitlement_casing_and_unrelated_capabilities_are_rejected(self):
        path = self.root / "OpenCFMoto/App/OpenCFMoto.entitlements"
        original = plistlib.loads(path.read_bytes())
        hotspot = "com.apple.developer.networking.HotspotConfiguration"
        malformed = {**original, "com.apple.developer.networking.hotspotconfiguration": original[hotspot]}
        del malformed[hotspot]
        for altered in [malformed, {**original, "com.apple.developer.networking.multicast": True},
                        {**original, hotspot: 1}, {**original, hotspot: False}]:
            path.write_bytes(plistlib.dumps(altered))
            self.assertTrue(any("Exact hotspot" in error for error in validate(self.root)))

    def test_app_entitlement_build_reference_is_required(self):
        path = self.root / "OpenCFMoto.xcodeproj/project.pbxproj"
        text = path.read_text(encoding="utf-8")
        path.write_text(text.replace("CODE_SIGN_ENTITLEMENTS = OpenCFMoto/App/OpenCFMoto.entitlements;", "", 1), encoding="utf-8")
        self.assertTrue(any("entitlement references" in error for error in validate(self.root)))

class SimulatorSelectionTests(unittest.TestCase):
    def test_requires_available_iphone_and_supported_runtime(self):
        data = {"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-26-0": [{"name": "iPhone Old", "isAvailable": True, "udid": "old"}],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [
                {"name": "iPhone Missing", "isAvailable": False, "udid": "missing"},
                {"name": "iPad", "isAvailable": True, "udid": "tablet"},
                {"name": "iPhone Test", "isAvailable": True, "udid": "valid"}],
            "com.apple.CoreSimulator.SimRuntime.tvOS-27-0": [{"name": "iPhone Fake", "isAvailable": True, "udid": "tv"}]}}
        self.assertEqual(choose_destination(data), "platform=iOS Simulator,id=valid")

    def test_missing_supported_runtime_fails(self):
        with self.assertRaises(ValueError):
            choose_destination({"devices": {}})

    def test_prefers_latest_supported_runtime(self):
        data = {"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [{"name": "iPhone", "isAvailable": True, "udid": "base"}],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-1-1": [{"name": "iPhone", "isAvailable": True, "udid": "latest"}]}}
        self.assertEqual(choose_destination(data), "platform=iOS Simulator,id=latest")

if __name__ == "__main__":
    unittest.main()
