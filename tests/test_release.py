"""Check the distribution allowlist and deterministic archive on an isolated tree."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import release


class Release(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.repo = Path(temp.name)
        self.home = self.repo / "home"
        self.icons = self.home / ".local/share/icons/WhiteSur/apps"
        self.icons.mkdir(parents=True)
        for name in release.REQUIRED:
            (self.repo / name).write_text("safe fixture")
        self.gallery = self.repo / "docs/screenshots"
        self.gallery.mkdir(parents=True)
        for name in release.GALLERY:
            (self.gallery / (name + ".png")).write_bytes(b"reviewed fixture")
        for name in ("extras", "packages", "tests"):
            (self.repo / name).mkdir()
            (self.repo / name / "private").write_text("keep private")
        (self.repo / "tests/test_fixture.js").write_text("test")
        self.icon = self.icons / "example.svg"
        self.icon.write_text("<svg/>")
        self.link = self.icons / "another.svg"
        self.link.symlink_to("example.svg")
        stub = patch.object(release, "check_portable")
        stub.start()
        self.addCleanup(stub.stop)

    def test_deterministic_and_scoped(self):
        entries = release.inventory(self.repo)
        self.assertFalse(any(name.startswith(("extras/", "packages/")) for name in entries))
        self.assertIn("tests/test_fixture.js", entries)
        self.assertNotIn("tests/private", entries)
        archive = release.build(self.repo, entries)
        first = archive.read_bytes()
        self.icon.touch()
        self.assertEqual(first, release.build(self.repo, entries).read_bytes())
        self.icon.write_text("<svg>modified</svg>")
        with self.assertRaises(ValueError):
            release.verify(archive, release.inventory(self.repo))

    def test_overview_requires_only_reviewed_test_helpers(self):
        tests = self.repo / "tests"
        (tests / "test_overview.py").write_text("# test")
        fixture = tests / "overview"
        fixture.mkdir()
        with self.assertRaises(ValueError):
            release.inventory(self.repo)
        for name in ("MockHyprland.qml", "shell.qml", "pointer.py", "private.png"):
            (fixture / name).write_text("fixture")
        entries = release.inventory(self.repo)
        self.assertIn("tests/overview/MockHyprland.qml", entries)
        self.assertIn("tests/overview/shell.qml", entries)
        self.assertIn("tests/overview/pointer.py", entries)
        self.assertNotIn("tests/overview/private.png", entries)
        (fixture / "shell.qml").unlink()
        (fixture / "shell.qml").symlink_to("MockHyprland.qml")
        with self.assertRaises(ValueError):
            release.inventory(self.repo)

    def test_gallery_is_limited_to_reviewed_regular_files(self):
        (self.gallery / "private.png").write_bytes(b"personal capture")
        entries = release.inventory(self.repo)
        self.assertIn("docs/screenshots/finder.png", entries)
        self.assertNotIn("docs/screenshots/private.png", entries)
        image = self.gallery / "finder.png"
        image.unlink()
        with self.assertRaises(ValueError):
            release.inventory(self.repo)
        image.symlink_to("private.png")
        with self.assertRaises(ValueError):
            release.inventory(self.repo)

    def test_linked_screenshot_directory_rejected(self):
        self.gallery.rename(self.repo / "other")
        self.gallery.symlink_to("../other")
        with self.assertRaises(ValueError):
            release.inventory(self.repo)

    def test_unsafe_link_rejected(self):
        self.link.unlink()
        self.link.symlink_to(self.repo / "extras/private")
        with self.assertRaises(ValueError):
            release.inventory(self.repo)

    def test_private_files_rejected(self):
        path = self.home / ".config/tahoe/core/notes.json"
        path.parent.mkdir(parents=True)
        path.write_text("{}")
        with self.assertRaises(ValueError):
            release.inventory(self.repo)
        path.unlink()
        (self.repo / "tests/test_fixture.js").write_text("const api_" + "key = 'notarealsecret'")
        with self.assertRaises(ValueError):
            release.inventory(self.repo)


if __name__ == "__main__":
    unittest.main()
