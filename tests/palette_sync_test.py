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
TANKOBON_TEMPLATE = os.path.join(HERE, "..", "config", "noctalia", "templates", "tankobon.json")
BRAVE_TEMPLATE = os.path.join(HERE, "..", "config", "noctalia", "templates", "brave-theme.json")
LOOMOTH_TEMPLATE = os.path.join(HERE, "..", "config", "noctalia", "templates", "loomoth-theme.json")
TANKOBON_ROLES = {"surface", "surface_container", "surface_container_high", "on_surface", "on_surface_variant",
                  "outline", "primary", "error"}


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


COLOURS = json.dumps({"version": 1, "dark": {"primary": "#e4677f"}, "light": {"primary": "#e4677f"}})


class InstallTankobonColours(unittest.TestCase):
    def setUp(self):
        self.ps = load()
        self.tmp = tempfile.TemporaryDirectory()
        self.src = os.path.join(self.tmp.name, "tankobon-wallpaper.json")
        self.dir = os.path.join(self.tmp.name, "tankobon")
        self.dst = os.path.join(self.dir, "wallpaper.json")

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, path, text):
        with open(path, "w") as f:
            f.write(text)

    def test_replaces_matugens_colours(self):
        os.mkdir(self.dir)
        self.write(self.dst, "matugen's")
        self.write(self.src, COLOURS)
        self.assertTrue(self.ps.install_tankobon_colours(self.src, self.dst))
        self.assertEqual(open(self.dst).read(), COLOURS)
        self.assertEqual(os.listdir(self.dir), ["wallpaper.json"])  # no temp file left

    def test_unchanged_colours_are_not_rewritten(self):
        os.mkdir(self.dir)
        self.write(self.dst, COLOURS)
        self.write(self.src, COLOURS)
        self.assertFalse(self.ps.install_tankobon_colours(self.src, self.dst))

    def test_no_tankobon_does_nothing(self):
        self.write(self.src, COLOURS)
        self.assertFalse(self.ps.install_tankobon_colours(self.src, self.dst))
        self.assertFalse(os.path.exists(self.dir))

    def test_missing_half_written_or_wrong_palette_keeps_the_app_colours(self):
        os.mkdir(self.dir)
        self.write(self.dst, "matugen's")
        self.assertFalse(self.ps.install_tankobon_colours(self.src, self.dst))
        for bad in (COLOURS[:20], "[]", json.dumps({"version": 2, "dark": {}, "light": {}}),
                    json.dumps({"version": 1, "dark": {}})):
            self.write(self.src, bad)
            self.assertFalse(self.ps.install_tankobon_colours(self.src, self.dst))
        self.assertEqual(open(self.dst).read(), "matugen's")


class TankobonTemplate(unittest.TestCase):
    def test_renders_the_roles_tankobon_reads_in_noctalias_mode(self):
        text = open(TANKOBON_TEMPLATE).read()
        self.assertNotRegex(text, r"\.(dark|light)\.")  # Noctalia's current mode in both slots
        rendered = re.sub(r"\{\{\s*colors\.\w+\.default\.hex\s*\}\}", "#123456", text)
        self.assertNotIn("{{", rendered)
        d = json.loads(rendered)
        self.assertEqual(d["version"], 1)
        self.assertEqual(set(d["dark"]), TANKOBON_ROLES)
        self.assertEqual(set(d["light"]), TANKOBON_ROLES)


MANIFEST = json.dumps({"manifest_version": 3, "theme": {"colors": {"frame": [1, 2, 3]}}})


