"""wallsync: what Noctalia's changes lead to, the library it builds, and reading Noctalia's settings. Nothing real is
touched: every path is a temp dir and wallfx is a stub."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
WALLSYNC = os.path.join(HERE, "..", "config", "hypr", "scripts", "wallsync")
REAL_RUN = subprocess.run  # tests swap wallsync's subprocess.run (the shared module's) and put this back


def load(tmp):
    os.environ["YOAKE_WALL_LIBRARY"] = os.path.join(tmp, "lib")
    os.environ["YOAKE_NOCTALIA_SETTINGS"] = os.path.join(tmp, "settings.toml")
    os.environ["YOAKE_WALL_PAIRS"] = os.path.join(tmp, "pairs")
    loader = importlib.machinery.SourceFileLoader("wallsync", WALLSYNC)
    spec = importlib.util.spec_from_loader("wallsync", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


SCENE = {"type": "we", "we_id": "7"}
VIDEO = {"type": "video", "path": "/v/clip.mp4"}


class Decide(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.ws = load(self.tmp.name)
        self.index = {"/lib/Workshop/a · 7.png": SCENE, "/lib/Videos/clip.png": VIDEO}

    def tearDown(self):
        self.tmp.cleanup()

    def test_a_workshop_still_starts_the_scene(self):
        got = self.ws.decide({"DP-1": "/lib/Workshop/a · 7.png", "DP-3": "/lib/Workshop/a · 7.png"}, {}, self.index)
        self.assertEqual(got, [("/lib/Workshop/a · 7.png", ["DP-1", "DP-3"], SCENE)])

    def test_a_still_already_on_the_other_screen_counts_for_both(self):
        walls = {"DP-1": "/lib/Workshop/a · 7.png", "DP-3": "/lib/Workshop/a · 7.png"}
        got = self.ws.decide({"DP-1": "/lib/Workshop/a · 7.png"}, {}, self.index, walls)
        self.assertEqual(got[0][1], ["DP-1", "DP-3"])

    def test_a_video_still_starts_the_video(self):
        got = self.ws.decide({"DP-3": "/lib/Videos/clip.png"}, {}, self.index)
        self.assertEqual(got, [("/lib/Videos/clip.png", ["DP-3"], VIDEO)])

    def test_wallfx_own_change_needs_nothing(self):
        playing = {"DP-3": dict(SCENE, still="/lib/Workshop/a · 7.png")}
        self.assertEqual(self.ws.decide({"DP-3": "/lib/Workshop/a · 7.png"}, playing, self.index), [])

    def test_a_picture_over_a_player_stops_it(self):
        playing = {"DP-1": dict(VIDEO, still="/lib/Videos/clip.png")}
        self.assertEqual(self.ws.decide({"DP-1": "/p/pic.webp"}, playing, self.index), [("/p/pic.webp", ["DP-1"], None)])

    def test_a_picture_with_nothing_playing_needs_nothing(self):
        self.assertEqual(self.ws.decide({"DP-1": "/p/pic.webp"}, {}, self.index), [])


class Outline(unittest.TestCase):
    """What wallsync hands wallfx, and the Outline transition's maps (wallsync outline)."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.ws = load(self.tmp.name)
        self.calls = []

        class FX:
            def apply(fx, pic, outs, extra):
                self.calls.append((pic, outs, extra))
        self.fx = FX()

    def tearDown(self):
        self.tmp.cleanup()

    def test_a_picture_change_hands_wallfx_nothing_extra(self):
        self.ws.run_action(self.fx, "/p/new.webp", ["DP-1"], None)
        self.assertEqual(self.calls, [("/p/new.webp", ["DP-1"], {})])

    def test_outline_maps_come_from_wallfx_cache(self):
        class Maps:
            CACHE = "/cache"
            def _key(m, img): return "k-" + os.path.basename(img)
            def _cached_perfil(m, base): return (base + "-field.png", base + "-line.png") if base.endswith("a.png") else None
            def colors(m, img): return ("#ff0000", "#eeeeee")
        self.assertEqual(self.ws.outline_maps(Maps(), "/p/a.png"),
                         ("/cache/perfil/k-a.png-field.png", "/cache/perfil/k-a.png-line.png", "#eeeeee"))
        self.assertIsNone(self.ws.outline_maps(Maps(), "/p/b.png"))

    def test_wallfx_busy(self):
        state = os.path.join(self.tmp.name, "skwd-wallfx.state")
        self.ws.WALLFX_STATE = state
        self.assertFalse(self.ws.wallfx_busy())
        for word, busy in (("idle", False), ("skip", False), ("preparing", True), ("run", True), ("held", True)):
            with open(state, "w") as f:
                f.write(word + "\n")
            self.assertEqual(self.ws.wallfx_busy(), busy, word)

    def test_noctalia_settings(self):
        with open(os.environ["YOAKE_NOCTALIA_SETTINGS"], "w") as f:
            f.write('[wallpaper.default]\npath = "/d.png"\n\n[wallpaper.monitors.DP-1]\npath = "/a.png"\n\n'
                    '[wallpaper.monitors.DP-3]\npath = "/b.png"\n')
        self.assertEqual(self.ws.noctalia_walls(os.environ["YOAKE_NOCTALIA_SETTINGS"]), {"DP-1": "/a.png", "DP-3": "/b.png"})
        self.assertEqual(self.ws.noctalia_walls("/nonexistent"), {})


