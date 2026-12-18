"""原版模组导入与首次纯净备份的测试（全部在临时目录里进行）。"""
import hashlib
import shutil
import sys
import tempfile
import zipfile
import unittest
from unittest.mock import patch
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from gui import compatibility, engine  # noqa: E402
from tests.navigation_fixture import navigation_pack  # noqa: E402


def build_game_dir(root):
    game = root / "game"
    game.mkdir()
    (game / "BF1OFFLINE.exe").write_bytes(b"MZ" + b"\0" * 128)
    (game / "dinput8.dll").write_bytes(b"MZ old dinput8 proxy attach patch summary:")
    (game / "bf1bot_tweaks.ini").write_bytes(b"[rules]\nban_medic=0\n")
    return game


def build_mod_zip(root, *, with_markers=True, traversal=False):
    zip_path = root / "BF1BOT_Pre-Alpha_v0.3.zip"
    with zipfile.ZipFile(zip_path, "w") as archive:
        archive.writestr("BF1BOT/bf1bot_patches.txt", "0x227800 | 00 00 00 00 | 00 00 BE 42 | x\n")
        archive.writestr("BF1BOT/config.txt", "bots=63\n")
        archive.writestr("BF1BOT/navigation.bf1pack", navigation_pack(3598))
        if with_markers:
            archive.writestr("BF1BOT/BF1OFFLINE.exe", b"MZ" + b"\0" * 128)
            archive.writestr("BF1BOT/2042LSX.dll", b"\0" * 1024)
            archive.writestr("BF1BOT/dinput8.dll", b"\0" * (engine.OFFLINE_MOD_MIN_BYTES + 16))
        if traversal:
            archive.writestr("BF1BOT/../escape.txt", b"nope")
    return zip_path


def main():
    root = Path(tempfile.mkdtemp(prefix="bf1bot-import-"))
    try:
        game = build_game_dir(root)
        good = build_mod_zip(root)
        result = engine.import_offline_mod(str(good), str(game))
        assert result["renamed"], result
        assert (game / "bf1bot.dll").stat().st_size >= engine.OFFLINE_MOD_MIN_BYTES
        assert (game / "dinput8.dll").read_bytes() == b"MZ old dinput8 proxy attach patch summary:", "the installed proxy must survive import"
        assert (game / "config.txt").is_file()
        assert (game / "bf1bot_patches.txt").is_file()
        print("import: %d files, module renamed" % len(result["files"]))

        vanilla = game / engine.VANILLA_DIR
        assert (vanilla / "manifest.json").is_file()
        assert (vanilla / "dinput8.dll").read_bytes() == b"MZ old dinput8 proxy attach patch summary:", "pristine copy must predate the import"
        assert (vanilla / "bf1bot_tweaks.ini").is_file()
        assert not (vanilla / "config.txt").exists(), "credential file must stay out of the snapshot"
        assert result["created_backup"]
        print("vanilla backup keeps the pre-import files")

        status = engine.vanilla_status(game)
        assert status["present"] and "dinput8.dll" in status["files"]
        second = engine.ensure_vanilla_backup(game)
        assert not second["created"], "a pristine snapshot is written once"
        print("snapshot is created once and reported")

        bad = build_mod_zip(root, with_markers=False)
        try:
            engine.import_offline_mod(str(bad), str(game))
        except engine.ConfigError as exc:
            print("rejected archive without markers:", str(exc)[:40])
        else:
            raise AssertionError("archive without markers must be rejected")

        evil = build_mod_zip(root, with_markers=True, traversal=True)
        try:
            engine.import_offline_mod(str(evil), str(game))
        except engine.ConfigError as exc:
            print("rejected traversal entry:", str(exc)[:40])
        else:
            raise AssertionError("path traversal must be rejected")
        print("PASS offline mod import")
    finally:
        shutil.rmtree(root, ignore_errors=True)


