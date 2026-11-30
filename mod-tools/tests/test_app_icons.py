"""Verify that the IPA branding step leaves icon packaging to Bazel."""
import importlib.util
from pathlib import Path
import plistlib
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
REPO = ROOT.parent
spec = importlib.util.spec_from_file_location("brand_ipa", ROOT / "brand-ipa.py")
branding = importlib.util.module_from_spec(spec)
spec.loader.exec_module(branding)

CONCEPT_ICONS = ("ConceptDefault", "ConceptWhite", "ConceptPurple")
SWIFTGRAM_ICONS = (
    "SGDefault", "SGBlack", "SGLegacy", "SGInverted", "SGWhite", "SGNight", "SGSky",
    "SGTitanium", "SGNeon", "SGNeonBlue", "SGGlass", "SGSparkling", "SGBeta", "SGPro",
    "SGGold", "SGDucky", "SGDay",
)
# SGBeta is packaged but intentionally hidden from the picker, as upstream.
SWIFTGRAM_PICKER_ICONS = tuple(name for name in SWIFTGRAM_ICONS if name != "SGBeta")


class AlternateIconPackagingTests(unittest.TestCase):
    def test_branding_preserves_bazel_icons(self):
        primary = {"CFBundleIconName": "Swiftgram", "CFBundleIconFiles": ["PrimaryIcon"]}
        existing = {
            "ConceptDefault": {"CFBundleIconFiles": ["ConceptDefault"]},
            "ConceptWhite": {"CFBundleIconFiles": ["ConceptWhite"]},
            "ConceptPurple": {"CFBundleIconFiles": ["ConceptPurple"]},
            "SGDefault": {"CFBundleIconFiles": ["SGDefault"]},
            "SGBlack": {"CFBundleIconFiles": ["SGBlack"]},
        }
        plist = {
            "CFBundleIdentifier": "ph.telegra.Telegraph",
            "CFBundleIcons": {"CFBundlePrimaryIcon": primary, "CFBundleAlternateIcons": existing},
            "CFBundleIcons~ipad": {"CFBundlePrimaryIcon": primary, "CFBundleAlternateIcons": existing},
        }
        prefix = "Payload/Swiftgram.app/"
        with tempfile.TemporaryDirectory() as directory:
            source, target = [Path(directory) / name for name in ("input.ipa", "output.ipa")]
            with zipfile.ZipFile(source, "w") as archive:
                archive.writestr(prefix + "Info.plist", plistlib.dumps(plist))
                archive.writestr(prefix + "Swiftgram", b"binary unchanged")
                archive.writestr(prefix + "Assets.car", b"primary icon unchanged")
                archive.writestr(prefix + "PlugIns/Share.appex/Info.plist", plistlib.dumps({"CFBundleIdentifier": "ph.telegra.Telegraph.Share"}))
            branding.brand(source, target)
            with zipfile.ZipFile(target) as archive:
                result = plistlib.loads(archive.read(prefix + "Info.plist"))
                self.assertEqual(archive.read(prefix + "Swiftgram"), b"binary unchanged")
                self.assertEqual(archive.read(prefix + "Assets.car"), b"primary icon unchanged")
                self.assertEqual(len(archive.namelist()), len(set(archive.namelist())))
                for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
                    self.assertEqual(result[key]["CFBundlePrimaryIcon"], primary)
                    self.assertEqual(result[key]["CFBundleAlternateIcons"], existing)
                self.assertFalse(any(name.endswith(".png") for name in archive.namelist()))
                extension = plistlib.loads(archive.read(prefix + "PlugIns/Share.appex/Info.plist"))
                self.assertNotIn("CFBundleIcons", extension)
                self.assertEqual(result["CFBundleIdentifier"], branding.BUNDLE_ID)
                self.assertEqual(result["CFBundleDisplayName"], branding.APP_NAME)


class AlternateIconRegistryTests(unittest.TestCase):
    def test_build_packages_concept_and_swiftgram_icons(self):
        text = (REPO / "Telegram" / "BUILD").read_text(encoding="utf-8")
        for name in CONCEPT_ICONS + SWIFTGRAM_ICONS:
            self.assertIn(f'"{name}"', text, f"{name} is not packaged as an alternate icon")

    def test_alticon_bundles_exist(self):
        for name in CONCEPT_ICONS + SWIFTGRAM_ICONS:
            for suffix in ("2x", "3x"):
                path = REPO / "Telegram" / "Telegram-iOS" / f"{name}.alticon" / f"{name}@{suffix}.png"
                self.assertTrue(path.is_file(), f"missing {path}")

    def test_picker_offers_concept_and_swiftgram_icons(self):
        text = (REPO / "submodules" / "TelegramUI" / "Sources" / "AppDelegate.swift").read_text(encoding="utf-8")
        for name in CONCEPT_ICONS + SWIFTGRAM_PICKER_ICONS:
            self.assertIn(f'"{name}", imageName: "{name}"', text, f"{name} is not offered by the picker")


if __name__ == "__main__":
    unittest.main()
