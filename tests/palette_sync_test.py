"""palette-sync: installing Noctalia's Claude theme over matugen's, and the template it reads. Nothing real is
touched: every path is a temp dir."""
import importlib.machinery
import importlib.util
import json
import os
import re
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "config", "hypr", "scripts", "palette-sync")
TEMPLATE = os.path.join(HERE, "..", "config", "noctalia", "templates", "claude-desktop.json")


def load():
    loader = importlib.machinery.SourceFileLoader("palette_sync", SCRIPT)
    spec = importlib.util.spec_from_loader("palette_sync", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


THEME = json.dumps({"themes": {"kitty": {"name": "Kitty", "dark": {"--bg-000": "0 0% 10%"}}}})


class InstallClaudeTheme(unittest.TestCase):
    def setUp(self):
        self.ps = load()
        self.tmp = tempfile.TemporaryDirectory()
        self.src = os.path.join(self.tmp.name, "claude-desktop-theme.json")
        self.dir = os.path.join(self.tmp.name, "themes.d")
        self.dst = os.path.join(self.dir, "kitty.json")

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, path, text):
        with open(path, "w") as f:
            f.write(text)

    def test_replaces_matugens_theme(self):
        os.mkdir(self.dir)
        self.write(self.dst, "matugen's")
        self.write(self.src, THEME)
        self.assertTrue(self.ps.install_claude_theme(self.src, self.dir))
        self.assertEqual(open(self.dst).read(), THEME)
        self.assertEqual(os.listdir(self.dir), ["kitty.json"])  # no temp file left

    def test_unchanged_theme_is_not_rewritten(self):
        os.mkdir(self.dir)
        self.write(self.dst, THEME)
        self.write(self.src, THEME)
        self.assertFalse(self.ps.install_claude_theme(self.src, self.dir))

    def test_no_claude_desktop_extra_does_nothing(self):
        self.write(self.src, THEME)
        self.assertFalse(self.ps.install_claude_theme(self.src, self.dir))
        self.assertFalse(os.path.exists(self.dir))

    def test_missing_or_half_written_palette_keeps_the_app_theme(self):
        os.mkdir(self.dir)
        self.write(self.dst, "matugen's")
        self.assertFalse(self.ps.install_claude_theme(self.src, self.dir))
        self.write(self.src, THEME[:20])
        self.assertFalse(self.ps.install_claude_theme(self.src, self.dir))
        self.write(self.src, "[]")
        self.assertFalse(self.ps.install_claude_theme(self.src, self.dir))
        self.assertEqual(open(self.dst).read(), "matugen's")


class Template(unittest.TestCase):
    def test_renders_to_json_with_both_themes_in_noctalias_mode(self):
        text = open(TEMPLATE).read()
        # Noctalia's current mode (default), never a fixed one: the theme follows Noctalia's dark/light setting
        self.assertNotRegex(text, r"\.(dark|light)\.")
        # stand-in values for every placeholder: what's left must be JSON with the two themes the app knows
        rendered = re.sub(r"\{\{\s*colors\.\w+\.default\.(hue|saturation|lightness)\s*\}\}", "1", text)
        rendered = re.sub(r"\{\{\s*colors\.\w+\.default\.hex\s*\}\}", "#123456", rendered)
        self.assertNotIn("{{", rendered)
        themes = json.loads(rendered)["themes"]
        self.assertEqual(set(themes), {"kitty", "kitty-mono"})
        for theme in themes.values():
            self.assertEqual(set(theme["light"]), set(theme["dark"]))


if __name__ == "__main__":
    unittest.main()
