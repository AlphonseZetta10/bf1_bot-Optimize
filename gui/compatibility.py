"""Offline file identity and pairing. Also called by both PowerShell entry points."""
import hashlib
import json
from pathlib import Path
import re
import stat
import struct
import sys


_header = Path(__file__).with_name("upstreams.h").read_text(encoding="ascii")
_values = dict(re.findall(r'^#define (V0[345]_\w+) "([^"]+)"$', _header, re.M))
# Test 4 and 5 share the same executable. Only the upstream DLL identifies the build.
V03, V04 = "v0.3", "v0.4"
TEST4, TEST5 = "v0.4-test4", "v0.4-test5"
ALPHA = "v0.4-alpha"
ALPHA5 = "v0.5-alpha"
ALPHAS = (ALPHA, ALPHA5)
NATIVE_VERSIONS = (TEST4, TEST5, *ALPHAS)
LSX_FILE = "2042LSX.dll"
LSX_HASH = _values["V04_LSX"]
HOSTS = {V03: _values["V03_HOST"], V04: _values["V04_HOST"]}
HOST_HASH = {V03: _values["V03_EXE"], V04: _values["V04_EXE"], ALPHA: _values["V04_ALPHA_EXE"]}
DLL_HASH = {V03: _values["V03_DLL"], TEST4: _values["V04_DLL"], TEST5: _values["V04_TEST5_DLL"],
            ALPHA: _values["V04_ALPHA_DLL"], ALPHA5: _values["V05_ALPHA_DLL"]}
NAV_FILE = "navigation.bf1pack"
NAV_ENTRIES = {V03: 3598, TEST4: 3853, TEST5: 3897, ALPHA: 3897, ALPHA5: 3897}
NAV_HEADER = struct.Struct("<8sIIIIQ")
ROOT = Path(__file__).resolve().parents[1]


def host_family(upstream):
    return V04 if upstream in NATIVE_VERSIONS else upstream


def required_host(upstream):
    # Alpha v0.4 and v0.5 share the same host. Only the DLL distinguishes them.
    return ALPHA if upstream in ALPHAS else host_family(upstream)


def navigation_error(path, upstream):
    """Check the catalog before installing or starting a matched host. All packs say 3779779."""
    expected = NAV_ENTRIES[upstream]
    hint = f"请从 {upstream} 原包恢复 {NAV_FILE}（{expected} 项），再重新扫描。"
    try:
        info = path.lstat()
    except FileNotFoundError:
        return "缺少菜单与导航资源包。" + hint
    if not stat.S_ISREG(info.st_mode) or getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
        return "资源包必须是普通文件。" + hint
    with path.open("rb") as stream:
        header = stream.read(NAV_HEADER.size)
    if len(header) != NAV_HEADER.size:
        return "资源包头不完整。" + hint
    magic, version, build, entries, catalog_size, size = NAV_HEADER.unpack(header)
    if ((magic, version, build) != (b"BF1NAVP2", 2, 3779779) or catalog_size != entries * 96
            or size != info.st_size or size <= NAV_HEADER.size + catalog_size):
        return "资源包格式或长度异常。" + hint
    if entries != expected:
        return f"当前资源包有 {entries} 项，与 {upstream} 不匹配，可能导致主菜单黑卡片或缺字。" + hint
    return None


def _identity(path, *, host):
    path = Path(path)
    try:
        info = path.lstat()
    except FileNotFoundError:
        return dict(filename=path.name, kind="missing", sha256=None)
    if not stat.S_ISREG(info.st_mode) or getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
        return dict(filename=path.name, kind="unsafe", sha256=None)
    with path.open("rb") as stream:
        digest = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
        sha = digest.hexdigest()
        hashes = HOST_HASH if host else DLL_HASH
        kind = next((k for k, h in hashes.items() if h == sha and
                     (not host or path.name.casefold() == HOSTS[host_family(k)].casefold())), "unknown")
        if not host and path.name.casefold() == LSX_FILE.casefold():
            kind = "lsx" if sha == LSX_HASH else "unknown"
        elif not host and kind == "unknown":
            manifest = ROOT / "manifest.json"
            if manifest.is_file():
                data = json.loads(manifest.read_text(encoding="utf-8-sig"))
                if data.get("project") == "BF1BOT AI Patch" and data["files"]["files/dinput8.dll"].lower() == sha:
                    kind = "proxy"
            if kind == "unknown" and info.st_size <= 2 * 1024 * 1024:
                # Older packages have no matching current manifest. Require both native log signatures.
                stream.seek(0)
                image = stream.read()
                if image.startswith(b"MZ") and b"dinput8 proxy attach" in image and b"patch summary:" in image:
                    kind = "proxy"
    return dict(filename=path.name, kind=kind, sha256=sha)