class InstallBraveTheme(unittest.TestCase):
    def setUp(self):
        self.ps = load()
        self.tmp = tempfile.TemporaryDirectory()
        self.src = os.path.join(self.tmp.name, "brave-theme.json")
        self.dir = os.path.join(self.tmp.name, "brave-theme")
        self.dst = os.path.join(self.dir, "manifest.json")
        self.pak = os.path.join(self.dir, "Cached Theme.pak")

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, path, text):
        with open(path, "w") as f:
            f.write(text)

    def test_replaces_matugens_theme_and_drops_the_compiled_copy(self):
        os.mkdir(self.dir)
        self.write(self.dst, "matugen's")
        self.write(self.pak, "compiled")
        self.write(self.src, MANIFEST)
        self.assertTrue(self.ps.install_brave_theme(self.src, self.dst))
        self.assertEqual(open(self.dst).read(), MANIFEST)
        self.assertEqual(os.listdir(self.dir), ["manifest.json"])  # no temp file, no stale Cached Theme.pak

    def test_unchanged_theme_is_not_rewritten(self):
        os.mkdir(self.dir)
        self.write(self.dst, MANIFEST)
        self.write(self.src, MANIFEST)
        self.write(self.pak, "compiled")
        self.assertFalse(self.ps.install_brave_theme(self.src, self.dst))
        self.assertTrue(os.path.exists(self.pak))

    def test_no_theme_folder_does_nothing(self):
        self.write(self.src, MANIFEST)
        self.assertFalse(self.ps.install_brave_theme(self.src, self.dst))
        self.assertFalse(os.path.exists(self.dir))

    def test_missing_half_written_or_wrong_manifest_keeps_brave_s_theme(self):
        os.mkdir(self.dir)
        self.write(self.dst, "matugen's")
        self.assertFalse(self.ps.install_brave_theme(self.src, self.dst))
        for bad in (MANIFEST[:20], "[]", json.dumps({"theme": {}}), json.dumps({"theme": {"colors": {"frame": 1}}})):
            self.write(self.src, bad)
            self.assertFalse(self.ps.install_brave_theme(self.src, self.dst))
        self.assertEqual(open(self.dst).read(), "matugen's")


class BraveTemplate(unittest.TestCase):
    def test_renders_a_theme_manifest_of_rgb_triples(self):
        text = open(BRAVE_TEMPLATE).read()
        rendered = re.sub(r"\{\{\s*colors\.\w+\.default\.rgb_csv\s*\}\}", "1, 2, 3", text)
        self.assertNotIn("{{", rendered)
        d = json.loads(rendered)
        self.assertEqual(d["manifest_version"], 3)
        for name, rgb in d["theme"]["colors"].items():
            self.assertEqual(rgb[:3], [1, 2, 3], name)


class LoomothTheme(unittest.TestCase):
    def setUp(self):
        self.ps = load()
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.src = os.path.join(self.tmp.name, "loomoth-theme.json")
        self.data = os.path.join(self.tmp.name, "userdata")
        self.dst = os.path.join(self.data, "themes", "yoake.json")

    def write(self, text):
        with open(self.src, "w") as f:
            f.write(text)

    def test_installs_once_and_leaves_no_temp_file(self):
        os.mkdir(self.data)
        self.write('{"colors": {"text": "#ffffff"}}')
        self.assertTrue(self.ps.install_loomoth_theme(self.src, self.data))
        self.assertFalse(self.ps.install_loomoth_theme(self.src, self.data))
        self.assertEqual(os.listdir(os.path.dirname(self.dst)), ["yoake.json"])

    def test_no_loomoth_or_a_half_written_theme_does_nothing(self):
        self.write('{"colors": {}}')
        self.assertFalse(self.ps.install_loomoth_theme(self.src, self.data))
        self.assertFalse(os.path.exists(self.data))
        os.mkdir(self.data)
        self.write('{"colors": {"te')
        self.assertFalse(self.ps.install_loomoth_theme(self.src, self.data))
        self.assertFalse(os.path.exists(self.dst))

    def test_the_template_renders_to_a_whole_theme(self):
        text = open(LOOMOTH_TEMPLATE).read().replace("{{ mode }}", "dark")
        d = json.loads(re.sub(r"\{\{colors\.\w+\.default\.hex\}\}", "#123456", text))
        self.assertNotIn("{{", json.dumps(d))
        self.assertEqual((d["version"], d["id"], d["appearance"]), (1, "yoake", "dark"))
        self.assertEqual(set(d["colors"].values()), {"#123456"})


if __name__ == "__main__":
    unittest.main()
