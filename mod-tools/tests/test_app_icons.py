"""Verify that the IPA branding step leaves icon packaging to Bazel."""
import importlib.util
from pathlib import Path
import plistlib
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("brand_ipa", ROOT / "brand-ipa.py")
branding = importlib.util.module_from_spec(spec)
spec.loader.exec_module(branding)


class AlternateIconPackagingTests(unittest.TestCase):
    def test_branding_preserves_bazel_icons(self):
        primary = {"CFBundleIconName": "Swiftgram", "CFBundleIconFiles": ["PrimaryIcon"]}
        existing = {
            "ConceptDefault": {"CFBundleIconFiles": ["ConceptDefault"]},
            "ConceptWhite": {"CFBundleIconFiles": ["ConceptWhite"]},
            "ConceptPurple": {"CFBundleIconFiles": ["ConceptPurple"]},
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


if __name__ == "__main__":
    unittest.main()
