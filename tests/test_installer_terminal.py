"""Exercise the shipped installer and wizard with a recording backend."""
import fcntl
import json
import os
from pathlib import Path
import select
import signal
import shutil
import subprocess
import tempfile
import termios
import time
import unittest


class InstallerTerminal(unittest.TestCase):
    def setUp(self):
        tmp = self.enterContext(tempfile.TemporaryDirectory(prefix="installer test "))
        self.root = Path(tmp)
        self.env = dict(HOME=tmp, PATH="/usr/bin:/bin", TERM="xterm-256color", LC_ALL="C.UTF-8")
        for name in ("install.sh", "tui.py"):
            shutil.copy2(Path(__file__).resolve().parents[1] / name, self.root)
        (self.root / "snapshot.py").write_text("""import json, sys
from pathlib import Path
with (Path.home() / "calls").open("a") as log:
    print(json.dumps(sys.argv[1:]), file=log)
print(json.dumps({"ready": True, "session": True}))
""")

    def calls(self):
        return [json.loads(line) for line in (self.root / "calls").read_text().splitlines()]

    def test_piped_input(self):
        def pipe(*args):
            return subprocess.run(["./install.sh", *args], cwd=self.root, env=self.env,
                                  input=b"1\nyes\n", capture_output=True, timeout=5)

        self.assertEqual(pipe().returncode, 2)
        self.assertFalse((self.root / "calls").exists())
        check = pipe("--check")
        self.assertEqual(check.returncode, 0, check.stderr)
        self.assertTrue(json.loads(check.stdout)["ready"])
        self.assertEqual(self.calls(), [["install", "--check"]])

    def cancel(self, *args, plain=False, interrupt=False):
        master, slave = os.openpty()
        self.addCleanup(os.close, master)
        self.addCleanup(os.close, slave)
        termios.tcsetwinsize(slave, (32, 100))
        before = termios.tcgetattr(slave)
        # Give the child a controlling terminal so the driver delivers Ctrl+C.
        def configure_child():
            fcntl.ioctl(0, termios.TIOCSCTTY, 0)
            if interrupt:
                signal.signal(signal.SIGINT, signal.SIG_IGN)

        proc = subprocess.Popen(["./install.sh", *args], cwd=self.root, env=self.env,
                                stdin=slave, stdout=slave, stderr=slave, start_new_session=True,
                                preexec_fn=configure_child)
        self.addCleanup(proc.wait, timeout=5)
        self.addCleanup(proc.kill)

        def until(marker):
            data = b""
            deadline = time.monotonic() + 5
            while marker not in data:
                remaining = deadline - time.monotonic()
                if remaining <= 0 or not select.select([master], [], [], remaining)[0]:
                    self.fail(f"Expected {marker!r}, got {data!r}")
                data += os.read(master, 8192)
            return data

        if plain:
            menu = until(b"q quit:")
            self.assertIn(b"1) Set up Tahoe", menu)
            self.assertNotIn(b"\x1b[", menu)
        else:
            menu = until(b"q quit")
            self.assertIn(b"\x1b[?1049h", menu)
            self.assertIn(b"Set up Tahoe", menu)
            self.assertFalse(termios.tcgetattr(slave)[3] & (termios.ICANON | termios.ECHO))
            if interrupt:
                for key, selected in [(b"\x1b[B", "Restore from a backup"), (b"\x1b[A", "Set up Tahoe")]:
                    os.write(master, key)
                    self.assertIn(("› " + selected).encode(), until(b"q quit"))
        os.write(master, b"\x03" if interrupt else b"q\n")
        final = until(b"Nothing was changed.")
        self.assertEqual(proc.wait(timeout=5), 130)
        self.assertEqual(termios.tcgetattr(slave), before)
        if not plain:
            self.assertIn(b"\x1b[?25h", final)
            self.assertIn(b"\x1b[?1049l", final)
        self.assertEqual(self.calls(), [["install", "--check", "--json"]])

    def test_bare_quit(self):
        self.cancel()

    def test_arrows_then_ctrl_c(self):
        self.cancel(interrupt=True)

    def test_plain(self):
        self.cancel("--plain", plain=True)

    def test_dumb_terminal_fallback(self):
        self.env["TERM"] = "dumb"
        self.cancel(plain=True, interrupt=True)


if __name__ == "__main__":
    unittest.main()