class Library(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = self.tmp.name
        self.ws = ws = load(t)
        self.pics, self.vids, self.shop = (os.path.join(t, d) for d in ("pics", "vids", "shop"))
        for d in (self.pics, self.vids, self.shop):
            os.makedirs(d)
        open(os.path.join(self.vids, "clip.mp4"), "wb").close()
        self.frame = os.path.join(t, "clip-frame.png")
        open(self.frame, "wb").close()
        for we, kind, title in (("7", "scene", "A/B scene"), ("8", "web", "A web page"), ("9", "Video", "Clip")):
            os.makedirs(os.path.join(self.shop, we))
            with open(os.path.join(self.shop, we, "project.json"), "w") as f:
                json.dump({"type": kind, "title": title, "file": "clip.mp4"}, f)
            open(os.path.join(self.shop, we, "preview.jpg"), "wb").close()
        ws._skwd_paths = lambda: (self.pics, self.vids, self.shop)
        ws.SCENE_RENDERS = os.path.join(t, "renders")
        self.framed = []
        self.fx = type("FX", (), {"frame": staticmethod(lambda p: self.framed.append(p) or self.frame)})()

    def tearDown(self):
        self.tmp.cleanup()

    def test_build(self):
        index = self.ws.build_library(self.fx)
        lib = self.ws.LIB
        self.assertEqual(os.readlink(os.path.join(lib, "Pictures")), self.pics)
        self.assertEqual(sorted(os.listdir(os.path.join(lib, "Workshop"))), ["A B scene · 7.jpg", "Clip · 9.jpg"])
        self.assertEqual(os.listdir(os.path.join(lib, "Videos")), ["clip.png"])
        self.assertEqual(index[os.path.join(lib, "Workshop", "A B scene · 7.jpg")], {"type": "we", "we_id": "7"})
        self.assertEqual(index[os.path.join(lib, "Videos", "clip.png")]["path"], os.path.join(self.vids, "clip.mp4"))

    def test_rebuild_drops_unsubscribed_and_keeps_strangers(self):
        self.ws.build_library(self.fx)
        stranger = os.path.join(self.ws.LIB, "Workshop", "mine.png")
        open(stranger, "wb").close()
        import shutil
        shutil.rmtree(os.path.join(self.shop, "7"))
        self.ws.build_library(self.fx)
        self.assertEqual(sorted(os.listdir(os.path.join(self.ws.LIB, "Workshop"))), ["Clip · 9.jpg", "mine.png"])

    def test_a_cached_scene_render_beats_the_preview(self):
        os.makedirs(self.ws.SCENE_RENDERS)
        render = os.path.join(self.ws.SCENE_RENDERS, "7-2560x1440.png")
        open(render, "wb").close()
        self.ws.build_library(self.fx)
        self.assertEqual(os.readlink(os.path.join(self.ws.LIB, "Workshop", "A B scene · 7.png")), render)

    def test_a_workshop_video_still_comes_from_the_video_not_the_small_preview(self):
        open(os.path.join(self.shop, "9", "clip.mp4"), "wb").close()
        self.ws.build_library(self.fx)
        self.assertEqual(os.readlink(os.path.join(self.ws.LIB, "Workshop", "Clip · 9.png")), self.frame)
        self.assertIn(os.path.join(self.shop, "9", "clip.mp4"), self.framed)

    def test_a_workshop_video_without_its_file_falls_back_to_the_preview(self):
        self.ws.build_library(self.fx)
        self.assertEqual(os.readlink(os.path.join(self.ws.LIB, "Workshop", "Clip · 9.jpg")),
                         os.path.join(self.shop, "9", "preview.jpg"))

    def test_info_badges_videos_and_workshop_items_and_reveals_their_files(self):
        index = self.ws.build_library(self.fx)
        lib = self.ws.LIB
        got = sorted(self.ws.info_lines(lib, index))
        self.assertEqual(got, [
            f"{os.path.join(lib, 'Videos', 'clip.png')}\tmovie\t{os.path.join(self.vids, 'clip.mp4')}",
            f"{os.path.join(lib, 'Workshop', 'A B scene · 7.jpg')}\tbrand-steam\t{os.path.join(self.shop, '7', 'project.json')}",
            f"{os.path.join(lib, 'Workshop', 'Clip · 9.jpg')}\tbrand-steam\t{os.path.join(self.shop, '9', 'project.json')}",
        ])
        self.assertEqual(len(list(self.ws.info_lines(os.path.join(lib, "Videos"), index))), 1)
        self.assertEqual(list(self.ws.info_lines(os.path.join(lib, "Pictures"), index)), [])

    def test_trash_a_picture_is_the_file_in_its_real_folder(self):
        index = self.ws.build_library(self.fx)
        open(os.path.join(self.pics, "p.png"), "wb").close()
        got = self.ws.trash_target(os.path.join(self.ws.LIB, "Pictures", "p.png"), index)
        self.assertEqual(got, (os.path.join(os.path.realpath(self.pics), "p.png"), None, None))

    def test_trash_a_video_still_is_its_video(self):
        index = self.ws.build_library(self.fx)
        got = self.ws.trash_target(os.path.join(self.ws.LIB, "Videos", "clip.png"), index)
        self.assertEqual(got, (os.path.join(self.vids, "clip.mp4"), None, None))

    def test_trash_a_workshop_still_is_its_item_folder(self):
        index = self.ws.build_library(self.fx)
        got = self.ws.trash_target(os.path.join(self.ws.LIB, "Workshop", "A B scene · 7.jpg"), index)
        self.assertEqual(got, (os.path.join(self.shop, "7"), None, "7"))

    def test_trash_refuses_unknown_stills_and_missing_files(self):
        index = self.ws.build_library(self.fx)
        target, why, _ = self.ws.trash_target(os.path.join(self.ws.LIB, "Videos", "other.png"), index)
        self.assertIsNone(target)
        target, why, _ = self.ws.trash_target(os.path.join(self.ws.LIB, "Pictures", "missing.png"), index)
        self.assertIsNone(target)
        import shutil
        shutil.rmtree(os.path.join(self.shop, "7"))
        target, why, _ = self.ws.trash_target(os.path.join(self.ws.LIB, "Workshop", "A B scene · 7.jpg"), index)
        self.assertIsNone(target)
        self.assertIn("gone", why)

    def test_describe_says_what_each_kind_does(self):
        index = self.ws.build_library(self.fx)
        open(os.path.join(self.pics, "p.png"), "wb").close()
        label, text = self.ws.describe_trash(os.path.join(self.ws.LIB, "Pictures", "p.png"), index)
        self.assertEqual(label, "Move to trash")
        label, text = self.ws.describe_trash(os.path.join(self.ws.LIB, "Videos", "clip.png"), index)
        self.assertIn("clip.mp4", text)
        self.ws.we_unsubscribe_tool = lambda: "/bin/true"
        self.ws.steam_running = lambda: False
        label, text = self.ws.describe_trash(os.path.join(self.ws.LIB, "Workshop", "A B scene · 7.jpg"), index)
        self.assertEqual(label, "Delete and unsubscribe")
        self.assertIn("Steam is closed", text)
        self.ws.we_unsubscribe_tool = lambda: None
        label, text = self.ws.describe_trash(os.path.join(self.ws.LIB, "Workshop", "A B scene · 7.jpg"), index)
        self.assertIsNone(label)
        self.assertIn("we-unsubscribe", text)

    def test_trash_a_workshop_item_unsubscribes_then_trashes_its_folder(self):
        self.ws.build_library(self.fx)
        item = os.path.join(self.shop, "7")
        self.ws.we_unsubscribe_tool = lambda: "/x/we-unsubscribe"
        calls = []

        def fake_run(args, **_):
            calls.append(args)
            if args[0] == "gio":
                import shutil
                shutil.rmtree(args[-1])
            return type("R", (), {"returncode": 0, "stderr": "", "stdout": "we-unsubscribe: unsubscribed 1"})()

        self.ws.subprocess.run = fake_run
        try:
            self.assertEqual(self.ws.trash(self.fx, os.path.join(self.ws.LIB, "Workshop", "A B scene · 7.jpg")), 0)
        finally:
            self.ws.subprocess.run = REAL_RUN
        self.assertEqual(calls[0], ["/x/we-unsubscribe", "7"])
        self.assertEqual(calls[1], ["gio", "trash", "--", item])
        self.assertEqual(calls[2][:3], ["skwd", "wall", "delete"])
        self.assertEqual(json.loads(calls[2][3]), {"name": "7", "type": "we", "we_id": "7"})
        self.assertEqual(os.listdir(os.path.join(self.ws.LIB, "Workshop")), ["Clip · 9.jpg"])

    def test_trash_a_video_runs_gio_on_it_and_drops_its_still(self):
        self.ws.build_library(self.fx)
        video = os.path.join(self.vids, "clip.mp4")
        calls = []

        def fake_run(args, **_):
            calls.append(args)
            os.remove(args[-1])
            return type("R", (), {"returncode": 0, "stderr": "", "stdout": ""})()

        self.ws.subprocess.run = fake_run
        try:
            self.assertEqual(self.ws.trash(self.fx, os.path.join(self.ws.LIB, "Videos", "clip.png")), 0)
        finally:
            self.ws.subprocess.run = REAL_RUN
        self.assertEqual(calls, [["gio", "trash", "--", video]])
        self.assertEqual(os.listdir(os.path.join(self.ws.LIB, "Videos")), [])



class Favourites(unittest.TestCase):
    """The skwd picker shares Noctalia's favourites: names both ways."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = self.tmp.name
        self.ws = ws = load(t)
        self.pics = os.path.join(t, "pics")
        os.makedirs(os.path.join(self.pics, "sub"))
        os.makedirs(ws.LIB)
        os.symlink(self.pics, os.path.join(ws.LIB, "Pictures"))
        for n in ("a.webp", "sub/b.png"):
            open(os.path.join(self.pics, n), "wb").close()
        self.scene = os.path.join(ws.LIB, "Workshop", "Scene · 7.png")
        self.clip = os.path.join(ws.LIB, "Videos", "clip.png")
        self.index = {self.scene: SCENE, self.clip: VIDEO, "/cache/frame.png": VIDEO}

    def tearDown(self):
        self.tmp.cleanup()

    def test_noctalia_to_skwd(self):
        favs = [self.scene, self.clip, os.path.join(self.ws.LIB, "Pictures", "a.webp"), os.path.join(self.pics, "sub/b.png")]
        self.assertEqual(self.ws.favourite_names(favs, self.index),
                         ["7", "/v/clip.mp4", os.path.join(os.path.realpath(self.pics), "a.webp"),
                          os.path.join(os.path.realpath(self.pics), "sub", "b.png")])

    def test_skwd_to_noctalia(self):
        fp = lambda *items: self.ws.favourite_path(items, self.index, self.pics)
        self.assertEqual(fp("7"), self.scene)
        self.assertEqual(fp("/v/clip.mp4"), self.clip)
        self.assertEqual(fp("", os.path.join(self.pics, "sub", "b.png")), os.path.join(self.ws.LIB, "Pictures", "sub", "b.png"))
        self.assertEqual(fp("99", "/elsewhere/c.webp"), "")
        self.assertEqual(fp(os.path.join(self.pics, "missing.webp")), "")


class Nudge(unittest.TestCase):
    """Noctalia's wallpaper_changed hook runs `wallsync nudge`; the running loop sleeps until one comes."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.ws = load(self.tmp.name)
        self.sock_path = os.path.join(self.tmp.name, "wallsync.sock")
        self.ws.NUDGE_SOCK = self.sock_path

    def tearDown(self):
        self.tmp.cleanup()

    def test_nobody_listening_is_quiet(self):
        self.assertFalse(self.ws.nudge(self.sock_path))
        open(self.sock_path, "w").close()                # a stale file where the socket was
        self.assertFalse(self.ws.nudge(self.sock_path))

    def test_the_hook_is_harmless_without_a_running_wallsync(self):
        env = dict(os.environ, XDG_RUNTIME_DIR=self.tmp.name)
        r = subprocess.run([WALLSYNC, "nudge"], env=env, capture_output=True, text=True, timeout=10)
        self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "", ""))

    def test_a_nudge_wakes_the_waiter_and_queued_ones_count_once(self):
        sock = self.ws.listen(self.sock_path)
        try:
            self.assertFalse(self.ws.wait_nudge(sock, 0.05))
            for _ in range(3):
                self.assertTrue(self.ws.nudge(self.sock_path))
            self.assertTrue(self.ws.wait_nudge(sock, 1))
            self.assertFalse(self.ws.wait_nudge(sock, 0.05))
        finally:
            sock.close()

    def test_listen_replaces_a_stale_socket(self):
        self.ws.listen(self.sock_path).close()
        sock = self.ws.listen(self.sock_path)
        try:
            self.assertTrue(self.ws.nudge(self.sock_path))
            self.assertTrue(self.ws.wait_nudge(sock, 1))
        finally:
            sock.close()

    def test_next_wait(self):
        nw = self.ws.next_wait
        self.assertEqual(nw({"library": 0, "enforce": [], "palette": 0}, 100), self.ws.FALLBACK)
        self.assertEqual(nw({"library": 0, "enforce": [], "palette": 0}, 100, away=True), self.ws.AWAY_CHECK)
        self.assertEqual(nw({"library": 102, "enforce": [101.5, 110], "palette": 103}, 100), 1.5)
        self.assertEqual(nw({"library": 99, "enforce": [], "palette": 0}, 100), 0)
        # while watching for skwd-daemon's restore, it looks every WATCH_STEP
        self.assertEqual(nw({"library": 0, "enforce": [], "palette": 0, "watch": 110}, 100), self.ws.WATCH_STEP)
        self.assertEqual(nw({"library": 0, "enforce": [], "palette": 0, "watch": 99}, 100), self.ws.FALLBACK)

    def test_a_restore_over_noctalia_is_caught_only_when_nothing_should_play(self):
        r = self.ws.unwanted_cover
        walls = {"DP-1": "/a.png", "DP-3": "/lib/Workshop/a · 7.png"}
        self.assertTrue(r({}, walls, ["linux-wallpaperengine"]))     # skwd's login restore, nothing picked
        self.assertFalse(r({}, walls, []))                            # nothing drawn over Noctalia
        playing = {"DP-3": dict(SCENE, still="/lib/Workshop/a · 7.png")}
        self.assertFalse(r(playing, walls, ["linux-wallpaperengine"]))  # a scene picked here: enforce's job
        stale = {"DP-3": dict(SCENE, still="/lib/Workshop/old · 9.png")}
        self.assertTrue(r(stale, walls, ["skwd-paper"]))               # a record Noctalia no longer shows

    def test_loop_acts_on_a_nudge_and_exits_once_noctalia_is_gone(self):
        ws = self.ws
        ws.FALLBACK, ws.AWAY_CHECK, ws.AWAY_EXIT = 60, 0.05, 0.3   # only a nudge can wake it in time
        ws.WALLFX_STATE = os.path.join(self.tmp.name, "no-state")
        ws.outline_on = lambda: False
        settings = os.environ["YOAKE_NOCTALIA_SETTINGS"]
        ws.SETTINGS = settings

        def write(pic):
            with open(settings, "w") as f:
                f.write('[wallpaper.monitors.DP-3]\npath = "%s"\n' % pic)

        write("/a.png")
        seen, running = [], [True]
        ws.decide = lambda changed, *a, **k: seen.append(changed) or []

        class Fx:
            def _noctalia_running(self):
                return running[0]

            def noctalia_playing(self):
                return {}

        sock = ws.listen(self.sock_path)
        todo = {"library": 0, "enforce": [], "palette": 0, "watch": 0}
        result = []
        t = threading.Thread(target=lambda: result.append(ws.loop(Fx(), todo, threading.Lock(), sock)), daemon=True)
        try:
            t.start()
            ws.nudge(self.sock_path)                     # first look: records settings.toml's mtime
            time.sleep(0.2)
            write("/b.png")
            os.utime(settings, ns=(time.time_ns(), time.time_ns() + 10**9))
            ws.nudge(self.sock_path)
            deadline = time.time() + 2
            while not seen and time.time() < deadline:
                time.sleep(0.02)
            self.assertEqual(seen, [{"DP-3": "/b.png"}])
            running[0] = False
            ws.nudge(self.sock_path)
            t.join(3)
            self.assertFalse(t.is_alive())
            self.assertEqual(result, [0])
        finally:
            sock.close()


    def test_loop_stops_skwd_restore_at_once_while_watching(self):
        ws = self.ws
        ws.FALLBACK, ws.WATCH_STEP = 60, 0.02          # only the watch can wake it in time
        ws.WALLFX_STATE = os.path.join(self.tmp.name, "no-state")
        ws.SETTINGS = os.environ["YOAKE_NOCTALIA_SETTINGS"]
        drawn, stopped = [[]], []
        ws.covers = lambda: drawn[0]
        ws.enforce = lambda fx: stopped.append(list(drawn[0])) or drawn.__setitem__(0, [])

        class Fx:
            def _noctalia_running(self):
                return True

            def noctalia_playing(self):
                return {}

        sock = ws.listen(self.sock_path)
        todo = {"library": 0, "enforce": [], "palette": 0, "watch": time.time() + 30}
        threading.Thread(target=lambda: ws.loop(Fx(), todo, threading.Lock(), sock), daemon=True).start()
        try:
            time.sleep(0.1)
            self.assertEqual(stopped, [])                # nothing drawn over Noctalia: left alone
            drawn[0] = ["linux-wallpaperengine"]         # skwd-daemon restores its last scene
            deadline = time.time() + 1
            while not stopped and time.time() < deadline:
                time.sleep(0.01)
            self.assertEqual(stopped, [["linux-wallpaperengine"]])
        finally:
            sock.close()


