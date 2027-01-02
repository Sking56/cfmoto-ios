"""Portable packaging checks for the standalone Alpha 2 build."""
import json
from pathlib import Path
import plistlib
import re
import unittest
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[1] / "NavigationExperiment"
PROJECT = ROOT / "Alpha2.xcodeproj"


class AlphaPackagingTests(unittest.TestCase):
    def test_install_is_separate_and_has_no_local_build_inputs(self):
        project = (PROJECT / "project.pbxproj").read_text()
        self.assertNotIn("../build/", project)
        self.assertNotIn("/Users/", project)
        self.assertEqual(project.count("PRODUCT_BUNDLE_IDENTIFIER = org.opencfmoto.alpha2;"), 2)
        self.assertEqual(project.count("INFOPLIST_FILE = Alpha2Info.plist;"), 2)
        configs = re.findall(r'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "([^"]+)"', project)
        self.assertEqual(len(configs), 2)
        for config in configs:
            self.assertTrue({"NAV13", "NAV15", "NAV16", "ALPHA2"} <= set(config.split()))
        refs = ET.parse(PROJECT / "xcshareddata/xcschemes/Alpha2.xcscheme").findall(".//BuildableReference")
        self.assertTrue(refs)
        for ref in refs:
            self.assertEqual(ref.get("BuildableName"), "Alpha2.app")
            self.assertEqual(ref.get("ReferencedContainer"), "container:Alpha2.xcodeproj")

    def test_both_modes_and_icon(self):
        info = plistlib.loads((ROOT / "Alpha2Info.plist").read_bytes())
        self.assertEqual(set(info["UIBackgroundModes"]), {"location", "screen-capture"})
        for name in ("NSCamera", "NSLocationWhenInUse", "NSLocalNetwork", "NSScreenCapture"):
            self.assertTrue(info[name + "UsageDescription"].strip())
        icons = ROOT / "AlphaAssets.xcassets/AppIcon.appiconset"
        icon = json.loads((icons / "Contents.json").read_text())["images"][0]
        png = (icons / icon["filename"]).read_bytes()
        self.assertEqual(png[1:4], b"PNG")
        self.assertEqual(int.from_bytes(png[16:20], "big"), 1024)
        self.assertEqual(int.from_bytes(png[20:24], "big"), 1024)
        self.assertEqual(png[25], 2)  # truecolor RGB without an alpha channel
