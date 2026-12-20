"""Exercise the actual release ZIP against isolated fake game directories on Windows."""
import argparse
import hashlib
import json
import os
import re
import shutil
import stat
import struct
import subprocess
import time
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.request import Request, urlopen
from zipfile import ZipFile
from pack_release import (CONQUEST_PLUGIN, DEV_TOOLS, ELITE_PLUGIN, ELITE_PREPARE, ELITE_PREPARE_SCRIPTS, EQUIPMENT_CATALOG, EXTENSION_FILES,
                          GAME_LAUNCHER, GUI_LAUNCHER, GUI_RUNTIME_VERSION, LOCAL_UPDATE, MAX_PAYLOAD_SIZE, MOD_TITLES, ONLINE_UPDATE, PROXY,
                          VERDUN_MOD, verify_archive, verify_binary_versions, verify_pair, verify_verdun)

from gui.compatibility import ALPHA5, ALPHAS, ALPHA_SOLO_BACKUPS, identify_upstream
from tests.navigation_fixture import navigation_pack

INSTALL = "一键安装.bat"
UNINSTALL = "一键卸载还原.bat"
FILES = "dinput8.dll", "bf1bot_patches.txt", "bf1bot_spot.ini", "bf1bot_tweaks.ini"
ORIGINAL = bytearray(7_498_780)
struct.pack_into("<H", ORIGINAL, 0, 0x5A4D)
struct.pack_into("<I", ORIGINAL, 0x3C, 0x80)
struct.pack_into("<IH", ORIGINAL, 0x80, 0x4550, 0x8664)
struct.pack_into("<HH", ORIGINAL, 0x96, 0x2000, 0x20B)
struct.pack_into("<I", ORIGINAL, 0xD0, 0x7100000)
ORIGINAL = bytes(ORIGINAL)
PS = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"


def run(args, cwd, code, message, *, temp=None):
    env = os.environ | {"PATH": str(Path(os.environ["SystemRoot"]) / "System32")}
    if temp is not None:
        env.update(TEMP=str(temp), TMP=str(temp))
    p = subprocess.run(args, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       timeout=90 if temp is not None else 35, text=True, encoding="utf-8", errors="replace")
    assert p.returncode == code and message in p.stdout, p.stdout


def bat(package, name, code, message, *args, temp=None):
    run([os.environ["COMSPEC"], "/d", "/c", str(Path(name)), "-NonInteractive", *args],
        package, code, message, temp=temp)


def check_log_collector(package, game, scratch):
    reports = game / "reports"
    reports.mkdir()
    (reports / "startup_91234.log").write_text("bootstrap.child_pid=91235\n", encoding="utf-8")
    (reports / "runtime_91235.log").write_text("session loaded map\n", encoding="utf-8")
    (game / "bf1bot_patch.log").write_text("patch summary: ok=116\n", encoding="utf-8")
    if not (game / "config.txt").exists():
        (game / "config.txt").write_text("private config fixture", encoding="utf-8")
    temp = scratch / "isolated temp"
    temp.mkdir()
    (temp / "BF1BOT-91235-patch.log").write_text("fallback patch report\n", encoding="utf-8")
    output = scratch / "用户反馈 ZIP"
    # The installer's saved game directory and bundled Python are the double-click defaults.
    run([os.environ["COMSPEC"], "/d", "/c", "一键打包日志.bat", "--output-dir", str(output)],
        package, 0, ".zip", temp=temp)
    bundle, = output.glob("BF1BOT-logs-*.zip")
    with ZipFile(bundle) as archive:
        assert archive.testzip() is None
        names = {Path(name).name.lower() for name in archive.namelist()}
        assert {"startup_91234.log", "runtime_91235.log", "bf1bot_patch.log", "bf1bot-91235-patch.log"} <= names, names
        assert "config.txt" not in names
        assert any(name.startswith("operation-install-") for name in names), names
        assert json.loads(archive.read("index.json"))["mode"] == "full"
    run([os.environ["COMSPEC"], "/d", "/c", "一键打包日志.bat", "--compact"], package, 0, ".zip", temp=temp)
    assert not list(package.glob("BF1BOT-logs-*.zip"))
    exported, = (Path(os.environ["LOCALAPPDATA"]) / "BF1BOT-AI-Patch/exports").glob("BF1BOT-logs-*.zip")
    with ZipFile(exported) as archive:
        assert json.loads(archive.read("index.json"))["mode"] == "compact"
    print("PASS 一键打包日志使用本机安装目录，默认 ZIP 与可转发的程序目录分开")


