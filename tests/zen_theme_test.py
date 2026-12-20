"""zen-theme: importing Noctalia's stylesheets in Zen profiles, and the templates it imports. Nothing real is
touched: every path is a temp dir."""
import importlib.machinery
import importlib.util
import os
import re
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "config", "hypr", "scripts", "zen-theme")
TEMPLATES = os.path.join(HERE, "..", "config", "noctalia", "templates")


def load():
    loader = importlib.machinery.SourceFileLoader("zen_theme", SCRIPT)
    spec = importlib.util.spec_from_loader("zen_theme", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class Setup(unittest.TestCase):
    def setUp(self):
        self.zt = load()
        self.tmp = tempfile.TemporaryDirectory()
        self.root = os.path.join(self.tmp.name, "zen")
        self.profile = os.path.join(self.root, "abc.Default (release)")
        os.makedirs(self.profile)
        open(os.path.join(self.profile, "prefs.js"), "w").close()
        self.css = os.path.join(self.tmp.name, "state")

    def tearDown(self):
        self.tmp.cleanup()

    def read(self, *parts):
        return open(os.path.join(self.profile, *parts)).read()

    def test_finds_profiles_with_prefs_only(self):
        os.makedirs(os.path.join(self.root, "PROFILE_DIR", "chrome"))
        self.assertEqual(self.zt.profiles([self.root, os.path.join(self.tmp.name, "none")]), [self.profile])

    def test_fresh_profile_gets_imports_and_the_pref(self):
        self.assertTrue(self.zt.setup(self.profile, self.css))
        self.assertEqual(self.read("chrome", "userChrome.css"), f'@import "{self.css}/zen-userChrome.css";\n')
        self.assertEqual(self.read("chrome", "userContent.css"), f'@import "{self.css}/zen-userContent.css";\n')
        self.assertEqual(self.read("user.js"),
                         'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);\n')

    def test_follows_noctalias_mode(self):
        os.makedirs(self.css)
        for m, ui, content in (("dark", 1, 0), ("light", 0, 1)):
            with open(os.path.join(self.css, "zen-userChrome.css"), "w") as f:
                f.write(f"/* yoake: Noctalia mode {m} (zen-theme reads this line) */\n:root {{}}\n")
            self.zt.setup(self.profile, self.css)
            self.assertEqual(self.read("user.js"),
                             'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);\n'
                             f'user_pref("ui.systemUsesDarkTheme", {ui});\n'
                             f'user_pref("layout.css.prefers-color-scheme.content-override", {content});\n')

    def test_keeps_own_css_and_prefs_and_is_idempotent(self):
        os.makedirs(os.path.join(self.profile, "chrome"))
        with open(os.path.join(self.profile, "chrome", "userChrome.css"), "w") as f:
            f.write("#nav-bar { opacity: .9 }\n")
        with open(os.path.join(self.profile, "user.js"), "w") as f:
            f.write('user_pref("a", 1);\nuser_pref("toolkit.legacyUserProfileCustomizations.stylesheets", false);\n')
        self.assertTrue(self.zt.setup(self.profile, self.css))
        chrome = self.read("chrome", "userChrome.css")
        self.assertTrue(chrome.startswith("@import"))
        self.assertIn("#nav-bar { opacity: .9 }", chrome)
        self.assertEqual(self.read("user.js"),
                         'user_pref("a", 1);\nuser_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);\n')
        self.assertFalse(self.zt.setup(self.profile, self.css))
        self.assertEqual(self.read("chrome", "userChrome.css"), chrome)
        self.assertEqual(sorted(os.listdir(os.path.join(self.profile, "chrome"))), ["userChrome.css", "userContent.css"])


class Templates(unittest.TestCase):
    def test_both_render_whole_css(self):
        for name in ("zen-userChrome.css", "zen-userContent.css"):
            text = open(os.path.join(TEMPLATES, name)).read()
            rendered = re.sub(r"\{\{ mode \}\}", "dark", text)
            rendered = re.sub(r"\{\{\s*colors\.\w+\.(dark|light|default)\.hex\s*\}\}", "#123456", rendered)
            self.assertNotIn("{{", rendered, name)
            self.assertEqual(rendered.count("{"), rendered.count("}"), name)


if __name__ == "__main__":
    unittest.main()
