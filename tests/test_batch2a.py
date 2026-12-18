import tempfile
import unittest
from pathlib import Path

from gui import engine


class Batch2AConfig(unittest.TestCase):
    def test_combat_capture_is_local_and_survives_a_gui_save(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            engine.deploy_to_game_dir({}, root)
            path = root / engine.TWEAK_FILE
            off = path.read_bytes()
            self.assertIn(b"observe_combat=0", off)
            armed = off.replace(b"observe_combat=0", b"observe_combat=1 ; one match")
            path.write_bytes(armed)
            config = engine.load_game_config(root)["config"]
            self.assertEqual(config["diagnostics"], {"observe_combat": True})
            self.assertIn("observe_combat=1", engine.update_tweaks("", config))
            engine.deploy_to_game_dir({"modules": {"support": {"repair_bots_per_team": 0}}}, root)
            self.assertIn(b"observe_combat=1 ; one match", path.read_bytes())

    def test_combat_settings_round_trip_without_adding_patch_rows(self):
        source = {"modules": {"grenades": {"ai_targets": False, "tactical_smoke": True},
                              "support": {"repair_bots_per_team": 6},
                              "mortar_nerf": {"aim_accuracy_pct": 0}}}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            engine.deploy_to_game_dir(source, root)
            ini = (root / engine.TWEAK_FILE).read_text(encoding="utf-8-sig")
            for setting in ("ai_targets=0", "tactical_smoke=1", "repair_bots_per_team=6", "aim_accuracy_pct=0"):
                self.assertIn(setting, ini)
            self.assertEqual(engine.load_game_config(root)["config"]["modules"],
                             engine.normalize_config(source)["modules"])
            rows = (root / "bf1bot_patches.txt").read_text(encoding="utf-8-sig")
            self.assertEqual(sum(line.startswith("0x") for line in rows.splitlines()), 116)
        for n in (-1, 7):
            self.assertFalse(engine.preview_config({"modules": {"support": {"repair_bots_per_team": n}}})["valid"])

    def test_legacy_config_defaults_and_disabled_modules(self):
        config = engine.normalize_config({"modules": {"support": {"enabled": False},
                                                      "grenades": {"enabled": False}}})
        self.assertEqual(config["modules"]["support"]["repair_bots_per_team"], 2)
        self.assertTrue(config["modules"]["grenades"]["ai_targets"])
        self.assertTrue(config["modules"]["grenades"]["tactical_smoke"])
        with tempfile.TemporaryDirectory() as tmp:
            engine.deploy_to_game_dir(config, Path(tmp))
            loaded = engine.load_game_config(Path(tmp))["config"]
            for name in ("support", "grenades"):
                self.assertEqual(loaded["modules"][name], config["modules"][name])
