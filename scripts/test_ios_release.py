import hashlib
import plistlib
import tempfile
import unittest
import zipfile
from pathlib import Path

from ios_release import next_build, prepare, versions


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.ipa = Path(temp.name) / "Scrobr.ipa"
        self.repo = "Aerya/Scrobr-iOS-Enhanced"
        self.previous = {
            "identifier": "net.aerya.scrobr.source",
            "apps": [{"bundleIdentifier": "net.aerya.scrobr", "versions": [{
                "version": "1.13.9", "buildVersion": "51", "downloadURL": "old", "sha256": "old",
            }]}],
        }

    def package(self, version="1.13.9", build="52", widget_build=None):
        info = {"CFBundleIdentifier": "net.aerya.scrobr", "CFBundleShortVersionString": version,
                "CFBundleVersion": build, "MinimumOSVersion": "15.0"}
        with zipfile.ZipFile(self.ipa, "w") as archive:
            archive.writestr("Payload/Runner.app/Info.plist", plistlib.dumps(info))
            info["CFBundleIdentifier"] += ".CalendarWidget"
            info["CFBundleVersion"] = widget_build or build
            archive.writestr("Payload/Runner.app/PlugIns/ScrobrWidget.appex/Info.plist", plistlib.dumps(info))
        return hashlib.sha256(self.ipa.read_bytes()).hexdigest()

    def test_build_numbers_and_history(self):
        self.assertEqual(next_build(self.previous, 2), 52)
        self.assertEqual(next_build(self.previous, 60), 60)
        digest = self.package()
        tag, feed = prepare(self.ipa, self.previous, self.repo, digest)
        self.assertEqual(tag, "ios-v1.13.9-build.52")
        self.assertEqual(versions(feed)[1:], versions(self.previous))
        self.assertEqual(versions(feed)[0]["sha256"], digest)
        self.assertIn("/ios-v1.13.9-build.52/", versions(feed)[0]["downloadURL"])
        tag, feed = prepare(self.ipa, feed, self.repo, self.package("1.13.10", "53"))
        self.assertEqual(tag, "ios-v1.13.10")
        self.assertEqual(next_build(feed, 3), 54)

    def test_reject_mismatch_or_regression(self):
        for args in [{"build": "51"}, {"version": "1.13.8"}, {"widget_build": "50"}]:
            with self.subTest(args=args), self.assertRaises(ValueError):
                prepare(self.ipa, self.previous, self.repo, self.package(**args))
        self.package()
        with self.assertRaises(ValueError):
            prepare(self.ipa, self.previous, self.repo, "bad digest")
