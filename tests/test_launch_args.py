"""内置和自定义 Frosty 启动选项测试。"""
import json
import os
import shutil
import sys
import unittest
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from gui import engine  # noqa: E402


def write_profile(game, name, mods, *, layout=True):
    patch = game / "ModData" / name / "Patch"
    patch.mkdir(parents=True, exist_ok=True)
    (patch.parent / "Data").mkdir(exist_ok=True)
    if layout:
        (patch / "layout.toc").write_bytes(b"layout")
    else:
        (patch / "layout.toc").unlink(missing_ok=True)
    (patch / "mods.json").write_text(json.dumps([{"name": m} for m in mods]), encoding="utf-8")


def main():
    root = Path(tempfile.mkdtemp(prefix="bf1bot-launch-"))
    try:
        game = root / "game"
        game.mkdir()
        # 关闭时恒为空参数
        assert engine.launch_args(game, frontline=False) == ""
        # 开启但方案缺失：给出可操作的报错
        status = engine.frontline_profile(game)
        assert not status["ready"] and "BF1Bot-Frontline" in status["reason"], status
        try:
            engine.launch_args(game, frontline=True)
        except engine.ConfigError as exc:
            assert "BF1-Verdun-Frontline.fbmod" in str(exc), str(exc)
            print("missing scheme rejected with guidance")
        else:
            raise AssertionError("missing scheme must raise")
        # 方案里有但不含出生点修正
        write_profile(game, "BF1Bot-Frontline", ["BF1 Bot Elite Deployment"])
        assert not engine.frontline_profile(game)["ready"]
        print("scheme without the spawn fix is not selected")
        # 正常方案
        write_profile(game, "BF1Bot-Frontline", [engine.FRONTLINE_MOD])
        status = engine.frontline_profile(game)
        assert status["ready"], status
        args = engine.launch_args(game, frontline=True)
        assert args == '-dataPath "ModData/BF1Bot-Frontline"', args
        print("ready scheme -> " + args)
        # 缺 layout.toc 不算就绪
        write_profile(game, "BF1Bot-Frontline", [engine.FRONTLINE_MOD], layout=False)
        assert not engine.frontline_profile(game)["ready"]
        print("missing layout.toc is not ready")
        # 已部署的精英开关关闭时，自动启动不选择资源。
        assert engine.elite_launch_args(game) == ""
        print("PASS launch options")
    finally:
        shutil.rmtree(root, ignore_errors=True)


class LaunchOptionsTests(unittest.TestCase):
    def test_six_class_order_versions_and_real_data_link(self):
        with tempfile.TemporaryDirectory() as folder:
            game = Path(folder)
            (game / "Data").mkdir()
            name = "Example-Six-Class"
            profile = game / "ModData" / name
            patch = profile / "Patch"
            patch.mkdir(parents=True)
            (patch / "layout.toc").write_bytes(b"layout")
            (patch / "initfs_win32").write_bytes(b"init")
            versions = ("0.5.21-6class", "1.0.1", "1.0.2", "1.0.3", "1.0.4", "1.0.5")
            names = [engine.SIX_CLASS_DEPLOY, "Example_Op6_Unified_EliteCompat", "Example_Op6_Verdun_Stage1",
                     "Example_StartScreen", "Example_Op6_Elite_Bridge", "Example_HeavyBomber_VisualLOD"]
            mods = [dict(name=engine.ELITE_AI_MOD if not i else "display", version=versions[i],
                         file_name=f"folder/{mod}.fbmod") for i, mod in enumerate(names)]
            manifest = patch / "mods.json"
            manifest.write_text(json.dumps(mods))
            key = "custom:" + name
            self.assertFalse(engine.launch_profile_status(game, key)["ready"])
            if os.name == "nt":
                import _winapi
                _winapi.CreateJunction(str(game / "Data"), str(profile / "Data"))
            else:
                (profile / "Data").symlink_to(game / "Data", target_is_directory=True)
            status = engine.launch_profile_status(game, key)
            self.assertTrue(status["ready"] and status["external_six_class"] and status["ai_elite_ready"])
            self.assertFalse(status["player_elite_ready"] or status["elite_both_ready"])
            self.assertEqual([m["name"] for m in status["mod_details"]], names)
            self.assertEqual([m["version"] for m in status["mod_details"]], list(versions))
            self.assertEqual(engine.launch_args(game, profile=key), f'-dataPath "ModData/{name}"')
            for hidden in (".rollback_321", ".tmp", "tmp-02", "backup_1"):
                write_profile(game, hidden, [engine.ELITE_AI_MOD])
                (game / "ModData" / hidden / "Patch/mods.json").write_text(
                    json.dumps([{"name": engine.ELITE_AI_MOD, "version": "1.2.0"}]))
            self.assertEqual(engine._find_elite_profile(game, [engine.ELITE_AI_MOD]), profile)
            self.assertEqual(engine.discover_custom_profiles(game), [(key, name)])
            for invalid in (mods[:-1], mods[::-1], mods[:5] + [mods[0]], [mods[0] | {"version": ""}] + mods[1:]):
                manifest.write_text(json.dumps(invalid))
                self.assertFalse(engine.launch_profile_status(game, key)["ready"])
                self.assertEqual(engine.discover_custom_profiles(game), [])
            manifest.write_text(json.dumps(mods))
            (patch / "initfs_win32").unlink()
            self.assertFalse(engine.launch_profile_status(game, key)["ready"])
    def test_frontline_and_original_resources(self):
        main()

    def test_custom_profile_key_validation(self):
        for name in ("Default", "真实 战场-2_1", "a" * 128):
            with self.subTest(name=name):
                key = "custom:" + name
                self.assertEqual(engine.custom_profile_name(key), name)
                self.assertTrue(engine.is_valid_launch_profile_key(key))
        for key in engine.LAUNCH_PROFILES:
            self.assertTrue(engine.is_valid_launch_profile_key(key))
            self.assertIsNone(engine.custom_profile_name(key))
        rejected = ("", " ", " .", " leading", "trailing ", "name.", ".", "..", "../escape", "a/b", "a\\b",
                    'a"b', "C:drive", "name:stream", "a" * 129, *(f"a{c}b" for c in '*?<>|\0\t\n\x1f\x7f\ud800'))
        for key in (None, [], {}, 1, "Default", *("custom:" + name for name in rejected)):
            with self.subTest(key=key):
                self.assertIsNone(engine.custom_profile_name(key))
                self.assertFalse(engine.is_valid_launch_profile_key(key))
                with self.assertRaisesRegex(engine.ConfigError, "未知的启动方案"):
                    engine.launch_selection(".", key)

    def test_discovers_direct_custom_profile_folders_in_case_insensitive_order(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "ModData"
            self.assertEqual(engine.discover_custom_profiles(tmp), [])
            root.mkdir()
            (root / "not a scheme").touch()
            for name in ("zebra", "真实 战场", "Default", "alpha Pack", ".hidden/Nested", engine.FRONTLINE_PROFILE.lower(),
                         engine.ELITE_AI_PROFILE.upper(), engine.ELITE_AI_FRONTLINE_PROFILE):
                (root / name).mkdir(parents=True)
            self.assertEqual(engine.discover_custom_profiles(tmp), [])
            for name in ("alpha Pack", "Default", "zebra", "真实 战场", ".rollback_recent", "Temp-234"):
                write_profile(Path(tmp), name, ["Example"])
            self.assertEqual(engine.discover_custom_profiles(tmp), [
                ("custom:" + name, name) for name in ("alpha Pack", "Default", "zebra", "真实 战场")
            ])


if __name__ == "__main__":
    unittest.main()