def identify_upstream(path):
    return _identity(path, host=False)


def identify_host(path):
    return _identity(path, host=True)


def active_upstream(game):
    entry = identify_upstream(Path(game) / "dinput8.dll")["kind"]
    return identify_upstream(Path(game) / "bf1bot.dll")["kind"] if entry == "proxy" else entry


def _test5_proxy(path, entry):
    # A v0.3-only proxy would silently skip the new host. Packaged consoles
    # additionally require the exact binary shipped in their own manifest.
    manifest = ROOT / "manifest.json"
    if manifest.is_file():
        files = json.loads(manifest.read_text(encoding="utf-8-sig"))["files"]
        if files["files/dinput8.dll"].lower() != entry["sha256"]:
            return 0
    image = path.read_bytes()
    if b"test5 AI start " not in image:
        return 0
    if b"test5 loadout v3" in image and b"test5 AI controls v2" in image:
        if b"test5 priority v4:" in image:
            return 5 if b"test5 rules v5:" in image else 4
        return 3
    return 2 if b"test5 AI controls v2" in image else 1


def game_build(game):
    """Display the base game's build separately from the verified MSK file pair."""
    path = game / "version.json"
    try:
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode) or getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
            return "unsafe"
        if info.st_size > 4096:
            return "invalid"
        data = json.loads(path.read_bytes())
    except FileNotFoundError:
        return "missing"
    except OSError:
        return "unreadable"
    except (ValueError, RecursionError):
        return "invalid"
    build = str(data.get("build")) if isinstance(data, dict) else None
    return build if build and re.fullmatch(r"[0-9]{1,10}", build) else "invalid"


