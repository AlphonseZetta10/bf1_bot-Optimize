import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from gui import engine
from release.scripts import elite_profile as elite
from tools.elite_deploy import profile_recipe


@unittest.skipUnless(os.name == "nt", "Windows one-click installer")
class OneClickElite(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.pkg, self.game, self.backup = root/"package", root/"clean game", root/"backup"
        reference = root/"build"/"ModData"/"tested"
        stock = reference.parents[1]
        mods = self.pkg/"Frosty/Mods"
        mods.mkdir(parents=True)
        self.backup.mkdir()
        for game in (stock, self.game):
            (game/"Data").mkdir(parents=True)
            (game/"Patch").mkdir()
            (game/"Patch/layout.toc").write_bytes(b"original layout")
            (game/"Patch/map.sb").write_bytes(b"keep")
        (reference/"Patch").mkdir(parents=True)
        (reference/"Patch/layout.toc").write_bytes(b"new layout")
        (reference/"Patch/map.sb").write_bytes(b"keep")
        (reference/"Patch/cas_05.cas").write_bytes(b"new elite payload")
        items = []
        for name, title in zip(elite.MODS, (engine.ELITE_AI_MOD, engine.ELITE_PLAYER_MOD)):
            (mods/name).write_bytes(title.encode())
            items.append(dict(name=title, version="1.0.0", category=engine.RELEASE_CATEGORY, file_name=str(mods/name)))
        (reference/"Patch/mods.json").write_text(json.dumps(items))
        import _winapi
        _winapi.CreateJunction(str(stock/"Data"), str(reference/"Data"))
        profile_recipe.build(reference, mods, self.pkg/elite.RECIPE, "1.0.0")
        self.ini = self.game/engine.TWEAK_FILE
        self.ini.write_bytes(b"; custom\r\n[elite_kits]\r\nenabled=0\r\nmax_per_team=7\r\n")

    def test_apply_and_reinstall(self):
        (self.game/"CryptBase.dll").touch()  # Presence fixture; no game binaries are executed.
        prefs = self.game/"user.cfg"
        prefs.write_bytes(b"GameTime.MaxVariableFps 60\r\n")
        elite.install(self.game, self.pkg, self.backup)
        active = self.game/"ModData"/elite.NAME
        self.assertEqual((active/"user.cfg").read_bytes(), prefs.read_bytes())
        self.assertFalse((active/"user.cfg").samefile(prefs))
        self.assertTrue((active/"Patch/map.sb").samefile(self.game/"Patch/map.sb"))
        self.assertEqual((active/"Patch/cas_05.cas").read_bytes(), b"new elite payload")
        self.assertEqual((self.game/"Patch/layout.toc").read_bytes(), b"original layout")
        self.assertIn(b"max_per_team=7\r\n", self.ini.read_bytes())
        self.assertEqual(engine.elite_launch_profile(self.game), active)
        elite.install(self.game, self.pkg, self.backup)
        self.assertTrue((self.backup/elite.NAME/elite.MARK).is_file())

    def test_broken_managed_profile_does_not_autoload_third_party_pack(self):
        (self.game/"CryptBase.dll").touch()
        elite.install(self.game, self.pkg, self.backup)
        active = self.game/"ModData"/elite.NAME
        mixed = active.with_name("PVE63")
        (mixed/"Patch").mkdir(parents=True)
        (mixed/"Data").mkdir()
        (mixed/"Patch/layout.toc").write_bytes((active/"Patch/layout.toc").read_bytes())
        manifest = active/"Patch/mods.json"
        mods = json.loads(manifest.read_bytes()) + [{"name": "Third-party PVE"}]
        (mixed/"Patch/mods.json").write_text(json.dumps(mods))
        self.assertTrue(engine.launch_profile_status(self.game, "custom:PVE63")["ready"])
        manifest.write_text(json.dumps(mods))
        self.assertFalse(engine.launch_profile_status(self.game, "auto")["ready"])
        manifest.unlink()
        self.assertFalse(engine.launch_profile_status(self.game, "auto")["ready"])

    def test_missing_runtime_keeps_clean_game_and_stops_old_managed_launch(self):
        before = self.ini.read_bytes()
        with self.assertRaisesRegex(ValueError, "Frosty 运行组件"):
            elite.install(self.game, self.pkg, self.backup)
        self.assertEqual(self.ini.read_bytes(), before)
        self.assertFalse((self.game/"ModData").exists())
        runtime = self.game/"CryptBase.dll"
        runtime.touch()
        elite.install(self.game, self.pkg, self.backup)
        runtime.unlink()
        for key in ("auto", "custom:" + elite.NAME):
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "Frosty 运行组件"):
                engine.launch_selection(self.game, key)
        self.assertIsNone(engine.launch_selection(self.game, "none")[0])

    def test_wrong_game_or_existing_user_profile_is_untouched(self):
        (self.game/"CryptBase.dll").touch()
        original = self.ini.read_bytes()
        (self.game/"Patch/layout.toc").write_bytes(b"other game head")
        with self.assertRaisesRegex(ValueError, "版本"):
            elite.install(self.game, self.pkg, self.backup)
        self.assertFalse((self.game/"ModData").exists())
        active = self.game/"ModData"/elite.NAME
        active.mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, "未覆盖"):
            elite.install(self.game, self.pkg, self.backup)
        self.assertEqual(self.ini.read_bytes(), original)
        self.assertEqual(list(active.iterdir()), [])

    def test_external_six_mod_directory_with_stale_marker_is_not_managed(self):
        (self.game / "CryptBase.dll").touch()
        profile = self.game / "ModData" / elite.NAME
        (profile / "Patch").mkdir(parents=True)
        (profile / elite.MARK).write_text(elite.NAME, encoding="ascii")
        manifest = profile / "Patch/mods.json"
        original = json.dumps([dict(name=m, version="1") for m in
                               (engine.SIX_CLASS_DEPLOY, "LocalMod1", "LocalMod2", "LocalMod3", "LocalMod4", "LocalMod5")]).encode()
        manifest.write_bytes(original)
        previous = self.ini.read_bytes()
        with self.assertRaisesRegex(ValueError, "未覆盖"):
            elite.install(self.game, self.pkg, self.backup)
        self.assertEqual(self.ini.read_bytes(), previous)
        self.assertEqual(manifest.read_bytes(), original)