def check_portable_gui(package, manifest, game_dir, extensions, *, test5=False, alpha=False):
    system32 = Path(os.environ["SystemRoot"]) / "System32"
    env = os.environ | {"PATH": str(system32), "BF1BOT_LOG_DIR": str(package.parent / "gui-logs")}
    if alpha:
        env.pop("BF1BOT_LOG_DIR")
    log = package.parent / "gui-start.txt"
    with log.open("wb") as output, subprocess.Popen(
        [os.environ["COMSPEC"], "/d", "/c", "launch_gui.bat --port 0 --no-browser"],
        cwd=package / "gui", env=env, stdin=subprocess.DEVNULL, stdout=output, stderr=subprocess.STDOUT,
    ) as proc:
        try:
            timeout = time.monotonic() + 25
            while time.monotonic() < timeout:
                recorded = log.read_bytes()
                ready = re.search(rb"http://127\.0\.0\.1:[0-9]+/", recorded)
                if ready:
                    url = ready.group().decode("ascii")
                    with urlopen(url + "api/schema", timeout=5) as response:
                        schema = json.load(response)
                        assert schema["baseline_rows"] == manifest["patch_count"]
                        assert schema["default_patch_count"] == manifest["default_patch_count"]
                        assert schema["release"] == manifest["tag"]
                        if DEV_TOOLS[ONLINE_UPDATE] in manifest["files"]:
                            assert schema["updates_in_tools"]
                        for key in ("config_schema", "patch_baseline", "upstream_compatibility"):
                            assert schema[key] == manifest[key], key
                        for key in ("version", "channel", "git_commit", "revision", "dirty", "windows_version"):
                            assert schema["build"][key] == manifest[key], key
                        available = {entry["id"]: entry["patch_count"] for entry in schema["weapon_extensions"]
                                     if entry["status"] == "available"}
                        assert available == {ext["id"]: len(ext["patches"]) for ext in extensions}, available
                    with urlopen(url + "api/equipment", timeout=5) as response:
                        catalog = json.load(response)
                        assert catalog == json.loads((package / EQUIPMENT_CATALOG).read_bytes())
                        assert set(catalog["classes"]) == {"assault", "medic", "support", "scout"}
                    with urlopen(url + "api/state", timeout=5) as response:
                        state = json.load(response)
                        assert state["config_dir"] == "files" and state["config_source"] == "game", state
                        assert Path(state["game_dir"]) == game_dir and state["load_error"] is None, state
                        if alpha:
                            assert state["compatibility"]["upstream"] == alpha
                            assert state["capabilities"]["UseDedicatedServer"]["available"] == (alpha == ALPHA5)
                            if alpha == ALPHA5:
                                assert state["config"]["mod_config"]["UseDedicatedServer"] is True
                                assert state["solo_config"]["mod_config"]["UseDedicatedServer"] is False
                                assert state["capabilities"]["ElitePlayers"]["available"]
                                assert state["solo_config"]["mod_config"]["ElitePlayers"] is True
                                assert state["server_config"]["mod_config"]["ElitePlayers"] is True
                            assert state["config"]["mod_config"]["bots"] == 0
                            cfg = state["solo_config"]
                            mod = cfg["mod_config"]
                            assert mod["bots"] == 63 and mod["EliteBots"] is True
                            assert mod["SupportRadius"] is None and mod["AimErrorPercent"] is None
                            legacy_controls = ("TeamSupport", "SupportRadius", "HealBelow", "OpsCrowding")
                            if alpha == ALPHA5:
                                for key in legacy_controls:
                                    assert not state["capabilities"][key]["available"], key
                            for key in ("test5_ai", "test5_diy", "test5_rules", "test5_loadout", "test5_priority",
                                        "EliteBots", "SeatPriority", "TeamPriority", "HorseAimPercent", "CavalryLagMs",
                                        "banned_weapons", "banned_gadgets", "CavalryFocusLimit", "SimulationCores",
                                        "player_damage_taken_percent", "player_damage_dealt_percent", "AimErrorBoost",
                                        *(() if alpha == ALPHA5 else legacy_controls)):
                                cap = state["capabilities"][key]
                                assert cap["available"] and cap["isolated"] and cap["solo_only"] == (alpha != ALPHA5), key
                            with urlopen(url + "api/launch-options", timeout=5) as handle:
                                opts = json.load(handle)
                                assert opts["profile_key"] == "none" and opts["profile"]["ready"]
                                assert not opts["profile"]["data_path"] and not opts["custom_profiles"]
                            with urlopen(url + "api/presets", timeout=5) as handle:
                                assert all(item["builtin"] for item in json.load(handle)["presets"])
                            edits = dict(EliteBots=True, ElitePerTeam=2, EliteCooldown=65, EliteMask=35,
                                         HorseAimPercent=57, CavalryLagMs=225,
                                         AimErrorPercent=155, TeamPriority=True, SeatPriority=True,
                                         banned_weapons="BrowningM1917", CavalryFocusLimit=2,
                                         banned_gadgets="U_TripWireBomb,U_TripWireGas,U_TripWireBurn",
                                         player_damage_dealt_percent=130, player_damage_taken_percent=80)
                            if alpha != ALPHA5:
                                edits.update(TeamSupport=True, SupportRadius=22.5, HealBelow=86)
                            mod.update(edits)
                            def submit(route, **data):
                                request = Request(url + "api/" + route, data=json.dumps(data).encode(),
                                                  headers={"Content-Type": "application/json"})
                                with urlopen(request, timeout=10) as handle:
                                    return json.load(handle)
                            if alpha == ALPHA5:
                                assert state["capabilities"]["server_ai"]["available"]
                                server = state["server_config"]
                                assert server["mod_config"]["UseDedicatedServer"] is True
                                server["mod_config"].update(edits, bots=87, ElitePlayers=False)
                                submit("game-dir/deploy", game_dir=str(game_dir), config=server, headless=True, alpha_server=True)
                                with urlopen(url + "api/state", timeout=5) as handle:
                                    after = json.load(handle)
                                deployed = after["server_config"]["mod_config"]
                                assert deployed["bots"] == 87 and all(deployed[k] == v for k, v in edits.items())
                                assert deployed["ElitePlayers"] is False
                                assert after["solo_config"]["mod_config"]["ElitePlayers"] is True
                                assert after["solo_config"]["mod_config"]["bots"] == 63
                                assert after["config"]["mod_config"]["bots"] == 0
                            submit("presets", name="private-test", description="local only", config=cfg)
                            submit("game-dir/deploy", game_dir=str(game_dir), config=cfg, alpha_solo=True)
                            with urlopen(url + "api/state", timeout=5) as handle:
                                saved = json.load(handle)["solo_config"]["mod_config"]
                                assert all(saved[k] == v for k, v in edits.items()), edits
                        elif test5:
                            compat = state["compatibility"]
                            assert compat["state"] == "ready" and compat["upstream"] == "v0.4-test5", compat
                            assert compat["host"] == "bf1_no_drm.exe"
                            for feature in ("deploy_and_launch", "test5_ai", "test5_loadout", "test5_priority", "test5_rules"):
                                assert state["capabilities"][feature]["available"], feature
                        else:
                            selected = {key for key, value in state["config"]["weapon_extensions"].items() if value}
                            assert selected == {ext["id"] for ext in extensions if ext["default"]}, selected
                    with urlopen(url + "api/app-logs?event=server_start", timeout=5) as response:
                        events = json.load(response)["events"]
                    assert any(row.get("python_version") == GUI_RUNTIME_VERSION for row in events), events
                    return
                if proc.poll() is not None:
                    break
                time.sleep(0.1)
            raise AssertionError(log.read_text("utf-8", errors="replace"))
        finally:
            if proc.poll() is None:
                subprocess.run([str(system32 / "taskkill.exe"), "/PID", str(proc.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)


def check_local_update(package, manifest, zip_path, game, *, alpha):
    """Run the previous client against the unmodified ZIP, including the real installer."""
    root = package.parent
    scratch = root / "updater temp"
    scratch.mkdir()
    bat(package, ONLINE_UPDATE, 1, "-ForceMirror", "-CheckOnly", "-ForceMirror", "-NoMirror", temp=scratch)
    local_args = ("-ZipPath", str(zip_path), "-GameDir", str(game))
    if manifest["development"]:
        bat(package, LOCAL_UPDATE, 1, "官方发行附件", *local_args, "-DryRun", temp=scratch)
        return
    bat(package, LOCAL_UPDATE, 1, "未高于当前版本", *local_args, "-DryRun", temp=scratch)
    previous = "0.0.0-alpha.1"
    if manifest["version"].split("+", 1)[0] == previous:
        return
    client = root / "previous client"
    for name in (LOCAL_UPDATE, "scripts/update_local.ps1", "scripts/update_release.py", "scripts/operation_log.ps1",
                 "gui/release_version.py", "gui/compatibility.py", "gui/upstreams.h"):
        target = client / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(package / name, target)
    shutil.copytree(package / "gui/runtime", client / "gui/runtime")
    (client / "VERSION").write_text(previous + "\n", encoding="ascii")
    before = (game / "dinput8.dll").read_bytes()
    marker = game / "bf1bot_patch_version.txt"
    legacy_marker = b"version=3.6.14\npatches=113\n"
    marker.write_bytes(legacy_marker)
    bat(client, LOCAL_UPDATE, 0, manifest["tag"], *local_args, "-DryRun", temp=scratch)
    assert marker.read_bytes() == legacy_marker and (game / "dinput8.dll").read_bytes() == before
    assert not (game / "bf1bot.dll").exists() and not (game / "BF1BOT_Alpha_Solo").exists()
    if alpha:
        bat(client, LOCAL_UPDATE, 0, "更新成功", *local_args, temp=scratch)
        solo = game / "BF1BOT_Alpha_Solo"
        assert (solo / "dinput8.dll").read_bytes() == (package / PROXY).read_bytes()
        assert (solo / "bf1bot.dll").read_bytes() == before
        state = Path(os.environ["LOCALAPPDATA"]) / "BF1BOT-AI-Patch/gui/.gui_state.json"
        saved = json.loads(state.read_text("utf-8-sig"))
        assert Path(saved["game_dir"]) == game and saved["config_source"] == "game", saved
    else:
        bat(client, LOCAL_UPDATE, 1, "dinput8.dll 无法识别", *local_args, temp=scratch)
        assert marker.read_bytes() == legacy_marker and not (game / "bf1bot.dll").exists()
    assert (game / "dinput8.dll").read_bytes() == before
    staged, = [path for path in root.iterdir() if path.is_dir() and path.name.startswith(zip_path.stem + "-")]
    assert not (staged / "gui/.gui_state.json").exists()
    assert not any(scratch.rglob("gui/.gui_state.json"))
    print("PASS 原始 ZIP 本地更新、版本选择与安装校验", "Alpha" if alpha else "未知文件保护")


def check_alpha(package, manifest, extensions, upstream, previous_proxy, zip_path):
    """Install from an unedited MSK Alpha directory without a game client or Frosty."""
    alpha = identify_upstream(upstream / "dinput8.dll")["kind"]
    assert alpha in ALPHAS, alpha
    game = package.parent / "仅 Alpha (原始配置)"
    game.mkdir()
    for name in ("bf1_no_drm.exe", "2042LSX.dll", "dinput8.dll", "config.txt", "navigation.bf1pack"):
        shutil.copyfile(upstream / name, game / name)
    original = (game / "config.txt").read_bytes()
    entry = (game / "dinput8.dll").read_bytes()
    solo = game / "BF1BOT_Alpha_Solo"
    local = Path(os.environ["LOCALAPPDATA"]) / "BF1BOT-AI-Patch"
    def install():
        bat(package, INSTALL, 0, "Alpha 单人优化已部署", "-GameDir", str(game))
        assert (game / "config.txt").read_bytes() == original and (game / "dinput8.dll").read_bytes() == entry
        assert (solo / "bf1bot.dll").read_bytes() == entry
        assert (solo / "dinput8.dll").read_bytes() == (package / PROXY).read_bytes()
        if alpha == ALPHA5:
            server = game / "BF1BOT_Alpha_Server"
            assert (server / "dinput8.dll").read_bytes() == (package / PROXY).read_bytes()
            assert (server / "bf1bot.dll").read_bytes() == entry
            assert (server / "navigation.bf1pack").samefile(game / "navigation.bf1pack")
            assert b"UseDedicatedServer=1" in (server / "config.txt").read_bytes()
        assert not (game / "ModData").exists() and not (solo / "ModData").exists()
        assert not (package / "gui/.gui_state.json").exists()
        assert json.loads((local / "gui/.gui_state.json").read_bytes())["launch_profile"] == "none"
    install()
    check_portable_gui(package, manifest, game, extensions, alpha=alpha)
    cfg = (solo / "config.txt").read_bytes()
    assert b"EliteBots=1" in cfg and b"ElitePerTeam=2" in cfg
    assert (b"SupportRadius=22.5" in cfg) == (alpha != ALPHA5)
    if alpha == ALPHA5:
        server_cfg = game / "BF1BOT_Alpha_Server/config.txt"
        previous = server_cfg.read_bytes()
        assert b"Count=87" in previous
        assert b"ElitePlayers=1" in cfg and b"ElitePlayers=0" in previous
        for data in (cfg, previous):
            assert b"EliteBots=1" in data and b"ElitePerTeam=2" in data
            assert b"EliteCooldown=65" in data and b"EliteMask=35" in data
            assert b"SupportRadius=" not in data and b"TeamSupport=" not in data
            assert b"banned_gadgets=U_TripWireBomb,U_TripWireGas,U_TripWireBurn" in data
            assert b"CavalryLagMs=225" in data and b"player_damage_dealt_percent=130" in data
    assert list((local / "gui/presets/user").glob("*.json"))
    assert not (package / "gui/presets/user").exists() and not (package / "bf1bot_logs").exists()
    # A v0.3 flag used to leak into the single-player copy and disable the entire mod.
    legacy = b"[rules]\r\nupstream_only=1\r\n[example]\r\nother=7\r\n"
    for target in (game, solo):
        (target / "bf1bot_tweaks.ini").write_bytes(legacy)
    if previous_proxy is not None:
        backup_name = ALPHA_SOLO_BACKUPS[hashlib.sha256(previous_proxy.read_bytes()).hexdigest()]
        shutil.copyfile(previous_proxy, solo / "dinput8.dll")
    install()
    if previous_proxy is not None:
        assert (solo / backup_name).read_bytes() == previous_proxy.read_bytes()
        print("PASS 已知旧版优化组件升级与备份")
    assert (solo / "config.txt").read_bytes() == cfg
    assert (game / "bf1bot_tweaks.ini").read_bytes() == legacy
    assert (solo / "bf1bot_tweaks.ini").read_bytes() == legacy.replace(b"only=1", b"only=0")
    assert any(p.read_bytes() == legacy for p in (solo / ".bf1bot_gui_backups").glob("*/bf1bot_tweaks.ini"))
    # Recover a missing entry from a verified original, including v0.5 DLLs over 16 MiB.
    (game / "dinput8.dll").rename(game / "dinput8.dll.bak")
    install()
    assert (solo / "config.txt").read_bytes() == cfg
    if alpha == ALPHA5:
        assert server_cfg.read_bytes() == previous
        print("PASS v0.5 dedicated AI deployment and configuration isolation")
    check_log_collector(package, game, package.parent)
    bat(package, UNINSTALL, 0, "原生入口", "-GameDir", str(game))
    assert (game / "dinput8.dll").read_bytes() == entry
    assert (solo / "config.txt").read_bytes() == cfg
    if alpha == ALPHA5:
        assert server_cfg.read_bytes() == previous
    print("PASS Alpha 卸载还原保留原版入口和各模式设置")
    # Old caches and a stray source tree in a forwarded folder must not become another user's data.
    (package / "patches").mkdir()
    shutil.copytree(local / "gui/presets/user", package / "gui/presets/user")
    stale = package / "gui/.gui_state.json"
    stale.write_text(json.dumps({"game_dir":str(game), "launch_profile":"custom:foreign-layout"}), "utf-8")
    other = package.parent / "另一位玩家"
    other.mkdir()
    for name in ("bf1_no_drm.exe", "2042LSX.dll", "dinput8.dll", "navigation.bf1pack"):
        os.link(game / name, other / name)
    (other / "config.txt").write_bytes(original)
    os.environ["LOCALAPPDATA"] = str(package.parent / "另一账户" / "AppData/Local")
    if not manifest["development"] and manifest["version"].split("+", 1)[0] != "0.0.0-alpha.1":
        check_local_update(package, manifest, zip_path, other, alpha=True)
    else:
        bat(package, INSTALL, 0, "Alpha 单人优化已部署", "-GameDir", str(other))
    assert (other / "config.txt").read_bytes() == original
    check_portable_gui(package, manifest, other, extensions, alpha=alpha)
    assert json.loads(stale.read_bytes())["launch_profile"] == "custom:foreign-layout"
    assert (solo / "config.txt").read_bytes() == cfg
    print("PASS Alpha 原包无 Frosty，单人优化、精英兵、禁用清单、骑兵、用户隔离、重复安装与联机原件保留")


def check_test5(package, manifest, extensions, upstream, old_dll, old_proxy):
    """Exercise the unmodified package against private copies of verified MSK files."""
    game = package.parent / "测试5 升级 (独立目录)"
    game.mkdir()
    for name in ("bf1_no_drm.exe", "2042LSX.dll", "dinput8.dll", "config.txt", "navigation.bf1pack"):
        shutil.copyfile(upstream / name, game / name)
    original = (game / "dinput8.dll").read_bytes()
    config = (game / "config.txt").read_bytes()
    proxy = (package / PROXY).read_bytes()
    neighbor = game / "bf1bot.dll"
    entry = game / "dinput8.dll"

    def install():
        bat(package, INSTALL, 0, "安装成功", "-GameDir", str(game))
        assert entry.read_bytes() == proxy and neighbor.read_bytes() == original
        assert (game / "config.txt").read_bytes() == config

    def restore():
        bat(package, UNINSTALL, 0, "已恢复 v0.4-test5", "-GameDir", str(game))
        assert entry.read_bytes() == original and not neighbor.exists()

    install()
    install()
    restore()
    print("PASS 测试5 原包安装、重复安装、还原")
    if old_dll:
        old = old_dll.read_bytes()
        neighbor.write_bytes(old)
        marker = game / "bf1bot_patch_version.txt"
        marker.write_bytes(b"version=0.5.21\nversion_scheme=semver\npatches=116\n")
        tweaks = game / "bf1bot_tweaks.ini"
        custom = b"[rules]\nupstream_only=0\nshotgun_reaction_ms=310\n"
        tweaks.write_bytes(custom)
        (game / "BF1OFFLINE.exe").touch()
        install()
        install()
        backup, = game.glob("bf1bot_test5_backup_*/bf1bot.dll")
        assert backup.read_bytes() == old and tweaks.read_bytes() == custom
        print("PASS 测试5 覆盖 v0.3 后迁移、备份和配置保留")
    else:
        install()
    check_portable_gui(package, manifest, game, extensions, test5=True)
    restore()
    if old_dll:
        assert backup.read_bytes() == old
    if old_proxy:
        # A user may skip duplicates while extracting MSK, keeping both 0.5.21 and 0.3.
        legacy_proxy = old_proxy.read_bytes()
        (game / "BF1OFFLINE.exe").unlink()
        entry.write_bytes(legacy_proxy)
        neighbor.write_bytes(old)
        (game / "dinput8 (1).dll").write_bytes(original)
        install()
        snapshot, = [f for f in game.glob("bf1bot_test5_backup_*/bf1bot.dll") if f != backup]
        assert snapshot.read_bytes() == old
        assert snapshot.with_name("dinput8.dll").read_bytes() == legacy_proxy
        assert tweaks.read_bytes() == custom
        restore()
        neighbor.write_bytes(original)
        entry.write_bytes(legacy_proxy)
        install()
        restore()
        print("PASS V0.5.21 双旧文件、保留重复副本和已安装测试5 原件的迁移")
    entry.write_bytes(b"unknown input library")
    neighbor.write_bytes(original)
    bat(package, INSTALL, 1, "无法确认 dinput8.dll", "-GameDir", str(game))
    assert entry.read_bytes() == b"unknown input library" and neighbor.read_bytes() == original
    entry.write_bytes(original)
    neighbor.write_bytes(b"unrecognized neighbor")
    bat(package, INSTALL, 1, "无法确认 bf1bot.dll", "-GameDir", str(game))
    assert neighbor.read_bytes() == b"unrecognized neighbor" and entry.read_bytes() == original
    print("PASS 测试5 随包控制台、宿主选择、升级后还原和未知文件保护")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip_path", type=Path)
    parser.add_argument("--upstream-dll", type=Path, help="可选的已知原版模组 DLL，仅在临时游戏目录测试备份恢复")
    parser.add_argument("--test5-dir", type=Path, help="使用 MSK v0.4 测试5 原包验收，可配合 --upstream-dll 验证 v0.3 覆盖升级")
    parser.add_argument("--alpha-dir", type=Path, help="用已解压的原版 MSK Alpha 验证单人安装，只在临时副本运行，不启动游戏")
    parser.add_argument("--alpha-dev-proxy", type=Path, help="配合 --alpha-dir 验证已知旧版组件升级和备份")
    parser.add_argument("--legacy-proxy", type=Path, help="用真实优化补丁 v0.5.21 入口验收测试5 残留修复")
    args = parser.parse_args()
    if args.alpha_dev_proxy and not args.alpha_dir:
        parser.error("--alpha-dev-proxy requires --alpha-dir")
    if args.legacy_proxy and not (args.upstream_dll and args.test5_dir):
        parser.error("--legacy-proxy requires --test5-dir and --upstream-dll")
    zip_path = args.zip_path.resolve()
    manifest = verify_archive(zip_path)
    names = set(manifest["files"]) | {"manifest.json"}
    compact = GAME_LAUNCHER not in names
    package = zip_path.stem
    with ZipFile(zip_path) as z, TemporaryDirectory(prefix="bf1bot-pack-") as workspace:
        root = Path(workspace)
        os.environ["LOCALAPPDATA"] = str(root / "测试账户" / "AppData/Local")
        local_state = Path(os.environ["LOCALAPPDATA"]) / "BF1BOT-AI-Patch/gui/.gui_state.json"
        archive_entries = set(z.namelist())
        runtime_entries = {name for name in archive_entries if name.startswith(f"{package}/gui/runtime/")}
        elite_mod_entries = {f"{package}/Frosty/Mods/{name}" for name in MOD_TITLES}
        mod_entries = elite_mod_entries | {f"{package}/{VERDUN_MOD}", f"{package}/Frosty/EliteProfile.zip"}
        for member in z.infolist():
            if member.filename in runtime_entries:
                continue
            data = z.read(member)
            is_mod = member.filename in mod_entries
            if not is_mod:
                assert member.file_size <= MAX_PAYLOAD_SIZE, member.filename
            if member.filename == f"{package}/gui/engine.py":
                # These are standard toolchain discovery paths shipped in the configurator.
                data = re.sub(rb"C:\\msys64\\(?:ucrt64|mingw64|clang64)\\bin", b"<compiler>", data)
            leak_pattern = (
                r"(?i)[a-z]:[\\/](?:users|documents and settings|steamlibrary|msys64)[\\/]"
                if is_mod else
                r"(?i)([a-z]:[\\/](?:users|documents and settings|steamlibrary|msys64)[\\/]|[\w.+-]+@[\w-]+(?:\.[\w-]+)+)"
            )
            for encoding in ("utf-8", "utf-16-le", "utf-16-be"):
                text = data.decode(encoding, errors="replace")
                assert not re.search(leak_pattern, text), member.filename
        z.extractall(root)
        unpacked = root / package
        binaries = [unpacked / name for name in (PROXY, CONQUEST_PLUGIN, ELITE_PLUGIN, ELITE_PREPARE) if name in names]
        verify_binary_versions(binaries, manifest)
        if ELITE_PREPARE in names:
            run([str(unpacked / ELITE_PREPARE), "--help"], unpacked, 0, "--output")
            if compact:
                bat(unpacked, DEV_TOOLS[ELITE_PREPARE_SCRIPTS[0]], 1, "-FrostyDirectory")
        if compact:
            # Both stop at local input validation before downloading or installing.
            bat(unpacked, DEV_TOOLS[ONLINE_UPDATE], 1, "-ForceMirror", "-CheckOnly", "-ForceMirror", "-NoMirror")
            bat(unpacked, DEV_TOOLS[LOCAL_UPDATE], 1, "官方发行附件", "-ZipPath", str(zip_path), "-DryRun")
            print("PASS tools 中的在线与本地更新入口均可离线调用")
        if elite_mod_entries <= archive_entries:
            expected = None if manifest["development"] else manifest["version"]
            verify_pair(unpacked / "Frosty/Mods", expected_release=expected)
        if VERDUN_MOD in names:
            verify_verdun(unpacked / VERDUN_MOD)
        assert not (unpacked / "gui/.gui_state.json").exists()
        src = {name: (unpacked / "files" / name).read_bytes() for name in FILES}
        extensions = [json.loads((unpacked / "files" / name).read_bytes()) for name in EXTENSION_FILES]

        def patch_rows(data):
            return [tuple(field.strip().upper() for field in line.split(b"|", 3)[:3])
                    for line in data.splitlines() if line.lstrip().lower().startswith(b"0x")]

        baseline = patch_rows(src["bf1bot_patches.txt"])
        defaults = baseline + [tuple(p[key].encode("ascii").upper() for key in ("rva", "expect", "bytes"))
                               for ext in extensions if ext["default"] for p in ext["patches"]]
        assert len(baseline) == manifest["patch_count"] and len(defaults) == manifest["default_patch_count"]

        # Exercise the shipping installer and updater before creating the legacy test fixture.
        if args.alpha_dir is not None:
            check_alpha(unpacked, manifest, extensions, args.alpha_dir, args.alpha_dev_proxy, zip_path)
            return
        if args.test5_dir is not None:
            check_test5(unpacked, manifest, extensions, args.test5_dir, args.upstream_dll, args.legacy_proxy)
            return
        unknown = root / "本地更新 (未知文件)"
        unknown.mkdir()
        (unknown / "BF1OFFLINE.exe").touch()
        (unknown / "dinput8.dll").write_bytes(ORIGINAL)
        bat(unpacked, INSTALL, 1, "dinput8.dll 无法识别", "-GameDir", str(unknown))
        assert (unknown / "dinput8.dll").read_bytes() == ORIGINAL and not (unknown / "bf1bot.dll").exists()
        if not compact:
            check_local_update(unpacked, manifest, zip_path, unknown, alpha=False)

        # The legacy install flow needs known identities. Only this throwaway copy
        # recognizes a non-executable host and our test DLL. Never modify the ZIP.
        legacy = args.upstream_dll.read_bytes() if args.upstream_dll else b"v0.3 installation test fixture"
        unpacked = shutil.copytree(unpacked, root / "legacy fixture" / package)
        header = unpacked / "gui/upstreams.h"
        text = header.read_text("ascii")
        for key, data in (("V03_DLL", legacy), ("V03_EXE", b"")):
            original = re.search(rf'^#define {key} "([0-9a-f]{{64}})"$', text, re.M)[1]
            digest = hashlib.sha256(data).hexdigest()
            if key == "V03_DLL" and args.upstream_dll:
                assert digest == original, "需要已知的 MSK v0.3 原版 DLL"
            text = text.replace(original, digest)
        header.write_text(text, encoding="ascii")
        fixture = json.loads((unpacked / "manifest.json").read_bytes())
        fixture["files"]["gui/upstreams.h"] = hashlib.sha256(header.read_bytes()).hexdigest()
        (unpacked / "manifest.json").write_text(json.dumps(fixture), encoding="utf-8")
        print("以下为独立 v0.3 模拟安装测试，不使用游戏客户端。")

        def game(name):
            path = root / name
            path.mkdir()
            (path / "BF1OFFLINE.exe").touch()
            (path / "navigation.bf1pack").write_bytes(navigation_pack(3598))
            return path

        def install(path, code=0, message="安装成功", *options):
            run([str(PS), "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                 str(unpacked / "scripts/install.ps1"), "-NonInteractive", "-GameDir", str(path), *options],
                unpacked, code, message)

        def check_installed(path, overrides=None, *, upstream=legacy):
            assert (path / "bf1bot.dll").read_bytes() == upstream
            expected = src | (overrides or {})
            actual_patches = (path / "bf1bot_patches.txt").read_bytes()
            if not overrides or "bf1bot_patches.txt" not in overrides:
                assert actual_patches.startswith(expected.pop("bf1bot_patches.txt"))
                assert patch_rows(actual_patches) == defaults
            for name, data in expected.items():
                assert (path / name).read_bytes() == data, name
            marker = dict(line.split("=", 1) for line in (path / "bf1bot_patch_version.txt").read_text("utf-8-sig").splitlines())
            assert marker["version_scheme"] == "semver" and marker["version"] == manifest["version"], marker
            assert int(marker["patches"]) == len(patch_rows(actual_patches)), marker

        def check_upgrade(path):
            (path / "bf1bot.dll").write_bytes(legacy)
            old = {"dinput8.dll": src["dinput8.dll"], "bf1bot_patches.txt": src["bf1bot_patches.txt"] + b"\n# custom selection\n",
                   "bf1bot_spot.ini": b"[bf1bot]\r\nenable_auto_spot=0\r\n",
                   "bf1bot_tweaks.ini": b"[vehicles]\r\nenable_passenger_approach=0\r\n"}
            for name, data in old.items():
                (path / name).write_bytes(data)
            install(path)
            check_installed(path, {name: old[name] for name in FILES if name != "dinput8.dll"})
            backup, = path.glob("bf1bot_patch_backup_*")
            assert {f.name: f.read_bytes() for f in backup.iterdir() if f.name != "manifest.json"} == old

        fresh = game("clean")
        (fresh / "dinput8.dll").write_bytes(legacy)
        if "Frosty/EliteProfile.zip" in names:
            install(fresh, 1, "缺少一键精英兵方案所需的 Frosty 运行组件", "-Elite")
            assert {f.name for f in fresh.iterdir()} == {"BF1OFFLINE.exe", "dinput8.dll", "navigation.bf1pack"}
            assert (fresh / "dinput8.dll").read_bytes() == legacy
            print("PASS 只有 MSK 时，精英安装在修改游戏前停止")
        install(fresh)
        check_installed(fresh)
        first_backup, = fresh.glob("bf1bot_patch_backup_*")
        assert (first_backup / "dinput8.dll").read_bytes() == legacy
        assert not (unpacked / "gui/.gui_state.json").exists()
        state = json.loads(local_state.read_text("utf-8-sig"))
        assert Path(state["game_dir"]) == fresh and state["config_source"] == "game"
        if "一键打包日志.bat" in names:
            check_log_collector(unpacked, fresh, root)
        check_portable_gui(unpacked, manifest, fresh, extensions)
        print("PASS 随包运行时读取游戏配置、装备目录及已安装的扩展规则")
        (fresh / "bf1bot_tweaks.ini").write_text("[elite_kits]\nplayer_enabled=1\n", encoding="utf-8")
        launch = [GUI_LAUNCHER, "--launch-game"] if compact else [GAME_LAUNCHER]
        run([os.environ["COMSPEC"], "/d", "/c", *launch], unpacked, 1, "BF1Bot-Elite-Player")
        (fresh / "bf1bot_tweaks.ini").write_bytes(src["bf1bot_tweaks.ini"])
        print("PASS 1/8 首次全新安装")

        upgraded = game("upgrade")
        check_upgrade(upgraded)
        profile = upgraded / "ModData" / "Example-Local-Profile"
        profile.mkdir(parents=True)
        (profile / "profile.marker").write_bytes(b"keep")
        install(upgraded, 0, "安装成功", "-ConquestTargetScore", "1753")
        settings = (upgraded / "bf1bot_tweaks.ini").read_text(encoding="utf-8-sig")
        assert "[conquest]\ntarget_score=1753" in settings and "enable_passenger_approach=0" in settings
        assert (profile / "profile.marker").read_bytes() == b"keep"
        print("PASS 2/8 升级备份并保留自定义补丁表与两份 INI")

        wrong = game("proxy-in-bf1bot")
        (wrong / "bf1bot.dll").write_bytes(src["dinput8.dll"])
        (wrong / "dinput8.dll").write_bytes(legacy)
        install(wrong, 1, "禁止混装和覆盖")
        assert (wrong / "bf1bot.dll").read_bytes() == src["dinput8.dll"]
        assert (wrong / "dinput8.dll").read_bytes() == legacy
        assert not list(wrong.glob("bf1bot_patch_backup_*"))
        print("PASS 3/8 拦截错放的代理并保留原件")

        missing = game("missing-original")
        (missing / "dinput8.dll").write_bytes(src["dinput8.dll"])
        install(missing, 1, "未在目录中检测到原版")
        assert {f.name for f in missing.iterdir()} == {"BF1OFFLINE.exe", "dinput8.dll", "navigation.bf1pack"}
        assert (missing / "dinput8.dll").read_bytes() == src["dinput8.dll"]
        print("PASS 4/8 缺少原版安全拦截")

        def backup_snapshot(folder, files):
            folder.mkdir(parents=True)
            for name, data in files.items():
                (folder / name).write_bytes(data)

        gui_backups = ".bf1bot_gui_backups"
        pristine = "bf1bot_vanilla_backup"
        installer_backup = "bf1bot_patch_backup_20260101-120000_" + "a1" * 16
        sample = args.upstream_dll.read_bytes() if args.upstream_dll else None
        invalid = missing / gui_backups / "20260101_120000"
        backup_snapshot(invalid, {"dinput8.dll": ORIGINAL})
        if sample is not None:
            # Each excluded location contains the real DLL. Following any of them would wrongly allow installation.
            backup_snapshot(missing / gui_backups / "manual", {"dinput8.dll": sample})
            backup_snapshot(missing / (installer_backup + "-manual"), {"dinput8.dll": sample})
            backup_snapshot(missing / installer_backup, {"bf1bot.dll.invalid_replaced": sample})
            outside = root / "external-snapshot"
            backup_snapshot(outside, {"dinput8.dll": sample})
            junction = missing / gui_backups / "20260103_120000"
            subprocess.run([os.environ["COMSPEC"], "/d", "/c", "mklink", "/J", str(junction), str(outside)],
                           check=True, stdout=subprocess.DEVNULL, cwd=root)
            linked = missing / gui_backups / "20260104_120000"
            linked.mkdir()
            link_source = root / "original-hard-link.dll"
            link_source.write_bytes(sample)
            os.link(link_source, linked / "dinput8.dll")
        before = set(missing.iterdir())
        install(missing, 1, "原版离线模组导入")
        assert set(missing.iterdir()) == before
        assert (missing / "dinput8.dll").read_bytes() == src["dinput8.dll"]
        assert (invalid / "dinput8.dll").read_bytes() == ORIGINAL
        print("PASS 未知 SHA-256 的同尺寸 PE 不会从备份装入游戏")

        if sample is not None:
            junction.rmdir()
            assert (outside / "dinput8.dll").read_bytes() == sample
            lost = game("upstream-missing-after-first-install")
            (lost / "dinput8.dll").write_bytes(sample)
            install(lost)
            check_installed(lost, upstream=sample)
            original_backup, = lost.glob("bf1bot_patch_backup_*")
            assert (original_backup / "dinput8.dll").read_bytes() == sample
            (lost / "bf1bot.dll").unlink()
            install(lost, message="从已核验的本地备份恢复")
            check_installed(lost, upstream=sample)
            assert (original_backup / "dinput8.dll").read_bytes() == sample
            duplicate = game("old-installer-duplicate")
            backup_snapshot(duplicate / installer_backup, {"dinput8.dll.orig_dup": sample})
            install(duplicate, message="从已核验的本地备份恢复")
            check_installed(duplicate, upstream=sample)
            print("PASS 首次安装保留原版、原版缺失后重装、旧安装器重复原版备份恢复")

            preserved = {"bf1bot_spot.ini": b"[bf1bot]\r\nenable_auto_spot=0\r\n"}
            for source_name in ("dinput8.dll", "bf1bot.dll"):
                recovered = game("vanilla-recovery-" + source_name)
                backup_snapshot(recovered / pristine, {source_name: sample, "manifest.json": b"incomplete"})
                (recovered / "bf1bot_spot.ini").write_bytes(preserved["bf1bot_spot.ini"])
                install(recovered, message="从已核验的本地备份恢复")
                check_installed(recovered, preserved, upstream=sample)
                assert (recovered / pristine / source_name).read_bytes() == sample
            retried = game("old-gui-recovery")
            good = retried / gui_backups / "20260101_120000_001"
            incomplete = json.dumps({"files": ["dinput8.dll", "config.txt"], "absent": []}).encode()
            backup_snapshot(good, {"dinput8.dll": sample, "manifest.json": incomplete})
            backup_snapshot(retried / gui_backups / "20260102_120000", {"dinput8.dll": ORIGINAL})
            deployed = retried / "dinput8.dll"
            deployed.write_bytes(src["dinput8.dll"])
            deployed.chmod(stat.S_IREAD)
            try:
                install(retried, 1, "安装中止")
            finally:
                deployed.chmod(stat.S_IREAD | stat.S_IWRITE)
            assert deployed.read_bytes() == src["dinput8.dll"] and not (retried / "bf1bot.dll").exists()
            assert not any((retried / name).exists() for name in (*FILES[1:], "bf1bot_patch_version.txt"))
            assert (good / "dinput8.dll").read_bytes() == sample
            install(retried, message="从已核验的本地备份恢复")
            check_installed(retried, upstream=sample)
            assert (good / "dinput8.dll").read_bytes() == sample
            print("PASS 原版双文件名恢复、跨快照恢复、配置保留、失败还原与重试、排除损坏和链接备份")

        shutil.copytree(unpacked, fresh / package)
        (fresh / "bf1bot_patch.log").touch()
        import _winapi
        custom = fresh / "ModData" / "中文自选"
        custom.mkdir(parents=True)
        (custom / "keep.txt").write_bytes(b"keep")
        alias = fresh / (".bf1bot-profile-" + "a" * 32)
        _winapi.CreateJunction(str(custom), str(alias))
        bat(fresh / package, UNINSTALL, 0, "还原成功", "-GameDir", "..")
        assert (fresh / "dinput8.dll").read_bytes() == legacy
        assert not os.path.lexists(alias) and (custom / "keep.txt").read_bytes() == b"keep"
        assert not any((fresh / n).exists() for n in ("bf1bot.dll", *FILES[1:], "bf1bot_patch.log", "bf1bot_patch_version.txt"))
        print("PASS 5/8 一键卸载还原")

        special = game("战地 中文 (空格)")
        (special / "dinput8.dll").write_bytes(legacy)
        shutil.copytree(unpacked, special / package)
        bat(special / package, INSTALL, 0, "安装成功", "-GameDir", "..")
        check_installed(special)
        print("PASS 6/8 BAT 路径含中文、空格、括号")

        preview = root / "preview"
        preview.mkdir()
        for name in (INSTALL, UNINSTALL):
            (preview / name).write_bytes(z.read(f"{package}/{name}"))
            bat(preview, name, 1, "解压到文件夹")
        print("PASS 7/8 BAT 未解压拦截")

        check_upgrade(game("[测试]"))
        print("PASS 8/8 方括号路径备份安装")

        print(f"ZIP 已核对 {len(names)} 个发布文件。")


if __name__ == "__main__":
    main()