def resolve_compatibility(game_dir):
    game = Path(game_dir)
    entry = identify_upstream(game / "dinput8.dll")
    neighbor = identify_upstream(game / "bf1bot.dll")
    hosts = {k: identify_host(game / name) for k, name in HOSTS.items()}
    dll, bot = entry["kind"], neighbor["kind"]
    revision = _test5_proxy(game / "dinput8.dll", entry) if dll == "proxy" and bot == TEST5 else 0
    tuned = revision > 0
    mixed = dll != bot and dll in DLL_HASH and bot in DLL_HASH
    upstream = bot if dll in ("proxy", "missing") else dll
    family = host_family(upstream)
    host = HOSTS.get(family)
    paired = host is not None and hosts[family]["kind"] == required_host(upstream)
    state, reason = "ready", ""
    if dll == "missing":
        state, reason = "missing_upstream", "缺少 dinput8.dll，请导入配套上游包或运行一键安装。"
    elif dll == "proxy" and bot in ALPHAS:
        state, reason = "unsupported_layout", "Alpha 需要原生入口。请运行新版一键安装，备份旧优化入口。"
    elif dll == "proxy" and bot == TEST5 and not tuned:
        state, reason = "unsupported_layout", "请使用与当前测试5 优化入口配套的控制台，旧版代理不支持测试5。"
    elif dll == "proxy" and bot != V03 and not tuned:
        state, reason = "unsupported_layout", "项目代理仅支持已校验的 v0.3 bf1bot.dll，请检查一键安装目录。"
    elif dll not in DLL_HASH and dll != "proxy":
        state, reason = "unknown_upstream", "无法认证 dinput8.dll，已阻止自动部署和启动。"
    elif not paired:
        state, reason = "host_mismatch", f"缺少配套 {host} 或其 SHA-256 不符，禁止混用宿主。"
        if upstream in ALPHAS or hosts[V04]["kind"] == ALPHA:
            reason = "Alpha 的 bf1_no_drm.exe 和 dinput8.dll 必须来自同一份 Alpha 原包，请完整导入。"

    elif upstream in (TEST5, *ALPHAS) and identify_upstream(game / LSX_FILE)["kind"] != "lsx":
        state, reason = "companion_mismatch", f"请从 {upstream} 原包恢复配套的 {LSX_FILE}。"
    elif mixed and dll not in ALPHAS and (dll not in NATIVE_VERSIONS or bot != V03):
        state, reason = "mixed_upstream", "检测到两种上游，已阻止旧版代理和补丁部署。"
    elif dll == V03 and bot not in ("missing", V03):
        state, reason = "unknown_upstream", "无法认证相邻 bf1bot.dll，已阻止自动部署和启动。"
    if mixed and dll not in ALPHAS and not reason:
        state = "mixed_upstream"
    if paired and (not reason or dll == "missing" and bot == V03):
        problem = navigation_error(game / NAV_FILE, upstream)
        if problem:
            state, reason = "navigation_mismatch", problem
    launch = not reason
    legacy = launch and upstream == V03 and bot in ("missing", V03)
    native = launch and upstream in NATIVE_VERSIONS
    unavailable = reason or ("测试5 的代码位置已变，v0.3 热补丁和代理扩展未启用。" if upstream == TEST5 else
                             "测试4 未验证 v0.3 的热补丁和高级设置。" if native else "请检查 bf1bot.dll 身份。")
    if upstream in ALPHAS and not reason:
        unavailable = "此项属于旧版补丁。Alpha 的人机优化请在单人或优化独立服中设置。"
    capabilities = {}
    def add(names, enabled, why):
        for name in names:
            capabilities[name] = dict(available=enabled, reason="" if enabled else why)
    add(("launch", "deploy_and_launch", "mod_config", "bots", "BayonetCharge", "operations",
         "match_mode", "map_list", "external_profiles"), launch, reason)
    add(("legacy_v03", "patch_table", "hooks", "log_sampling", "combat_observer",
         "modules", "spot", "rules", "elite_kits", "tweak_operations", "conquest", "performance",
         "aircraft", "respawn", "diagnostics", "vehicle_claims", "bot_names", "weapon_extensions",
         "mortar_enabled", "oneclick"), legacy, unavailable)
    add(("UnlockAll", "Squad", "bot_switches", "AimErrorPercent", "MaxVehicleCrewPerTeam"),
        legacy or (native and upstream in (TEST5, *ALPHAS)), unavailable)
    add(("friends",), native and upstream in ALPHAS,
        reason or "好友联机需要配套的 MSK Alpha 原版文件。")
    add(("UseDedicatedServer",), native and upstream == ALPHA5, reason or "独立服务器需要 MSK v0.5 Alpha。")
    add(("test5_ai",), native and tuned, reason or "需要测试5 专用 AI 优化入口。")
    add(("test5_rules",), native and revision >= 5, reason or "需要测试5 兵种与载具规则版。")
    add(("test5_priority",), native and revision >= 4, reason or "需要测试5 小队与载具版。")
    add(("test5_loadout",), native and revision >= 3, reason or "需要安装测试5 人机配装版。")
    add(("test5_diy",), native and revision >= 2, reason or "数值微调需要新版测试5 人机优化入口。")
    add(("Enable60Hz",), native and upstream in (TEST5, *ALPHAS), reason or "服务器刷新率需要测试5 或 Alpha。")
    add(("copy_proxy_dll",), paired and bot == V03 and dll in ("proxy", "missing") and state != "navigation_mismatch",
        unavailable if not legacy else "请先运行一键安装。")
    return dict(state=state, upstream=upstream if upstream in DLL_HASH else None,
                game_build=game_build(game) if hosts[V04]["kind"] == ALPHA else None,
                host=host if paired else None, hosts=hosts, dinput8=entry, bf1bot=neighbor,
                mode="native" if native else "legacy_v03" if legacy else "blocked",
                reason=reason, capabilities=capabilities)