class OfflineModImportTests(unittest.TestCase):
    def setUp(self):
        for table, data in ((compatibility.DLL_HASH, bytes(engine.OFFLINE_MOD_MIN_BYTES + 16)),
                            (compatibility.HOST_HASH, b"MZ" + bytes(128))):
            mock = patch.dict(table, {engine.V03: hashlib.sha256(data).hexdigest()})
            mock.start()
            self.addCleanup(mock.stop)

    def test_upstream_import_and_pristine_snapshot(self):
        main()

    def test_native_four_file_archive_requires_both_hashes_and_never_redirects_dinput(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            game = root / "game"
            game.mkdir()
            archive = root / "upstream.zip"
            content = {"bf1_no_drm.exe": b"new exe", "dinput8.dll": b"native upstream",
                       "config.txt": b"[Match]\nMode=Rush0", "navigation.bf1pack": navigation_pack(3853)}
            def write(items):
                with zipfile.ZipFile(archive, "w") as z:
                    for name, value in items.items():
                        z.writestr("version/" + name, value)
            sha = lambda name: hashlib.sha256(content[name]).hexdigest()
            with (patch.dict(compatibility.DLL_HASH, {engine.TEST4: sha("dinput8.dll")}),
                  patch.dict(compatibility.HOST_HASH, {engine.V04: sha("bf1_no_drm.exe")})):
                for change in ({"dinput8.dll": b"unknown"}, {"bf1_no_drm.exe": b"wrong"},
                               {"navigation.bf1pack": navigation_pack(3598)},
                               {"navigation.bf1pack": navigation_pack(3853)[:-1]},
                               {"BF1OFFLINE.exe": b"old", "2042LSX.dll": b"extra"}, {"bf1.exe": b"retail"}):
                    write(content | change)
                    with self.assertRaises(engine.ConfigError):
                        engine.import_offline_mod(str(archive), game)
                    self.assertEqual(list(game.iterdir()), [])
                write(content)
                (game / "config.txt").write_bytes(b"[Player]\nName=Original")
                (game / "bf1bot.dll").write_bytes(bytes(engine.OFFLINE_MOD_MIN_BYTES + 16))
                result = engine.import_offline_mod(str(archive), game)
                self.assertFalse(result["renamed"])
                self.assertEqual((game / "config.txt").read_bytes(), b"[Player]\nName=Original")
                self.assertEqual(engine.resolve_compatibility(game)["state"], "mixed_upstream")
                self.assertEqual((game / "navigation.bf1pack").read_bytes(), content["navigation.bf1pack"])
                with self.assertRaises(engine.ConfigError):
                    engine.import_offline_mod(str(build_mod_zip(root)), game)
                self.assertEqual((game / "dinput8.dll").read_bytes(), content["dinput8.dll"])
                self.assertEqual(engine.identify_upstream(game / "bf1bot.dll")["kind"], engine.V03)

    def test_upgrade_test4_to_test5_preserves_settings_and_rejects_mixed_revisions(self):
        with tempfile.TemporaryDirectory() as folder:
            game = Path(folder) / "game"
            game.mkdir()
            zip_path = game.parent / "test5.zip"
            original = b"[Player]\r\nName=Local\r\nUnlockAll=0\r\n[Bots]\r\nCount=87\r\n"
            old = {"dinput8.dll": b"test4", "bf1_no_drm.exe": b"host", "config.txt": original,
                   "navigation.bf1pack": navigation_pack(3853)}
            for name, data in old.items():
                (game / name).write_bytes(data)
            content = old | {"dinput8.dll": b"test5", "2042LSX.dll": b"lsx",
                             "navigation.bf1pack": navigation_pack(3897), "config.txt": b"Name=Pack"}
            def deploy(files):
                with zipfile.ZipFile(zip_path, "w") as archive:
                    for name, data in files.items():
                        archive.writestr("test5/" + name, data)
                return engine.import_offline_mod(str(zip_path), game)
            sha = lambda b: hashlib.sha256(b).hexdigest()
            with (patch.dict(compatibility.DLL_HASH, {engine.TEST4: sha(b"test4"), engine.TEST5: sha(b"test5")}),
                  patch.dict(compatibility.HOST_HASH, {engine.V04: sha(b"host")}),
                  patch.object(compatibility, "LSX_HASH", sha(b"lsx"))):
                for invalid in (content | {"2042LSX.dll": b"bad"}, content | {"navigation.bf1pack": navigation_pack(3853)},
                                {k: v for k, v in content.items() if k != "2042LSX.dll"}):
                    with self.assertRaises(engine.ConfigError):
                        deploy(invalid)
                    self.assertEqual({p.name:p.read_bytes() for p in game.iterdir()}, old)
                result = deploy(content)
                self.assertEqual(result["upstream"], engine.TEST5)
                self.assertEqual(engine.resolve_compatibility(game)["mode"], "native")
                previous = Path(result["previous_build"])
                for name in ("dinput8.dll", "navigation.bf1pack", "config.txt"):
                    self.assertEqual((previous / name).read_bytes(), old[name])
                wanted = original + b"ManualGroundRoute=1\r\n[Network]\r\nEnable60Hz=0\r\n"
                self.assertEqual((game / "config.txt").read_bytes(), wanted)
                self.assertIsNone(deploy(content)["previous_build"])
                self.assertEqual((game / "config.txt").read_bytes(), wanted)
                with self.assertRaises(engine.ConfigError):
                    deploy(old)
                self.assertEqual((game / "dinput8.dll").read_bytes(), b"test5")

    def test_root_archive_preserves_live_settings_and_allows_repeat_import(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            game = build_game_dir(root)
            wrapped = build_mod_zip(root)
            archive = root / "flat.zip"
            with zipfile.ZipFile(wrapped) as original, zipfile.ZipFile(archive, "w") as flat:
                for info in original.infolist():
                    flat.writestr(info.filename.split("/", 1)[1], original.read(info))
            config = game / "config.txt"
            config.write_bytes(b"[Player]\r\nexisting-setting=42\r\n")
            wanted = config.read_bytes()
            first = engine.import_offline_mod(str(archive), game)
            self.assertIn("config.txt", first["preserved"])
            self.assertEqual(config.read_bytes(), wanted)
            self.assertFalse((game / engine.VANILLA_DIR / "config.txt").exists())
            (game / engine.PROXY_FILE).write_bytes((game / "bf1bot.dll").read_bytes())
            again = engine.import_offline_mod(str(archive), game)
            self.assertFalse(again["created_backup"])
            self.assertFalse((game / engine.PROXY_FILE).exists())
            self.assertEqual(config.read_bytes(), wanted)

    def test_failed_install_restores_the_files_already_replaced(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            game = build_game_dir(root)
            archive = build_mod_zip(root)
            before = {p.name: p.read_bytes() for p in game.iterdir()}
            replace = engine.os.replace
            failed = False

            def fail_once(src, dest):
                nonlocal failed
                if not failed and dest == game / "2042LSX.dll":
                    failed = True
                    raise PermissionError("file in use")
                return replace(src, dest)

            with patch.object(engine.os, "replace", side_effect=fail_once):
                with self.assertRaisesRegex(engine.ConfigError, "已还原"):
                    engine.import_offline_mod(str(archive), game)
            self.assertTrue(failed)
            self.assertEqual({p.name: p.read_bytes() for p in game.iterdir() if p.is_file()}, before)
            engine.import_offline_mod(str(archive), game)
            self.assertTrue((game / "bf1bot.dll").is_file())


if __name__ == "__main__":
    unittest.main()
