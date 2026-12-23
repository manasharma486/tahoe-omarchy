"""Test the packaged GTK hook with fake settings and a throwaway home."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import tomllib
import unittest

HOME = Path(__file__).resolve().parent.parent / "home"


class Appearance(unittest.TestCase):
    def test_palette(self):
        palettes = HOME / ".config/omarchy/themes"
        dark = tomllib.loads((palettes / "tahoe/colors.toml").read_text())
        light = tomllib.loads((palettes / "tahoe-light/colors.toml").read_text())
        self.assertEqual(light["mode"], "light")
        self.assertTrue(set(dark).issubset(light))
        self.assertTrue((palettes / "tahoe-light/backgrounds/1-tahoe-beach-dusk.jpg").is_file())

        def luminance(name):
            values = [channel / 255 for channel in bytes.fromhex(light[name][1:])]
            linear = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in values]
            return sum(v * w for v, w in zip(linear, (0.2126, 0.7152, 0.0722)))

        for name in light:
            if name in ("mode", "selection") or "background" in name:
                continue
            ratio = (luminance("background") + 0.05) / (luminance(name) + 0.05)
            self.assertGreaterEqual(ratio, 7 if name == "foreground" else 4.5, name)

    def test_variant_hook(self):
        with tempfile.TemporaryDirectory() as temp:
            home = Path(temp)
            hook = HOME / ".config/omarchy/hooks/theme-set.d/tahoe-gtk"
            apply = home / ".local/share/tahoe/gtk-apply"
            apply.parent.mkdir(parents=True)
            shutil.copy2(HOME / apply.relative_to(home), apply)
            fake = home / "gsettings"
            fake.write_text('#!/bin/bash\necho "$*" >> "$HOME/calls"\n')
            fake.chmod(0o755)
            calls = home / "calls"
            state = home / ".local/state/omarchy/current/theme.name"
            state.parent.mkdir(parents=True)

            def switch(theme, slug=None):
                state.write_text(theme + "\n")
                calls.write_text("")
                subprocess.run(["bash", hook, slug or theme], check=True,
                               env={"HOME": str(home), "PATH": temp + ":/usr/bin"})
                return calls.read_text()

            link = home / ".config/gtk-4.0/gtk.css"
            link.parent.mkdir(parents=True)
            dark = home / ".themes/WhiteSur-Dark/libadwaita/gtk.css"
            dark.parent.mkdir(parents=True)
            dark.touch()
            link.symlink_to(dark)
            override = link.with_name("assets")
            override.symlink_to("custom-assets")
            self.assertEqual(switch("catppuccin"), "")
            self.assertEqual(switch("tahoe", "tahoe-light"), "")
            self.assertTrue(link.is_symlink())
            log = switch("tahoe-light")
            self.assertIn("color-scheme prefer-light", log)
            if not Path("/usr/share/themes/WhiteSur-Light/gtk-3.0/gtk.css").exists():
                self.assertIn("gtk-theme Adwaita", log)
            self.assertFalse(link.is_symlink())
            white = home / ".themes/WhiteSur-Light/gtk-3.0/gtk.css"
            white.parent.mkdir(parents=True)
            white.touch()
            self.assertIn("gtk-theme WhiteSur-Light", switch("tahoe-light"))
            self.assertIn("gtk-theme WhiteSur-Dark", switch("tahoe"))
            self.assertEqual(link.readlink(), dark)
            self.assertEqual(override.readlink(), Path("custom-assets"))
            switch("tahoe-light")
            link.write_text("local override")
            switch("tahoe")
            self.assertEqual(link.read_text(), "local override")


if __name__ == "__main__":
    unittest.main()