# These hashes authorize *backup* of existing entries during installation only.
# Only the exact TEST5 upstream and the package's own proxy may be installed.
ALPHA_SOLO_BACKUPS = {
    "a2d77b0a67a60f93ac98cf1da7e6b490322396160b7566f2c3b95457bb849450": "dinput8.dll.alpha-v080-player.bak",
    "dc7071af12095055b3af84780ec9516d192d62ae51985fce00ecf7e5f069c2ad": "dinput8.dll.alpha-v080-sight.bak",
    "04987b4ffdc66c2f8c02e43790141a12c0d12938726969b6d10cf2b117e6af55": "dinput8.dll.alpha-v080-startup.bak",
    "b8a5e4d503eeb8d4383fbec40ffee287847a28f7b05f2731f049f434aafd6918": "dinput8.dll.alpha-v080-loadout.bak",
    "27414418f85e797c93921374d272bff3daaf168fc5926c3d7972f193c6e3fb9f": "dinput8.dll.alpha-v080-horse.bak",
    "c0e0ec277588be482c2b509e9b278820e6db705077759899c5b2ddbafc84695c": "dinput8.dll.alpha-v080-host.bak",
    "8dd42e2bfa81a2866366886748b06973a9fefb1b1bbcf672f58462a761db2457": "dinput8.dll.alpha-dedicated.bak",
    "c841978938b535a3ce42f462998e5b190df3d6809d42815dddbd26333b860ff1": "dinput8.dll.alpha-v080.bak",
    "74b93a39e852593fc8838c712145c303ba75bc76b5026f45d5754bfb21f7c3de": "dinput8.dll.alpha-v079-dev.bak",
    "c018f42a87f775ec5260c9646a4db898abf565298812ce6585ee4e75a44a297a": "dinput8.dll.alpha-v079-release.bak",
    "aeeafb8ce56f5c1aaae30857fc3458a32d25695966bba4c33dc1896c0bcac550": "dinput8.dll.alpha-v078.bak",
    "6d02577e208ddc245e0ecc6bb0226c29b03d442fd8a9bb5edd5be0bf76d51148": "dinput8.dll.alpha-v077.bak",
    "dd359d1074737e6d1c489e278d245a82920a49a9bd7723d23d9de162710d11a8": "dinput8.dll.alpha-v075.bak",
    "f3ba9e0a2eb56ba4419bb83abf6c4d740c7d938449286307f1724df8fe26ce27": "dinput8.dll.alpha-v076.bak",
    "4dd53a12623a30ed824c8e91d94cfe2e394169ba997f17ced671c923e76aeac3": "dinput8.dll.alpha-v073.bak",
    "c72fb0e66f4ffce3c6bc501e3b6152a6b9208f2c43970bac1dfb516db5dc3ff8": "dinput8.dll.alpha-v074.bak",
    "3a48218682180c5d38babc6f696f9e15eaad25abe9703d3301f89324e6a11453": "dinput8.dll.alpha-v072.bak",
    "841cbb7309524aac67f3f34fb012c93ddcaf81a8ebcf379ec6742a86edae8128": "dinput8.dll.alpha-v071.bak",
    "2b2c2524f95b896e9755c1136c9d12db487171b6cef4535eebbd1831deec6446": "dinput8.dll.alpha-v070.bak",
    "70976660b32f96649e5c4fddda57b06a2dbfecb65afdf1ea5114161d343fdea7": "dinput8.dll.alpha-v062.bak",
    "d588524c56ab717f67caee347e1c29c75052d38b7c71f7a334178e629238fa1b": "dinput8.dll.alpha-v061.bak",
    "4ce0648a1d4a7bdd5435e6c6f42dc62c3b7033f1a5269c078223cf36275e26dc": "dinput8.dll.alpha-v1.bak",
    "2ce07df8f5a2e538eda329f8adb66ba5b5899931372073d7508917ead37e2ff2": "dinput8.dll.alpha-v060-fix.bak",
}
PREVIOUS_PROXIES = {
    *ALPHA_SOLO_BACKUPS,
    "a4d6f59f424c3bac17c0bd46af517adf673efaaac61a44f4d64fcf982eebc49d",  # 0.6.0
    "ed4123b7558d142145dbcc270542092101de53ede180b97a1043061709b53210",  # 0.5.21
    "2c64c3548147921fc86f229d60cd5091b5be3131cf4f08b4b6caacaea8b8533a",
    "e515b9744658d417610b7b88b49e71f613072b1b5bd3de60352e15203d4c32a0",
    "b8f25871c35d6cb27539a8b5c7c07509a9393bf4a3d102cdd7654b31825ad373",
    "4e83fc2993031c44b5ee6b1347af201eade38bd53d41055a48ab4123ecaaaff6",
    "0e2d862446991da1100d4502be367b1801a38d5edcaee07a2b9fb58589ed6106",
    "6df1ab608b08e32b2d945b3e98f3d2e9bcd4903c84869cba62e46cb51001434b",
    "8b96ed0a37e456b934d68e3406c1d887d8cc02010d7f8d61b2b8028f498b4854",
    "4c0a0a8423081c027940fc79ad85bbeadd68259e681b8bd3329bfbd720a73815",
    "5f5e319f58eafbc624260396570121b322ef54d94c25c673fa113dc44401ddf2",
}


