"""Run the plain wizard and real capture/install/restore backend entirely offline."""
import errno
import json
import os
from pathlib import Path
import select
import shutil
import subprocess
import sys
import termios
import time
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_snapshot as fixtures


class InstallerFlow(unittest.TestCase):
    def setUp(self):
        # Reuse the synthetic capture tree, never the logged-in user's desktop.
        f = self.fixture = fixtures.Snapshot()
        self.addCleanup(f.doCleanups)
        f.setUp()
        for script in ("tui.py", "install.sh"):
            shutil.copy2(fixtures.s.REPO / script, f.repo)
        for tool in ("bash", "readlink", "dirname", "rsync"):
            (f.bin / tool).symlink_to("/usr/bin/" + tool)
        f.extra_env["PATH"] = str(f.bin)
        f.invoke("capture")
        (f.bin / "omarchy").unlink()
        self.env = dict(PATH=str(f.bin), HOME=str(f.target), USER="fixture", LC_ALL="C.UTF-8",
                        TERM="dumb", OMARCHY_PATH=str(f.repo / "missing omarchy"),
                        XDG_DATA_DIRS=str(f.repo / "share"), TMPDIR=str(f.repo))
        self.original = f.target / ".config/hypr/tahoe.lua"
        self.backups = f.target / ".macos-backup"
        fixtures.put(self.original, "-- previous user rules")
        for name in fixtures.s.HARDWARE:
            fixtures.put(f.target / name, "-- user hardware")
        self.before = fixtures.s.inventory(f.target)

    def wizard(self, answers, expected=0):
        master, slave = os.openpty()
        self.addCleanup(os.close, master)
        termios.tcsetwinsize(slave, (40, 120))
        try:
            process = subprocess.Popen(["./install.sh", "--plain"], cwd=self.fixture.repo,
                                       env=self.env, stdin=slave, stdout=slave, stderr=slave)
        finally:
            os.close(slave)
        self.addCleanup(process.wait, timeout=5)
        self.addCleanup(process.kill)
        # Leave an extra quit queued in case a changed menu asks one more question.
        os.write(master, ("\n".join(answers) + "\nq\n").encode())
        output = bytearray()
        deadline = time.monotonic() + 15
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([master], [], [], remaining)[0]:
                self.fail(output.decode(errors="replace"))
            try:
                block = os.read(master, 65536)
            except OSError as exc:
                if exc.errno == errno.EIO:  # Linux signals a closed PTY this way
                    break
                raise
            if not block:
                break
            output.extend(block)
        text = output.decode(errors="replace").replace("\r", "")
        self.assertEqual(process.wait(timeout=5), expected, text)
        return text

    def test_offline_preview_install_restore(self):
        # Set up Tahoe, Files only, Dark, Apply now.
        text = self.wizard("1212")
        self.assertIn("Ready to apply", text)
        self.assertIn("--files-only", text)
        self.assertEqual(self.original.read_bytes(),
                         (self.fixture.source / ".config/hypr/tahoe.lua").read_bytes())
        for name in fixtures.s.HARDWARE:
            self.assertEqual((self.fixture.target / name).read_text(), "-- user hardware")
        backup, = self.backups.iterdir()
        metadata = json.loads((backup / "manifest.json").read_text())
        self.assertIsNone(metadata["session"])
        count = len((backup / "changes.txt").read_text().splitlines())
        self.assertIn(f"{count} file and directory changes: {len(metadata['added'])} new, 1 existing replaced", text)
        self.assertEqual((backup / "files/.config/hypr/tahoe.lua").read_text(), "-- previous user rules")

        # Restore, sole valid backup, Apply now. A manual backup must be ignored.
        fixtures.put(self.backups / "zzz-manual/manifest.json", "{}")
        text = self.wizard("212")
        self.assertIn("Ready to apply", text)
        self.assertIn("--restore", text)
        self.assertNotIn("--restore-session", text)
        self.assertEqual(self.original.read_text(), "-- previous user rules")
        self.assertEqual(len(list(self.backups.glob("*/files"))), 2)

    def test_cancel_preview(self):
        text = self.wizard("121q", expected=130)
        self.assertIn("Ready to apply", text)
        self.assertEqual(fixtures.s.inventory(self.fixture.target), self.before)

    def test_blocked_session(self):
        # Session, Keep theme. The missing desktop must prevent confirmation.
        text = self.wizard("113q", expected=130)
        self.assertIn("No Hyprland session", text)
        self.assertNotIn("Ready to apply", text)
        self.assertEqual(fixtures.s.inventory(self.fixture.target), self.before)


if __name__ == "__main__":
    unittest.main()