class Widen(unittest.TestCase):
    """What the card's Widen button would do: which screens, which sizes, the cost, and why not."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.ws = load(self.tmp.name)
        self.sizes = {"DP-1": (1440, 2560), "DP-3": (2560, 1440)}
        self.pics = {"/p/tall.webp": (885, 1440), "/p/wide.webp": (3840, 2160), "/p/square.png": (1000, 1000)}

    def tearDown(self):
        self.tmp.cleanup()

    def test_a_job_started_by_a_service_is_moved_out_of_it(self):
        cg = os.path.join(self.tmp.name, "cgroup")
        for line, want in [("0::/user.slice/user-1000.slice/user@1000.service/app.slice/skwd-daemon.service", True),
                           ("0::/user.slice/user-1000.slice/user@1000.service/app.slice/run-r1.scope", False),
                           ("0::/user.slice/user-1000.slice/session-2.scope", False)]:
            with open(cg, "w") as f:
                f.write(line + "\n")
            self.assertEqual(self.ws.in_service_of_its_own(cg), want, line)

    def plan(self, pic):
        return self.ws.widen_plan(pic, self.sizes, self.pics.get)

    def check(self, pic, cached=lambda size: False):
        real = self.ws.picture_size
        self.ws.picture_size = self.pics.get
        try:
            return self.ws.widen_check(pic, self.sizes, cached)
        finally:
            self.ws.picture_size = real

    def test_portrait_screens_keep_it_landscape_ones_get_it_widened(self):
        self.assertEqual(self.plan("/p/tall.webp"), (["DP-1"], {(2560, 1440): ["DP-3"]}, None))

    def test_landscape_screens_of_one_size_share_a_copy(self):
        self.sizes.update({"DP-2": (2560, 1440), "HDMI-A-1": (1920, 1080)})
        _, wide, _ = self.plan("/p/tall.webp")
        self.assertEqual(wide, {(2560, 1440): ["DP-2", "DP-3"], (1920, 1080): ["HDMI-A-1"]})

    def test_wide_square_and_unreadable_pictures_are_refused(self):
        for pic in ("/p/wide.webp", "/p/square.png", "/p/missing.png"):
            self.assertIsNotNone(self.plan(pic)[2], pic)

    def test_no_landscape_screen_no_widening(self):
        del self.sizes["DP-3"]
        self.assertIn("No landscape screen", self.plan("/p/tall.webp")[2])

    def test_the_check_names_the_screens_and_the_cost(self):
        ok, text = self.check("/p/tall.webp")
        self.assertTrue(ok)
        self.assertIn("2560×1440 for DP-3", text)
        self.assertIn("original stays on DP-1", text)
        self.assertIn("$0.40", text)

    def test_a_cached_copy_is_free(self):
        ok, text = self.check("/p/tall.webp", cached=lambda size: True)
        self.assertTrue(ok)
        self.assertIn("free", text)
        self.assertNotIn("$", text)

    def test_rotated_screens_swap_their_sides(self):
        mons = [{"name": "DP-1", "width": 2560, "height": 1440, "transform": 3},
                {"name": "DP-3", "width": 2560, "height": 1440, "transform": 0}]
        self.ws.subprocess.run = lambda *a, **k: subprocess.CompletedProcess(a, 0, json.dumps(mons), "")
        try:
            self.assertEqual(self.ws.screen_sizes(), {"DP-1": (1440, 2560), "DP-3": (2560, 1440)})
        finally:
            self.ws.subprocess.run = REAL_RUN


class Pairs(unittest.TestCase):
    """A widened picture and its portrait original: which screen gets which, and the file swaps."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.ws = load(self.tmp.name)
        self.sizes = {"DP-1": (1440, 2560), "DP-3": (2560, 1440)}
        self.orig = os.path.join(self.tmp.name, "orig.webp")
        self.pic = os.path.join(self.tmp.name, "pic.webp")
        from PIL import Image
        Image.new("RGB", (90, 160), "red").save(self.orig, "WEBP")
        Image.new("RGB", (160, 90), "blue").save(self.pic, "WEBP")
        self.ws.save_pairs({os.path.realpath(self.pic): {"original": self.orig, "size": [160, 90]}})

    def tearDown(self):
        self.tmp.cleanup()

    def test_a_widened_picture_knows_its_original(self):
        self.assertEqual(self.ws.pair_of(self.pic), self.orig)
        self.assertIsNone(self.ws.pair_of(self.orig))

    def test_portrait_screens_get_the_original(self):
        got = self.ws.pair_targets(os.path.realpath(self.pic), self.orig, self.sizes, {})
        self.assertEqual(got["DP-1"], self.orig)
        self.assertEqual(os.path.realpath(got["DP-3"]), os.path.realpath(self.pic))

    def test_fresh_pixels_take_a_spelling_no_screen_shows(self):
        real = os.path.realpath(self.pic)
        self.ws.spellings = lambda r: ["/lib/Pictures/pic.webp", r]
        got = self.ws.pair_targets(real, self.orig, self.sizes, {"DP-3": "/lib/Pictures/pic.webp"}, fresh=True)
        self.assertEqual(got["DP-3"], real)

    def test_applying_a_widened_picture_fixes_only_portrait_screens(self):
        pairs = self.ws.load_pairs()
        got = self.ws.pair_fixes({"DP-1": self.pic, "DP-3": self.pic}, pairs, self.sizes)
        self.assertEqual(got, [("DP-1", self.orig)])
        self.assertEqual(self.ws.pair_fixes({"DP-1": self.orig}, pairs, self.sizes), [])

    def test_a_widened_picture_is_not_widened_again(self):
        ok, text = self.ws.widen_check(self.pic, self.sizes, lambda size: False)
        self.assertFalse(ok)
        self.assertIn("Already widened", text)

    def test_replacing_keeps_the_format_and_the_date(self):
        os.utime(self.pic, (1_000_000, 1_000_000))
        self.ws.replace_keeping_date(self.pic, self.orig)
        from PIL import Image
        with Image.open(self.pic) as im:
            self.assertEqual((im.format, im.size), ("WEBP", (90, 160)))
        self.assertEqual(int(os.stat(self.pic).st_mtime), 1_000_000)

    def test_unwiden_puts_the_original_back(self):
        real = self.ws.noctalia_msg
        self.ws.noctalia_msg = lambda *a: (True, "")
        self.ws.skwd_refresh = lambda r: None
        try:
            self.assertEqual(self.ws.unwiden(self.pic), 0)
        finally:
            self.ws.noctalia_msg = real
        from PIL import Image
        with Image.open(self.pic) as im:
            self.assertEqual(im.size, (90, 160))
        self.assertFalse(os.path.exists(self.orig))
        self.assertEqual(self.ws.load_pairs(), {})