def installation_info(game_dir, alpha_original=None):
    game = Path(game_dir)
    result = resolve_compatibility(game)
    # A legacy entry can mask a complete test 5 host, even when BF1OFFLINE.exe is gone.
    problem = "请从测试5 原包恢复 bf1_no_drm.exe。"
    new_host = result["hosts"][V04]["kind"]
    if new_host == ALPHA:
        problem = "Alpha 需要自己的 dinput8.dll，不能沿用测试5 入口。"
    elif new_host == V04 and result["dinput8"]["kind"] not in ALPHAS and result["bf1bot"]["kind"] not in ALPHAS:
        if identify_upstream(game / LSX_FILE)["kind"] != "lsx":
            problem = "请从测试5 原包恢复配套的 2042LSX.dll。"
        else:
            problem = navigation_error(game / NAV_FILE, TEST5)
    alpha_problem = "请从 Alpha 原包恢复配套的 bf1_no_drm.exe。"
    if new_host == ALPHA:
        alpha_problem = ("请从 Alpha 原包恢复配套的 2042LSX.dll。" if identify_upstream(game / LSX_FILE)["kind"] != "lsx"
                         else navigation_error(game / NAV_FILE, ALPHA))
    alpha_version = next((result[key]["kind"] for key in ("dinput8", "bf1bot")
                          if result[key]["kind"] in ALPHAS), None)
    if alpha_version is None and new_host == ALPHA:
        # The shared host is insufficient to pick a replacement for a missing entry.
        solo = game / "BF1BOT_Alpha_Solo"
        if solo.is_dir() and not (getattr(solo.lstat(), "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT):
            candidate = identify_upstream(solo / "bf1bot.dll")["kind"]
            if candidate in ALPHAS:
                alpha_version = candidate
        if alpha_version is None and alpha_original:
            candidate = identify_upstream(alpha_original)["kind"]
            if candidate in ALPHAS:
                alpha_version = candidate
    if alpha_version is None:
        alpha_version = ALPHA
    return dict(result, legacy_hash=DLL_HASH[V03], test5_hash=DLL_HASH[TEST5],
                alpha_hash=DLL_HASH[alpha_version], alpha_version=alpha_version, alpha_assets=alpha_problem is None, alpha_problem=alpha_problem,
                test5_assets=problem is None, test5_problem=problem,
                previous_proxy=result["dinput8"]["sha256"] in PREVIOUS_PROXIES)


if __name__ == "__main__":
    print(json.dumps(installation_info(*sys.argv[1:])))
