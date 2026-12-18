import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest

from tests.navigation_fixture import navigation_pack


@unittest.skipUnless(os.name == "nt", "Windows release scripts")
class ReleaseOperationTests(unittest.TestCase):
    def setUp(self):
        self.workspace = tempfile.TemporaryDirectory(prefix="bf1-release-operations-")
        self.addCleanup(self.workspace.cleanup)
        root = Path(self.workspace.name)
        self.package = root / "private-package-fixture"
        self.game = root / "private-game-fixture"
        self.temp = root / "temp"
        self.local = root / "account" / "AppData" / "Local"
        self.logs = self.package / "bf1bot_logs"
        self.game.mkdir()
        self.temp.mkdir()
        (self.package / "scripts").mkdir(parents=True)
        source = Path(__file__).resolve().parents[1] / "release/scripts"
        for name in ("install", "uninstall", "check_update", "update_local", "operation_log"):
            shutil.copyfile(source / (name + ".ps1"), self.package / "scripts" / (name + ".ps1"))
        (self.package / "VERSION").write_text("0.4.2-beta.1\n", encoding="ascii")

    def prepare_identity_fixture(self, dll, host=b"", v04=b"fourth build"):
        # Only the synthetic package trusts these test bytes. No game process is started.
        from gui import compatibility as c
        gui = self.package / "gui"
        gui.mkdir()
        shutil.copyfile(Path(c.__file__), gui / "compatibility.py")
        header = Path(c.__file__).with_name("upstreams.h").read_text(encoding="ascii")
        for original, data in ((c.DLL_HASH[c.V03], dll), (c.HOST_HASH[c.V03], host),
                               (c.DLL_HASH[c.TEST4], v04), (c.DLL_HASH[c.TEST5], b"fifth build"),
                               (c.DLL_HASH[c.ALPHA], b"alpha build"), (c.HOST_HASH[c.ALPHA], b"alpha host"),
                               (c.LSX_HASH, b"lsx"), (c.HOST_HASH[c.V04], b"new host")):
            header = header.replace(original, hashlib.sha256(data).hexdigest())
        (gui / "upstreams.h").write_text(header, encoding="ascii")
        for name in ("install", "uninstall"):
            script = self.package / "scripts" / (name + ".ps1")
            source = script.read_text(encoding="utf-8-sig").replace(
                r'Join-Path $PackageRoot "gui\runtime\python.exe"', "'" + sys.executable + "'")
            # These fixtures use synthetic hosts only. Ignore an unrelated live game,
            # and emulate Windows installations without the Get-FileHash command.
            source = source.replace('Get-Process -Name "BF1OFFLINE","bf1_no_drm"',
                                    'Get-Process -Name "BF1BOT-fixture-host"')
            source = source.replace('$PackageRoot = Split-Path', """function Invoke-MissingHash { throw 'Get-FileHash unavailable' }
Set-Alias -Name Get-FileHash -Value Invoke-MissingHash
$PackageRoot = Split-Path""", 1)
            script.write_text(source, encoding="utf-8-sig")

    def run_script(self, name, code, *args, reply=None):
        ps = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
        result = subprocess.run([str(ps), "-NoProfile", *(["-NonInteractive"] if reply is None else []), "-ExecutionPolicy", "Bypass", "-File",
                                 str(self.package / "scripts" / (name + ".ps1")), *map(str, args)],
                                cwd=self.package, env=os.environ | {"TMP": str(self.temp), "TEMP": str(self.temp),
                                                                   "LOCALAPPDATA": str(self.local)},
                                stdin=subprocess.DEVNULL if reply is None else None, input=None if reply is None else reply + "\n",
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                encoding="utf-8", errors="replace", timeout=45)
        self.assertEqual(result.returncode, code, result.stdout)
        return result.stdout

    def prepare_package(self, proxy=b"synthetic proxy"):
        root = Path(__file__).resolve().parents[1]
        self.logs = self.local / "BF1BOT-AI-Patch/bf1bot_logs"
        self.prepare_identity_fixture(b"legacy")
        shutil.copyfile(root / "gui/release_version.py", self.package / "gui/release_version.py")
        shutil.copyfile(root / "release/scripts/update_release.py", self.package / "scripts/update_release.py")
        (self.package / "gui/runtime").mkdir()
        (self.package / "gui/runtime/python.exe").write_bytes(b"fixture only")
        (self.package / "gui/runtime/_ssl.pyd").write_bytes(b"fixture runtime dependency")
        (self.package / "files").mkdir()
        (self.package / "files/dinput8.dll").write_bytes(proxy)
        for name in ("bf1bot_patches.txt", "bf1bot_spot.ini", "bf1bot_tweaks.ini"):
            shutil.copyfile(root / "patches" / name, self.package / "files" / name)
        shutil.copytree(root / "patches/extensions", self.package / "files/extensions")
        hashes = {p.relative_to(self.package).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                  for p in self.package.rglob("*") if p.is_file()}
        manifest = dict(project="BF1BOT AI Patch", files=hashes, patch_count=113, default_patch_count=116)
        (self.package / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")

    def test_locked_runtime_does_not_label_other_files_corrupt(self):
        import _winapi
        before = self.prepare_test5_overlay(b"synthetic proxy")
        module = self.package / "gui/runtime/_ssl.pyd"
        lock = _winapi.CreateFile(str(module), _winapi.GENERIC_READ, 0, 0, _winapi.OPEN_EXISTING, 0, 0)
        try:
            output = self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game)
        finally:
            _winapi.CloseHandle(lock)
        self.assertIn("gui/runtime/_ssl.pyd", output)
        self.assertIn("文件被占用", output)
        self.assertIn("0x80070020", output)
        self.assertNotIn("SHA-256 与 manifest 不符", output)
        self.assertNotIn("读取或校验失败", output)
        self.assertEqual(self.records("install")[-1]["event"], "package_file_locked")
        self.assertEqual({p.name: p.read_bytes() for p in self.game.iterdir()}, before)

    def test_runtime_hash_mismatch_still_blocks_install(self):
        before = self.prepare_test5_overlay(b"synthetic proxy")
        module = self.package / "gui/runtime/_ssl.pyd"
        module.write_bytes(b"X" * module.stat().st_size)
        output = self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game)
        self.assertIn("gui/runtime/_ssl.pyd 校验失败", output)
        self.assertIn("SHA-256 与 manifest 不符", output)
        self.assertEqual(self.records("install")[-1]["event"], "package_integrity_failed")
        self.assertEqual({p.name: p.read_bytes() for p in self.game.iterdir()}, before)

    def test_install_and_restore_only_verified_legacy_pair(self):
        self.prepare_package()
        (self.game / "BF1OFFLINE.exe").touch()
        (self.game / "dinput8.dll").write_bytes(b"legacy")
        (self.game / "navigation.bf1pack").write_bytes(navigation_pack(3853))
        self.assertIn("3598", self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game))
        self.assertEqual((self.game / "dinput8.dll").read_bytes(), b"legacy")
        self.assertFalse((self.game / "bf1bot.dll").exists())
        (self.game / "navigation.bf1pack").write_bytes(navigation_pack(3598))
        self.run_script("install", 0, "-NonInteractive", "-GameDir", self.game)
        self.assertEqual((self.game / "bf1bot.dll").read_bytes(), b"legacy")
        self.assertEqual((self.game / "dinput8.dll").read_bytes(), b"synthetic proxy")
        self.assertIn("patches=116", (self.game / "bf1bot_patch_version.txt").read_text())
        snapshot, = self.game.glob("bf1bot_patch_backup_*/manifest.json")
        self.assertEqual(json.loads(snapshot.read_bytes())["identities"][0],
                         {"kind": "v0.3", "filename": "dinput8.dll", "sha256": hashlib.sha256(b"legacy").hexdigest()})
        self.run_script("uninstall", 0, "-NonInteractive", "-GameDir", self.game)
        self.assertEqual((self.game / "dinput8.dll").read_bytes(), b"legacy")

    def test_native_install_selects_game_but_keeps_both_originals(self):
        self.prepare_package()
        before = {"bf1bot.dll": b"legacy", "dinput8.dll": b"fourth build", "BF1OFFLINE.exe": b"",
                  "navigation.bf1pack": navigation_pack(3853),
                  "bf1bot_patch_version.txt": b"version=0.5.21\nversion_scheme=semver"}
        for filename, data in before.items():
            (self.game / filename).write_bytes(data)
        self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game)
        before["bf1_no_drm.exe"] = b"new host"
        (self.game / "bf1_no_drm.exe").write_bytes(before["bf1_no_drm.exe"])
        output = self.run_script("install", 0, "-NonInteractive", "-GameDir", self.game)
        self.assertIn("mixed_upstream", output)
        self.assertEqual({p.name: p.read_bytes() for p in self.game.iterdir()}, before)
        self.assertFalse((self.package / "gui/.gui_state.json").exists())
        state = json.loads((self.local / "BF1BOT-AI-Patch/gui/.gui_state.json").read_bytes())
        self.assertEqual(Path(state["game_dir"]), self.game)

    def prepare_test5_overlay(self, proxy, neighbor=b"legacy"):
        self.prepare_package(proxy)
        files = {"bf1_no_drm.exe": b"new host", "dinput8.dll": b"fifth build",
                 "2042LSX.dll": b"lsx", "navigation.bf1pack": navigation_pack(3897),
                 "BF1OFFLINE.exe": b"", "bf1bot.dll": neighbor,
                 "config.txt": b"[Bots]\r\nCount=51\r\n",
                 "bf1bot_patch_version.txt": b"version=0.5.21\nversion_scheme=semver",
                 "bf1bot_tweaks.ini": b"[rules]\nupstream_only=0\n"}
        for name, data in files.items():
            (self.game / name).write_bytes(data)
        return files

    def test_alpha_never_installs_old_proxy_and_preserves_previous_files(self):
        before = self.prepare_test5_overlay(b"synthetic proxy", b"fifth build")
        # Here the script invokes a stub. run_pack_tests --alpha-dir checks the real bundled GUI.
        from tools.pack_release import GUI_FILES
        root = Path(__file__).resolve().parents[1]
        manifest = json.loads((self.package / "manifest.json").read_bytes())
        for item in GUI_FILES:
            path = self.package / item
            if path.exists():
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            if item == "gui/server.py":
                path.write_text("import sys\nassert sys.argv[1:3] == ['--prepare-alpha-solo', '--game-dir']\n"
                                "print('solo preflight')\n", encoding="utf-8")
            else:
                shutil.copyfile(root / item, path)
            manifest["files"][item] = hashlib.sha256(path.read_bytes()).hexdigest()
        (self.package / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
        portable = self.package / "gui/.gui_state.json"
        portable.write_text('{"launch_profile":"custom:OtherPC","package_saved":true}', encoding="utf-8")
        host = self.game / "bf1_no_drm.exe"
        entry = self.game / "dinput8.dll"
        host.write_bytes(b"alpha host")
        entry.write_bytes(b"synthetic proxy")
        fake = self.game / "dinput8 (2).dll"
        fake.write_bytes(b"alpha build")
        for _ in range(2):
            msg = self.run_script("install", 0, "-NonInteractive", "-GameDir", self.game)
            self.assertIn("Alpha 单人优化与好友联机", msg)
            self.assertIn("solo preflight", msg)
            state = json.loads((self.local / "BF1BOT-AI-Patch/gui/.gui_state.json").read_bytes())
            self.assertEqual(state["launch_profile"], "none")
            self.assertEqual(Path(state["game_dir"]), self.game)
            self.assertNotIn("OtherPC", str(state))
            self.assertEqual(entry.read_bytes(), b"alpha build")
            self.assertFalse((self.game / "bf1bot.dll").exists())
        backup, = self.game.glob("bf1bot_before_alpha_*")
        self.assertEqual((backup / "dinput8.dll").read_bytes(), b"synthetic proxy")
        self.assertEqual((backup / "bf1bot.dll").read_bytes(), b"fifth build")
        self.assertEqual((self.game / "config.txt").read_bytes(), before["config.txt"])
        self.assertIn("v0.4-alpha", self.run_script("uninstall", 0, "-NonInteractive", "-GameDir", self.game))
        host.write_bytes(b"new host")
        self.assertIn("Alpha", self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game))
        self.assertEqual(entry.read_bytes(), b"alpha build")

    def test_test5_overlay_migrates_v03_and_preserves_user_settings(self):
        proxy = b"test5 AI start test5 AI controls v2 test5 loadout v3"
        old = self.prepare_test5_overlay(proxy)
        for _ in range(2):
            output = self.run_script("install", 0, "-NonInteractive", "-GameDir", self.game)
            self.assertIn("安装成功", output)
            self.assertNotIn("仅原生配置", output)
        backup, = self.game.glob("bf1bot_test5_backup_*/bf1bot.dll")
        self.assertEqual(backup.read_bytes(), old["bf1bot.dll"])
        self.assertEqual((self.game / "bf1bot.dll").read_bytes(), old["dinput8.dll"])
        self.assertEqual((self.game / "dinput8.dll").read_bytes(), proxy)
        for name, data in old.items():
            if name not in ("dinput8.dll", "bf1bot.dll"):
                self.assertEqual((self.game / name).read_bytes(), data)
        self.run_script("uninstall", 0, "-NonInteractive", "-GameDir", self.game)
        self.assertEqual((self.game / "dinput8.dll").read_bytes(), b"fifth build")
        self.assertEqual(backup.read_bytes(), b"legacy")

    def test_test5_overlay_rejects_unknown_neighbor(self):
        old = self.prepare_test5_overlay(b"test5 AI start test5 AI controls v2 test5 loadout v3", b"personal")
        output = self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game)
        self.assertIn("bf1bot.dll", output)
        self.assertEqual({p.name: p.read_bytes() for p in self.game.iterdir()}, old)

    def test_test5_overlay_restores_both_dlls_if_verification_fails(self):
        old = self.prepare_test5_overlay(b"missing test5 support")
        output = self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game)
        self.assertIn("配装入口校验失败", output)
        for name, data in old.items():
            self.assertEqual((self.game / name).read_bytes(), data)

    def test_test5_recovers_original_from_conflict_copy_and_rolls_back_failed_copy(self):
        old = self.prepare_test5_overlay(b"missing test5 support")
        entry, bot = self.game / "dinput8.dll", self.game / "bf1bot.dll"
        original = self.game / "dinput8 (1).dll"
        original.write_bytes(old["dinput8.dll"])
        entry.write_bytes(b"legacy")
        (self.game / "BF1OFFLINE.exe").unlink()
        output = self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game)
        self.assertIn("配装入口校验失败", output)
        self.assertEqual(entry.read_bytes(), b"legacy")
        self.assertEqual(bot.read_bytes(), b"legacy")
        self.assertEqual(original.read_bytes(), b"fifth build")
        self.assertFalse(list(self.game.glob("*.tmp")))

    def test_test5_old_entry_no_legacy_host_and_missing_entry(self):
        proxy = b"test5 AI start test5 AI controls v2 test5 loadout v3"
        old = self.prepare_test5_overlay(proxy)
        entry, bot = self.game / "dinput8.dll", self.game / "bf1bot.dll"
        (self.game / "BF1OFFLINE.exe").unlink()
        entry.write_bytes(b"legacy")
        folder = self.game / "BF1BOT_5161504_Pre-Alpha_v0.4_测试5"
        folder.mkdir()
        (folder / "dinput8.dll").write_bytes(old["dinput8.dll"])
        bad = self.game / "dinput8.dll.bak"
        bad.write_bytes(b"bad content")
        self.assertIn("所需 SHA-256", self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game,
                                                      "-Test5Original", bad))
        self.assertEqual(entry.read_bytes(), b"legacy")
        self.assertFalse(list(self.game.glob("bf1bot_test5_backup_*")))
        self.assertIn("安装成功", self.run_script("install", 0, "-NonInteractive", "-GameDir", self.game))
        backup, = self.game.glob("bf1bot_test5_backup_*")
        self.assertEqual((backup / "bf1bot.dll").read_bytes(), b"legacy")
        self.assertEqual((backup / "dinput8.dll").read_bytes(), b"legacy")
        entry.unlink()
        self.run_script("install", 0, "-NonInteractive", "-GameDir", self.game)
        self.assertEqual(entry.read_bytes(), proxy)
        self.assertEqual(bot.read_bytes(), b"fifth build")
        self.assertEqual((self.game / "config.txt").read_bytes(), old["config.txt"])

    def test_unknown_entry_requires_consent_and_preserves_it(self):
        proxy = b"test5 AI start test5 AI controls v2 test5 loadout v3"
        self.prepare_test5_overlay(proxy, b"fifth build")
        entry = self.game / "dinput8.dll"
        original = b"unrecognized"
        entry.write_bytes(original)
        result = self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game)
        self.assertIn(hashlib.sha256(original).hexdigest(), result)
        for reply, status in (("N", 1), ("Y", 0)):
            output = self.run_script("install", status, "-GameDir", self.game, reply=reply)
            if status:
                self.assertIn("已取消", output)
                self.assertEqual(entry.read_bytes(), original)
                self.assertFalse(list(self.game.glob("bf1bot_test5_backup_*")))
        self.assertEqual(entry.read_bytes(), proxy)
        backup, = self.game.glob("bf1bot_test5_backup_*/dinput8.dll")
        self.assertEqual(backup.read_bytes(), original)

    def test_autodetect_skips_stale_v03_before_test5(self):
        proxy = b"test5 AI start test5 AI controls v2 test5 loadout v3"
        self.prepare_package(proxy)
        (self.package / "BF1OFFLINE.exe").touch()
        (self.package / "dinput8.dll").write_bytes(b"legacy")
        target = self.package.parent
        for name, content in {"bf1_no_drm.exe": b"new host", "2042LSX.dll": b"lsx",
                              "navigation.bf1pack": navigation_pack(3897), "dinput8.dll": b"fifth build"}.items():
            (target / name).write_bytes(content)
        self.assertIn("安装成功", self.run_script("install", 0))
        self.assertEqual((target / "dinput8.dll").read_bytes(), proxy)
        self.assertEqual((self.package / "dinput8.dll").read_bytes(), b"legacy")

    def test_test5_double_click_never_requests_legacy_score(self):
        proxy = b"test5 AI start test5 AI controls v2 test5 loadout v3"
        self.prepare_package(proxy)
        # The installer discovers the parent of the extracted package. PowerShell's
        # host is noninteractive so any accidental Read-Host fails immediately.
        self.game = self.package.parent
        original = b"[Match]\r\nMode=Conquest0\r\n[Bots]\r\nCount=87\r\n"
        for name, data in {"bf1_no_drm.exe": b"new host", "dinput8.dll": b"fifth build",
                           "2042LSX.dll": b"lsx", "navigation.bf1pack": navigation_pack(3897),
                           "config.txt": original}.items():
            (self.game / name).write_bytes(data)
        for args in ((), (), ("-ConquestTargetScore", "99999"), ("-Elite",)):
            output = self.run_script("install", 0, *args)
            self.assertIn("安装成功", output)
            self.assertNotIn("回车保留", output)
            self.assertNotIn("[错误]", output)
            if "-ConquestTargetScore" in args:
                self.assertIn("99999", output)
                self.assertIn("未应用", output)
            self.assertEqual((self.game / "dinput8.dll").read_bytes(), proxy)
            self.assertEqual((self.game / "bf1bot.dll").read_bytes(), b"fifth build")
            self.assertEqual((self.game / "config.txt").read_bytes(), original)

    def test_test5_one_click_install_repeat_and_restore(self):
        proxy = b"test5 AI start test5 AI controls v2 test5 loadout v3"
        self.prepare_package(proxy)
        before = {"bf1_no_drm.exe": b"new host", "dinput8.dll": b"fifth build",
                  "2042LSX.dll": b"lsx", "navigation.bf1pack": navigation_pack(3897)}
        for filename, data in before.items():
            (self.game / filename).write_bytes(data)
        pack = self.game / "navigation.bf1pack"
        pack.write_bytes(navigation_pack(3853))
        self.assertIn("3897", self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game))
        pack.write_bytes(before[pack.name])
        for _ in range(2):
            self.assertIn("v0.4-test5", self.run_script("install", 0, "-NonInteractive", "-GameDir", self.game))
            self.assertEqual((self.game / "dinput8.dll").read_bytes(), proxy)
            self.assertEqual((self.game / "bf1bot.dll").read_bytes(), before["dinput8.dll"])
        self.assertIn("v0.4-test5", self.run_script("uninstall", 0, "-NonInteractive", "-GameDir", self.game))
        self.assertEqual({p.name: p.read_bytes() for p in self.game.iterdir() if p.is_file()}, before)
        self.assertEqual(next(self.game.glob("bf1bot_test5_backup_*/dinput8.dll")).read_bytes(), proxy)

    def records(self, operation, directory=None):
        path, = (directory or self.logs).glob(f"operation-{operation}-*.jsonl")
        self.assertRegex(path.name, rf"^operation-{operation}-[0-9a-f]{{32}}\.jsonl$")
        raw = path.read_text(encoding="utf-8")
        for private in (str(self.package.parent), self.package.name, self.game.name, "private-tag-value"):
            self.assertNotIn(private, raw)
        rows = [json.loads(line) for line in raw.splitlines()]
        for row in rows:
            self.assertEqual(row["operation"], operation)
            self.assertEqual(row["version"], "0.4.2-beta.1")
            self.assertRegex(row["package_id"], "^[a-f0-9]{16}$")
        self.assertEqual(rows[0]["event"], "started")
        return rows

    def test_four_script_failures_are_distinct_and_path_free(self):
        self.run_script("install", 1, "-NonInteractive", "-GameDir", self.game)
        self.run_script("uninstall", 1, "-NonInteractive", "-GameDir", self.game)
        self.run_script("check_update", 1, "-CheckOnly", "-Tag", "private-tag-value", "-GameDir", self.game)
        self.run_script("update_local", 1, "-DryRun", "-GameDir", self.game)
        target_id = hashlib.sha256(str(self.game).lower().encode()).hexdigest()[:16]
        for name, stage in (("install", "package_integrity_failed"), ("uninstall", "executable_missing"),
                            ("update_online", "runtime_missing"), ("update_local", "runtime_missing")):
            rows = self.records(name)
            self.assertEqual((rows[-1]["event"], rows[-1]["exit_code"]), (stage, 1))
            if name != "install":
                self.assertIn(target_id, [row.get("target_id") for row in rows])

    def test_probe_output_and_readonly_fallback(self):
        self.logs.write_text("log directory is unavailable", encoding="ascii")
        (self.package / "BF1OFFLINE.exe").touch()
        self.assertEqual(self.run_script("install", 0, "-DetectOnly").strip(), str(self.package))
        fallback = self.temp / "BF1BOT-OperationLogs"
        last = self.records("install", fallback)[-1]
        self.assertEqual((last["event"], last["exit_code"]), ("detect_found", 0))
        fallback.rename(self.temp / "saved-log")
        fallback.touch()
        self.assertIn("缺少随包 Python", self.run_script("update_local", 1, "-NonInteractive"))
        (self.package / "scripts/operation_log.ps1").write_bytes(b"")
        self.assertIn("缺少随包 Python", self.run_script("check_update", 1, "-NonInteractive"))
        (self.package / "scripts/operation_log.ps1").unlink()
        self.assertIn("缺少随包 Python", self.run_script("check_update", 1, "-NonInteractive"))

    def test_successful_uninstall_flushes_final_record(self):
        sample = bytearray(1_000_000)
        struct.pack_into("<H", sample, 0, 0x5A4D)
        struct.pack_into("<I", sample, 0x3C, 0x80)
        struct.pack_into("<IH", sample, 0x80, 0x4550, 0x8664)
        struct.pack_into("<HH", sample, 0x96, 0x2000, 0x20B)
        struct.pack_into("<I", sample, 0xD0, 0x1000000)
        (self.game / "bf1bot.dll").write_bytes(sample)
        (self.game / "BF1OFFLINE.exe").touch()
        self.prepare_identity_fixture(sample)
        self.run_script("uninstall", 0, "-NonInteractive", "-GameDir", self.game)
        rows = self.records("uninstall")
        self.assertIn("restoring_upstream", [row["event"] for row in rows])
        self.assertEqual((rows[-1]["event"], rows[-1]["exit_code"]), ("completed", 0))
        self.assertEqual((self.game / "dinput8.dll").read_bytes(), sample)

    def test_uninstall_keeps_native_entry_and_rejects_unknown_dll(self):
        self.prepare_identity_fixture(b"legacy")
        files = {"bf1bot.dll": b"legacy", "dinput8.dll": b"fourth build", "BF1OFFLINE.exe": b"",
                 "navigation.bf1pack": navigation_pack(3853),
                 "bf1_no_drm.exe": b"new host", "bf1bot_patch_version.txt": b"version=9.0.0"}
        for name, data in files.items():
            (self.game / name).write_bytes(data)
        self.assertIn("mixed_upstream", self.run_script("uninstall", 0, "-NonInteractive", "-GameDir", self.game))
        self.assertEqual({p.name: p.read_bytes() for p in self.game.iterdir()}, files)
        (self.game / "dinput8.dll").write_bytes(b"unknown")
        self.run_script("uninstall", 1, "-NonInteractive", "-GameDir", self.game)
        self.assertEqual((self.game / "dinput8.dll").read_bytes(), b"unknown")