class WidenScript(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["YOAKE_WIDEN_CACHE"] = self.tmp.name
        loader = importlib.machinery.SourceFileLoader("widen", os.path.join(os.path.dirname(WALLSYNC), "widen"))
        spec = importlib.util.spec_from_loader("widen", loader)
        self.w = importlib.util.module_from_spec(spec)
        loader.exec_module(self.w)

    def tearDown(self):
        del os.environ["YOAKE_WIDEN_CACHE"]
        self.tmp.cleanup()

    def test_canvas_is_the_screen_or_scaled_to_4_megapixels(self):
        self.assertEqual(self.w.canvas(2560, 1440), (2560, 1440))
        w, h = self.w.canvas(3840, 2160)
        self.assertLessEqual(w * h, self.w.MAX_PIXELS)
        self.assertAlmostEqual(w / h, 16 / 9, places=2)

    def test_the_cache_follows_content_size_and_mode(self):
        a, b = os.path.join(self.tmp.name, "a.png"), os.path.join(self.tmp.name, "b.png")
        for p, data in ((a, b"one"), (b, b"two")):
            with open(p, "wb") as f:
                f.write(data)
        self.assertNotEqual(self.w.cache_path(a, 2560, 1440, "high"), self.w.cache_path(b, 2560, 1440, "high"))
        self.assertNotEqual(self.w.cache_path(a, 2560, 1440, "high"), self.w.cache_path(a, 1920, 1080, "high"))
        self.assertNotEqual(self.w.cache_path(a, 2560, 1440, "high"), self.w.cache_path(a, 2560, 1440, "fast"))

    def test_a_cached_picture_never_calls_the_api(self):
        img = os.path.join(self.tmp.name, "tall.png")
        with open(img, "wb") as f:
            f.write(b"tall")
        out = self.w.cache_path(img, 2560, 1440, "high")
        with open(out, "wb") as f:
            f.write(b"done")
        self.w.request = lambda *a, **k: self.fail("called the API")
        self.assertEqual(self.w.widen(img, 2560, 1440, "high"), out)

    def test_the_daily_limit_stops_new_widenings(self):
        img = os.path.join(self.tmp.name, "tall.png")
        with open(img, "wb") as f:
            f.write(b"tall")
        with open(self.w.LOG, "w") as f:
            f.write(f"{time.strftime('%Y-%m-%d')}T10:00:00\t40\tx.png\n" * 2)
        os.environ["YOAKE_WIDEN_DAILY_LIMIT"] = "2"
        try:
            self.w.request = lambda *a, **k: self.fail("called the API")
            with self.assertRaises(self.w.Failed):
                self.w.widen(img, 2560, 1440, "high")
        finally:
            del os.environ["YOAKE_WIDEN_DAILY_LIMIT"]
        self.assertEqual(self.w.spent(time.strftime("%Y-%m")), (80.0, 2))

    def picture(self, name, frame=None, both=True, rough=False):
        """A 640x360 widened picture of a 220 px wide original: a sky with a full-height tree inside the original,
        and, with FRAME (px painted beyond the original before it), panels on both sides or only the left one."""
        from PIL import Image, ImageDraw
        im = Image.linear_gradient("L").resize((640, 360))
        im = Image.merge("RGB", (im.point(lambda v: 120 + v // 4), im.point(lambda v: 200 + v // 8),
                                 im.point(lambda v: 240 - v // 8)))
        d = ImageDraw.Draw(im)
        d.rectangle((300, 0, 330, 360), fill=(50, 40, 40))
        if frame is not None:
            for box in ((0, 0, 209 - frame, 360), (430 + frame, 0, 640, 360))[:2 if both else 1]:
                d.rectangle(box, fill=(90, 140, 190))
                if rough:                                # a detailed panel: scenery that happens to have a hard edge
                    for x in range(box[0], box[2], 6):
                        d.line((x, 0, x, 360), fill=(40, 90, 60), width=3)
        path = os.path.join(self.tmp.name, name)
        im.save(path)
        return path

    def test_plain_panels_on_both_sides_are_a_frame(self):
        self.assertTrue(self.w.framed(self.picture("a.png", frame=30), 220))
        self.assertTrue(self.w.framed(self.picture("b.png", frame=0), 220))   # right at the original's edges

    def test_scenery_is_not_a_frame(self):
        self.assertFalse(self.w.framed(self.picture("a.png"), 220))
        self.assertFalse(self.w.framed(self.picture("b.png", frame=30, both=False), 220))
        self.assertFalse(self.w.framed(self.picture("c.png", frame=30, rough=True), 220))

    def api(self, sample):
        """Stands in for the API: takes the job, returns SAMPLE (a file). The bodies it was sent are in self.sent."""
        self.sent = []

        def request(url, key, body=None):
            if body is not None:
                self.sent.append(body)
                return {"id": "1", "polling_url": "poll", "cost": 40}
            return {"status": "Ready", "result": {"sample": "file://" + sample}}
        self.w.request = request
        self.w.api_key = lambda: "key"
        self.w.time.sleep = lambda s: None
        self.w.JOBS = os.path.join(self.tmp.name, "jobs")

    def tall(self):
        from PIL import Image
        img = os.path.join(self.tmp.name, "tall.png")
        Image.new("RGB", (220, 360), (120, 200, 240)).save(img)
        return img

    def test_a_framed_result_is_refused_but_logged_and_kept_aside(self):
        img = self.tall()
        self.api(self.picture("framed.png", frame=30))
        with self.assertRaisesRegex(self.w.Failed, "frame"):
            self.w.widen(img, 640, 360, "high")
        out = self.w.cache_path(img, 640, 360, "high")
        self.assertFalse(os.path.exists(out))            # so widening it again asks FLUX again
        self.assertTrue(os.path.isfile(out[:-len(".png")] + ".rejected.png"))
        self.assertEqual(self.w.spent(time.strftime("%Y-%m")), (40.0, 1))   # it was paid for all the same

    def test_a_good_result_is_cached_and_logged(self):
        img = self.tall()
        self.api(self.picture("good.png"))
        out = self.w.widen(img, 640, 360, "high")
        self.assertEqual(out, self.w.cache_path(img, 640, 360, "high"))
        self.assertTrue(os.path.isfile(out))
        self.assertEqual(self.w.spent(time.strftime("%Y-%m")), (40.0, 1))

    def test_flux_is_asked_to_paint_to_the_edges(self):
        self.api(self.picture("good.png"))
        self.w.widen(self.tall(), 640, 360, "high")
        self.assertIn("edges", self.sent[0]["prompt"])


if __name__ == "__main__":
    unittest.main()
