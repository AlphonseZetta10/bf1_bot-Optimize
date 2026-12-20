"""Compile, validate and deploy configurations for the BF1BOT patch baseline."""

from collections import Counter
from contextlib import nullcontext
from dataclasses import dataclass
from datetime import datetime
from functools import cache
import hashlib
import json
import math
import ntpath
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import shutil
import stat
from statistics import mean, median
import struct
import subprocess
import sys
import tempfile
import threading
import uuid
import zipfile

from gui import logging_sys as diagnostics
from gui.compatibility import (ALPHA, ALPHA5, ALPHAS, ALPHA_SOLO_BACKUPS, PREVIOUS_PROXIES, HOSTS, LSX_FILE, NATIVE_VERSIONS, NAV_FILE, TEST4, TEST5, V03, V04,
                               active_upstream, host_family, required_host, identify_host, identify_upstream,
                               navigation_error, resolve_compatibility as _resolve_pair)
from gui.elite_resources import (LEGACY_AI_MINIMUM, LEGACY_PLAYER_MINIMUM, POSTSPAWN_FIRST_RELEASE,
                                 RELEASE_CATEGORY, elite_resource_version, has_legacy_postspawn_graph)
from gui.frosty_layout import patch_head
from gui.release_version import CONFIG_SCHEMA_VERSION, UPSTREAM_COMPATIBILITY, build_info, parse_version, read_version, user_data_root
from tools import verify_runtime_log as runtime

GUI = Path(__file__).resolve().parent
REPO = GUI.parent
BUILD_INFO = build_info(REPO)
RELEASE_VERSION = BUILD_INFO["tag"]
USER_DATA = user_data_root(REPO)
PACKAGED = USER_DATA != REPO
PATCHES = REPO / ("files" if PACKAGED else "patches")
PRESETS = GUI / "presets"
PROXY = REPO / ("files" if PACKAGED else "proxy")
CAVE_START, CAVE_END = 0x22725C, 0x227FFF  # inclusive
PATCH_FILE, SPOT_FILE, MOD_FILE = "bf1bot_patches.txt", "bf1bot_spot.ini", "config.txt"
MAP_FILE = "MapList.txt"
PROXY_FILE, LOG_FILE = "dinput8.dll", "bf1bot_patch.log"
TWEAK_FILE = "bf1bot_tweaks.ini"
NAME_FILE = "bf1bot_names.txt"
DEPLOY_FILES = (TWEAK_FILE, PATCH_FILE, SPOT_FILE, MOD_FILE, MAP_FILE, PROXY_FILE, NAME_FILE)
# Pristine snapshot taken once, before this console first writes anything. The
# 208 MB game executable and the credential-bearing config.txt stay out of it.
VANILLA_DIR = "bf1bot_vanilla_backup"
VANILLA_FILES = (PROXY_FILE, "bf1bot.dll", PATCH_FILE, SPOT_FILE, TWEAK_FILE, MAP_FILE)
# Discover the host family first. Test 4 and 5 share a host and have different DLLs.
OFFLINE_MOD_REQUIRED = {V03: (HOSTS[V03], LSX_FILE, PROXY_FILE),
                        V04: (HOSTS[V04], PROXY_FILE, MOD_FILE, NAV_FILE)}
OFFLINE_MOD_MIN_BYTES = 1_000_000
OFFLINE_MOD_MAX_BYTES = 4 * 1024 ** 3
GAME_FILES = (*HOSTS.values(), LSX_FILE, PROXY_FILE, "bf1bot.dll", NAV_FILE, PATCH_FILE, SPOT_FILE, MOD_FILE, MAP_FILE,
              TWEAK_FILE, LOG_FILE, "reports")
BUILTINS = ("v34_default", "vanilla_conservative", "no_mortar_infantry", "intense_battlefield",
            "training_range", "stock_gameplay")
WRITE_LOCK = threading.RLock()
BASELINE_PATH = GUI / "baseline_v35.json"
PARAM_COMMENT = "# bf1bot-gui dormant parameters: "
RVA = re.compile(r"0x[0-9a-f]{1,8}", re.IGNORECASE)
BYTE_LIST = re.compile(r"(?:[0-9a-f]{2}|\?\?)(?:[ \t,]+(?:[0-9a-f]{2}|\?\?))*", re.IGNORECASE | re.ASCII)
ID = re.compile(r"[a-z0-9][a-z0-9_-]{0,63}")
MODE = re.compile(r"[A-Za-z][A-Za-z0-9_]{0,63}")
GAME_MODES = ("Conquest0", "Breakthrough0", "Rush0", "Domination0", "TeamDeathMatch0", "Frontlines0", "AirAssault0")
MODE_TITLES = {"Conquest0": "征服", "Breakthrough0": "行动模式", "Rush0": "突袭", "Domination0": "抢攻",
               "TeamDeathMatch0": "团队死斗", "Frontlines0": "前线", "AirAssault0": "空中突袭"}
# Only these gameplay keys may cross the config.txt / browser boundary.
BOT_COUNT_KEY = "Count"
BOT_SWITCHES = (
    "Combat", "Grenades", "Mortars", "BayonetCharge", "Support", "ArmorResponse",
    "DefenderCounterattack", "Vehicles", "VehicleDeploy", "VehicleDrive", "Aircraft",
    "AircraftCombat", "Cavalry", "Behemoths", "WaterTransport", "AutoBoard",
    "Navigate", "Traverse", "SwimAssault", "MajorRoutes",
)
MAP_LINE = re.compile(r"\ufeff?[ \t]*([^;\s]+)(?:[ \t]*(;)[ \t]*|[ \t]+)"
                      r"(?P<mode>[A-Za-z][A-Za-z0-9_]{0,63})(?(2)[ \t]*;[ \t]*|[ \t]+)"
                      r"[0-9]+[ \t]*(?:(?:[;#]|//).*)?")
MODULE_LABELS = {
    "dense_contact": "进点投掷节奏", "driver_retry": "弃车重试冷却",
    "grenades": "手雷投掷", "support": "医疗与弹药支援", "vehicle_crew": "载具席位补充",
    "autoboard": "存活人机自动上车", "mortar_nerf": "迫击炮限制",
    "aircraft_anti_aa": "飞机优先对付防空炮", "dynamic_deploy": "动态部署",
    "fixed_weapons": "定点武器", "frontline_fix": "前线推进修正", "stuck_recovery": "卡死脱困",
    "vault_optimization": "翻越阈值优化",
}


class ConfigError(ValueError):
    def __init__(self, *errors, category=None):
        self.error_category = category
        self.errors = list(errors)
        super().__init__("; ".join(errors))


def field(kind, default, description, *, bounds=None, choices=None):
    result = dict(type=kind, default=default, description=description)
    if bounds:
        result.update(min=bounds[0], max=bounds[1])
    if choices:
        result["choices"] = list(choices)
    return result


def integer(default, minimum, maximum, description):
    return field("int", default, description, bounds=(minimum, maximum))


def decimal(default, minimum, maximum, description):
    return field("float", default, description, bounds=(minimum, maximum))


def boolean(default, description):
    return field("bool", default, description)


PARAMETERS = {
    "dense_contact": {}, "driver_retry": {},
    "grenades": {
        "ai_targets": boolean(True, "向已接敌的敌军群或争夺据点内的敌兵投弹。爆点附近有队友时取消。"),
        "tactical_smoke": boolean(True, "已携带烟雾弹的 AI 会为争夺据点、救援倒地队友或受击后的转移封烟。"),
        "max_distance_m": field("enum", 40, "入口和投掷前的距离上限（米）", choices=(36, 38, 40, 50)),
        "contact_mode": field("enum", "fast", "fast 为 0.8 / 0.4 秒，stock 为 5.0 / 2.25 秒", choices=("fast", "stock")),
        "min_targets": integer(1, 1, 4, "目标数门槛，保留原生特殊分支修正"),
        "cooldown_ticks": integer(20, 10, 120, "准备、重置和取消的基础冷却（tick）"),
    },
    "support": {
        "repair_bots_per_team": integer(2, 0, 6, "每队配发扳手的支援兵人数；0 关闭。每车最多两人，优先维修本地玩家乘坐的友车。"),
        "heal_health_threshold": decimal(95.0, 50.0, 99.0, "低于此血量时允许医疗支援"),
        "search_radius_m": decimal(15.0, 6.0, 30.0, "队友支援搜索半径（米），原版 9 米"),
        "max_vertical_diff_m": decimal(4.0, 1.5, 10.0, "支援目标高度差上限（米）"),
        "ammo_reserve_threshold": integer(40, 5, 100, "备弹不超过此值时允许补给；原版 15"),
        "cooldown_ticks": integer(360, 120, 1200, "医疗与弹药支援冷却（tick，60 tick 约 1 秒）"),
        "remove_heal_score_bias": boolean(True, "移除医疗评分偏置"),
    },
    "vehicle_crew": {
        "max_seat_limit": integer(8, 2, 8, "补员时扫描的最大席位数"),
    },
    "autoboard": {
        "max_horizontal_m": decimal(5.0, 2.0, 15.0, "允许上车的水平距离上限（米）"),
        "max_altitude_m": decimal(3.0, 1.0, 10.0, "允许上车的高度差上限（米）"),
        "team_vehicle_cap": integer(14, 4, 32, "达到此队伍载具计数时跳过自动上车"),
    },
    "mortar_nerf": {
        "team_limit": integer(1, 0, 8, "每队迫击炮上限。0 禁止人机通过此部署路径部署迫击炮，原版上限为 8。"),
        "aim_accuracy_pct": integer(65, 0, 100, "100 保留原版瞄准。默认 65 将瞄点偏移 9–25 米；0 为 22–64 米。实际落点仍由弹道和障碍物决定。"),
        "disable_auto_refill": boolean(True, "禁止自动补弹，打空后请求离座"),
        "dismount_cooldown_ticks": integer(1350, 120, 3600, "离座冷却基础值（tick）"),
        "failed_deploy_cooldown_ticks": integer(1350, 150, 3600, "部署失败后的冷却（tick）"),
        "poll_interval_ticks": integer(90, 24, 120, "轮询间隔（tick）"),
        "post_shot_ticks": integer(120, 60, 127, "射击之后的等待（tick）"),
        "no_discharge_retry_ticks": integer(120, 60, 127, "未出弹后的重试间隔（tick）"),
    },
    "aircraft_anti_aa": {
        "aa_acquisition_range_m": decimal(1250.0, 400.0, 2000.0, "飞机炮手搜索有人防空炮的距离（米）"),
        "aa_priority_bonus": decimal(500.0, 0.0, 1500.0, "有人防空炮的目标评分加成"),
    },
    "dynamic_deploy": {
        "near_best_ratio": decimal(0.75, 0.40, 1.00, "候选据点分数至少达到最佳分数的比例"),
        "crowding_weight": decimal(2.0, 0.5, 5.0, "部署点拥挤惩罚权重"),
        "crowding_cap": decimal(40.0, 10.0, 100.0, "部署点拥挤惩罚上限"),
    },
    "fixed_weapons": {
        "allow_heavy_mg": boolean(True, "允许人机登上定点重机枪。关闭后仍可使用防空炮、野战炮和攻城炮。"),
        "use_frequency_pct": integer(150, 0, 200, "100 使用原有选择频率。调低可减少人机主动占用，调高会优先考虑附近可用炮位并提高每队操作数量上限。0 禁止新占用。"),
        "no_target_approach_m": decimal(15.0, 5.0, 30.0, "无目标时允许接近的水平距离（米）"),
        "standby_hold_m": decimal(18.0, 8.0, 35.0, "待机接近允许的水平距离（米）"),
        "max_height_diff_m": decimal(6.0, 2.0, 12.0, "定点武器允许的高度差（米）"),
    },
    "frontline_fix": {},
    "stuck_recovery": {
        "sample_seconds": decimal(0.65, 0.30, 1.50, "卡死检测采样间隔（秒）"),
        "min_progress_m": decimal(0.25, 0.10, 0.60, "每次采样要求的最小位移（米）"),
        "total_stall_seconds": decimal(1.80, 0.80, 4.00, "触发脱困的累计停滞时间（秒）"),
        "obstruction_retry_ticks": integer(8, 4, 30, "障碍探测后的重试间隔（tick）"),
        "vault_fail_repath_ticks": integer(12, 4, 45, "翻越失败后的重寻路间隔（tick）"),
        "prefer_lateral_detour": boolean(True, "优先尝试原生几何检测允许的侧向绕行角"),
    },
    "vault_optimization": {
        "low_motion_trigger_seconds": decimal(0.33, 0.15, 1.20, "常规前进路线触发低探测线的连续低位移时长（秒）"),
        "low_probe_height_m": decimal(0.42, 0.25, 0.65, "动态压低后的前向探测线高度（脚下起算，米）"),
        "low_motion_step_m": decimal(0.02, 0.005, 0.10, "低位移采样阈值（米，达到或超过即清零计时）"),
        "candidate_min_height_m": decimal(0.28, 0.15, 0.50, "原生翻越候选障碍高度下限（米）"),
        "candidate_max_height_m": decimal(2.85, 1.80, 3.50, "原生翻越候选障碍高度上限（米）"),
        "success_cooldown_ticks": integer(39, 15, 90, "成功翻越后的冷却（tick）"),
        "probe_retry_ticks": integer(8, 4, 30, "探测重试冷却基数（tick，实际带 +0..5 抖动）"),
    },
}
WEAPON_INI_PARAMETERS = (("mortar", "mortar_nerf", "aim_accuracy_pct"),
                         ("grenades", "grenades", "ai_targets"), ("grenades", "grenades", "tactical_smoke"),
                         ("support", "support", "repair_bots_per_team"),
                         ("fixed_weapons", "fixed_weapons", "use_frequency_pct"))

RULE_PARAMETERS = {
    "upstream_only": boolean(False, "只加载原版 BF1BOT，不安装本补丁的钩子或调度设置。"),
    "faction_weapons": field("enum", "off", "宽松优先本阵营和共用武器，找不到时沿用原池；严格排除敌方和未收录武器。",
                             choices=("off", "loose", "strict")),
    "team1_faction": field("enum", "entente", "按地图设置队伍 1，队伍 2 自动使用另一阵营。",
                           choices=("entente", "central")),
    **{f"class_weight_{key}": integer(25, 0, 100, "按相对权重分配可用兵种。0 禁用，旧禁用开关优先。")
       for key in ("assault", "medic", "support", "scout")},
    "prefer_antitank_gadgets": boolean(False, "突击兵优先选合法的反坦克装备，没有时保留原生选择。"),
    "prefer_smoke_grenade": integer(0, 0, 100, "每次步兵配装优先选择烟雾手雷的概率（%）。"),
    "player_damage_dealt_percent": integer(100, 25, 300, "本地玩家对其他士兵造成的伤害。自伤只用玩家承伤倍率。"),
    "player_damage_taken_percent": integer(100, 25, 300, "本地玩家承受的士兵伤害。50% 可承受约两倍伤害，不改最大生命值。"),
    "ai_damage_percent": integer(100, 25, 300, "人机对人机的伤害，相对于全局倍率。"),
    "shotgun_reaction_ms": integer(0, 0, 800, "8 米内，手持霰弹枪的人机刚发现你时，至少等这段时间才开第一枪。0 恢复原版。"),
    "smoke_sight": boolean(False, "视线穿过手雷烟雾时，人机近处会间歇盲射，超过 6 米会停火。"),
    "prefer_ammo_crate": boolean(False, "支援兵在可用装备中优先选弹药箱，并沿用原生缺弹检测及投放冷却。"),
    "random_bot_names": boolean(False, "为新建人机分配随机呼号。同一次游戏中，每个名册位置的名字固定。"),
    **{f"ban_{key}": boolean(False, f"普通 AI 步兵重新部署时禁用{label}，至少保留一个兵种。")
       for key, label in (("assault", "突击兵"), ("medic", "医疗兵"), ("support", "支援兵"), ("scout", "侦察兵"))},
    "banned_weapons": field("weapon_ids", "", "输入主、副武器的型号目录名或变体资源名，用英文逗号分隔。例如 RemingtonM10, ColtM1911。最多 256 项。"),
    "banned_gadgets": field("gadget_ids", "", "逐项禁用普通 AI 步兵携带的道具：填型号目录名或变体资源名，用英文逗号分隔。例如 FlareGun, Mortar。最多 64 项。"),

    "soldier_damage_percent": integer(100, 50, 200, "玩家和 AI 士兵受到的正伤害，100% 为原版，200% 为双倍。原生防护和友伤规则继续生效。"),
}
MAX_BANNED_WEAPONS = 256
MAX_BANNED_GADGETS = 64
ELITE_CLASSES = {"Sentry": "哨兵", "Flamethrower": "喷火兵", "AntiTank": "坦克猎手", "Raider": "战壕奇兵",
                 "Runner": "Runner", "SentrySMG": "冲锋枪哨兵"}
ELITE_MASKS = {name: 1 << index for index, name in enumerate(ELITE_CLASSES)}
ELITE_PARAMETERS = {
    "enabled": boolean(False, "启用配套 .fbmod 后，服务器在 AI 出生时发放所选精英兵的装备。"),
    "player_enabled": boolean(False, "在部署地图底部的职业栏选择精英兵，例如「战壕奇兵」，并使用该职业的整套装备。"),
    "max_per_team": integer(1, 0, 256, "各队独立计数。0 表示不部署。"),
    "respawn_cooldown_s": integer(120, 0, 2**32 - 1, "原持有人重新配装或离开名单后，名额冷却的秒数。0 表示不冷却。"),
    "classes": field("elite_classes", "Sentry,Flamethrower", "仅从勾选的职业中选择。全不选时不部署。") | {"choices": ELITE_CLASSES},
}
CONQUEST_PARAMETERS = {"target_score": integer(0, 0, 100000, "0 使用地图胜分；自定义基础胜分仍乘服务器倍率。")}
TWEAK_OPERATIONS_PARAMETERS = {
    "defender_reinforcements": boolean(True, "行动模式：在保留驻守的前提下，增援受压的友方据点。"),
}
RESPAWN_PARAMETERS = {
    "enabled": boolean(False, "部署配置后，从参数控制台重新启动游戏。") | {"label": "自定义整局重生时间"},
    "seconds": decimal(15, 0, 86400, "按 15 秒基础时间换算，可填小数。模式自身的基础时间会影响实际等待，选点和部署也需要时间。") | {"label": "重生等待（秒，按 15 秒基准）"},
    "apply_to_bots": boolean(True, "关闭后保留填写的秒数，玩家与人机均沿用模式原有的基础等待。人机额外等待可单独设置。") | {"label": "允许同时修改人机重生时间"},
    "bot_extra_seconds": integer(0, 0, 86400, "已阵亡的人机获准部署后，再等待这些秒数。0 表示立即交还原生部署流程。此项可单独启用。") | {"label": "仅人机额外等待（秒）"},
}
COMBAT_DIAGNOSTICS = {"observe_combat": boolean(False, "仅在本次战斗采样时开启，修改后重启游戏。")}
VEHICLE_CLAIM_GROUPS = {
    "地面载具与战马": (
        ("heavy_tank", "重型坦克（A7V）", 50), ("landship", "陆行舰（Mark V）", 50),
        ("light_tank", "轻型坦克（FT-17）", 50), ("assault_tank", "突击坦克（圣沙蒙）", 50),
        ("artillery_truck", "火炮卡车", 100), ("assault_truck", "突击卡车", 100),
        ("armored_car", "装甲车", 100), ("motorcycle", "摩托车", 100),
        ("ground_transport", "其他地面运输载具", 100), ("horse", "战马", 100)),
    "飞机与飞艇": (
        ("fighter", "战斗机", 100), ("attack_plane", "攻击机", 100), ("bomber", "轰炸机", 100),
        ("heavy_bomber", "重型轰炸机", 100), ("coastal_airship", "沿岸飞艇", 100)),
    "舰艇与战争巨兽": (
        ("torpedo_boat", "鱼雷艇", 100), ("landing_craft", "登陆艇", 100),
        ("destroyer", "驱逐舰", 100), ("behemoth", "战争巨兽", 100)),
    "固定武器": (
        ("stationary_mg", "固定机枪", 100), ("stationary_aa", "固定防空炮", 100),
        ("stationary_gun", "野战炮与攻城炮", 100)),
}
VEHICLE_CLAIM_PARAMETERS = {
    key: integer(default, 0, 100,
                 "原版人机的常规部署不选择重型轰炸机。此比例只在已有驾驶请求经过本补丁时生效。"
                 if key == "heavy_bomber" else "") | {"label": label, "group": group}
    for group, items in VEHICLE_CLAIM_GROUPS.items() for key, label, default in items
}
PERFORMANCE_PARAMETERS = {
    "prefer_vcache_or_pcores": field("enum", "auto",
        "自动/软优选：在大小核或非对称三级缓存 CPU 上使用 Windows CPU Sets，保留硬亲和性；"
        "同构 CPU 或接口不可用时沿用系统调度。强制会限制可用核心。",
        choices=("auto", "soft", "force", "all", "off")),
    "high_precision_timer": boolean(True, "请求 1 毫秒计时精度，可能增加耗电；不改变游戏更新频率。"),
    "spread_infantry_path_work": boolean(True, "多名步兵同时寻路时，分几次更新完成较长路线。关闭后每次搜索使用原版时间片，CPU 瞬时占用更高。"),
    "boost_priority": integer(0, 0, 2, "进程优先级：0 不提升（默认），1 高于正常，2 高。CPU 被其他程序抢占时可提升。"),
    "disable_power_throttling": boolean(True, "关闭 Windows 的进程节能节流（EcoQoS），避免游戏被系统降频压速。"),
}
AIRCRAFT_PARAMETERS = {
    "fixed_aa_pause_ticks": integer(24, 0, 31,
        "定点防空炮对空射击时，每 32 个模拟 tick 里停火的 tick 数（各炮位按人机编号错开）。"
        "0 为原版节奏，数值越大防空炮越弱；24 相当于削减约 75% 的持续火力。"),
}
INFANTRY_BANS = ("ban_assault", "ban_medic", "ban_support", "ban_scout")
def operations_ticket(minimum, description):
    """A ticket override: -1 keeps the stock value, otherwise the native 16-bit range."""
    return integer(-1, minimum, 65535, description) | {"stock": -1}


# The native reader accepts -1 or 1..65535 for the four battalion counts, and
# -1 or 0..65535 for the two derived budgets. Anything else falls back to -1.
OPERATIONS_PARAMETERS = {
    "InitialTickets": operations_ticket(1, "行动模式每批次兵力的初始票数（1–65535）。-1 使用原版数值。"),
    "Battalion2Tickets": operations_ticket(1, "第二批次兵力的票数（1–65535）。-1 使用原版数值。"),
    "Battalion3Tickets": operations_ticket(1, "第三批次兵力的票数（1–65535）。-1 使用原版数值。"),
    "Battalion4Tickets": operations_ticket(1, "第四批次兵力的票数（1–65535）。-1 使用原版数值。"),
    "SectorMinimumTickets": operations_ticket(0, "进攻方进入新区域时补足到的最少票数（0–65535）。-1 使用原版数值。"),
    "RetreatKillTickets": operations_ticket(0, "击毙一名尚未撤走的防守方返还的票数（0–65535）。-1 使用原版数值。"),
}
OPERATIONS_SECTION = "operations"
OPERATIONS_HEADER = "Operations"
TEST5_AI_FIELDS = {
    "GrenadeTiming": boolean(None, "独立调整接触时间与投掷间隔，至少需要一个目标。"),
    "TeamSupport": boolean(None, "普通支援搜索半径 18 米，保留原生请求处理和目标优先级。"),
    "MortarLimits": boolean(None, "每队最多一门，弹尽后离座，保留新版爆炸效果。"),
    "FixedMG": boolean(None, "固定机枪与野战炮共用名额，仍需通过原生入座检查。"),
    "VaultTiming": boolean(None, "调整翻越高度、重试和成功间隔，沿用新版路线与探测逻辑。"),
}
# The proxy and console use the same bounds, precision and effective defaults.
def _test5_tuning():
    fields = {"ExitEmpty": boolean(None, "关闭后沿用 MSK 的自动补弹行为。") | dict(initial=True, group="MortarLimits")}
    for line in Path(__file__).with_name("test5_tuning.inc").read_text(encoding="ascii").splitlines():
        group, key, base, low, high, step = line.removeprefix("TUNE(").removesuffix(")").split(", ")
        numeric = int if step == "1" else float
        spec = (integer if numeric is int else decimal)(None, numeric(low), numeric(high), "")
        fields[key] = spec | dict(initial=numeric(base), group=group, step=numeric(step))
    return fields


TEST5_TUNING = _test5_tuning()
TEST5_LOADOUT = {
    "ElitePlayers": boolean(None, "在部署界面选择地图自带的精英职业，重启对局生效。") | dict(initial=True),
    "EliteBots": boolean(None, "只调整人机，使用当前地图内置的精英职业。") | dict(initial=False),
    "ElitePerTeam": integer(None, 1, 8, "每队同时分配给人机的精英兵名额。") | dict(initial=1, step=1),
    "EliteCooldown": integer(None, 0, 900, "已确认出场的精英兵离场后，名额再次可用前的等待时间。未出场不扣冷却。") | dict(initial=120, step=1),
    "EliteMask": integer(None, 0, 63, "允许人机使用的精英职业。") | dict(initial=63),
    **{key: RULE_PARAMETERS[key] | dict(initial="") for key in ("banned_weapons", "banned_gadgets")},
}
CAVALRY_FIELDS = {
    "CavalryFocusLimit": integer(None, 0, 8, "每名骑兵最多同时吸引多少名步兵人机。0 不限制。") | dict(initial=3),
    "HorseAimPercent": integer(None, 0, 100, "每轮射击向马身压低瞄点的概率。0 不压低，100 每轮都压低。") | dict(initial=65),
    "CavalryLagMs": integer(None, 0, 350, "横向移动时人机跟枪落后的时间。数值越高越难跟上，0 关闭。") | dict(initial=160),
}
TEST5_PRIORITY = {
    **CAVALRY_FIELDS,
    "AimErrorBoost": boolean(None, "误差高于 100% 时增加步兵瞄准偏移。v0.5 还会延迟跟枪、限制连续开火。关闭后只用基础误差。") | dict(initial=False),
    "SimulationCores": boolean(None, "Alpha 单人或独立服。按实际负载让繁忙的模拟线程优先使用性能核或较大缓存的核心，其他线程沿用系统调度。") | dict(initial=False),
    "EngineProcessors": integer(None, 0, 24, "Alpha 单人或独立服。0 沿用引擎自动检测，4 至 24 按 4 递增。重启生效。") | dict(initial=0, step=4),
    "PreferFastCores": boolean(None, "仅为游戏进程使用 Windows CPU Sets 软优选。") | dict(initial=False),
    "DriverDelay": integer(None, 0, 5000, "玩家换到空座后，同车乘客接替驾驶的等待毫秒数。") | dict(initial=1500),
    "TeamPriority": boolean(None, "v0.5 单人和本机独立服按 F10 换边，已部署时会重新部署。开服者也可从真人名单请求。旧版仅限未部署时换边。") | dict(initial=True),
    "SeatPriority": boolean(None, "同队人机优先让座。单人和本机独立服用 F1–F8，开服者也可从名单请求。") | dict(initial=True),
    "RandomBotNames": boolean(None, "新建人机使用随机呼号，可读取 bf1bot_names.txt。") | dict(initial=True),
}
CLASS_WEIGHTS = tuple(key for key in RULE_PARAMETERS if key.startswith("class_weight_"))
TEST5_INFANTRY = {
    key: RULE_PARAMETERS[key] | dict(default=None, initial=RULE_PARAMETERS[key]["default"], live=True)
    for key in (*CLASS_WEIGHTS, "faction_weapons", "team1_faction", "prefer_antitank_gadgets",
                "prefer_smoke_grenade", "prefer_ammo_crate")
}
TEST5_RULES = TEST5_INFANTRY | {
    key: PERFORMANCE_PARAMETERS[key] | dict(default=None, initial=0 if key == "boost_priority" else False)
    for key in ("high_precision_timer", "boost_priority", "disable_power_throttling")
} | {
    "shotgun_reaction_ms": RULE_PARAMETERS["shotgun_reaction_ms"] | dict(default=None, initial=0),
    "smoke_sight": RULE_PARAMETERS["smoke_sight"] | dict(default=None, initial=False,
        description="v0.5 按烟雾弹起爆位置判断，视线穿过烟区时步兵人机暂停跟枪和开火。旧版按投掷记录估算。"),
    "OpsCrowding": boolean(None, "仅在行动模式增加拥挤部署点的扣分，保留小队选择、扇区和任务分配。") | dict(initial=False),
    "aa_acquisition_m": integer(None, 0, 1500, "飞机机组优先考虑由敌方占用的防空炮。0 沿用 MSK，旧设置为 800 米。") | dict(initial=0),
    "enable_bl9_howitzer": boolean(None, "允许人机使用凡尔登可操作的特殊固定炮位。") | dict(initial=False),
    "fixed_aa_pause_ticks": AIRCRAFT_PARAMETERS["fixed_aa_pause_ticks"] | dict(default=None, initial=0),
} | {
    key: RULE_PARAMETERS[key] | dict(default=None, initial=100)
    for key in ("soldier_damage_percent", "player_damage_dealt_percent", "player_damage_taken_percent", "ai_damage_percent")
} | {
    key: spec | dict(default=None, initial=100) for key, spec in VEHICLE_CLAIM_PARAMETERS.items()
} | {
    "aim_accuracy_pct": integer(None, 0, 100, "100 保留 MSK 落点选择，调低后增加随机偏移。") | dict(initial=100),
    "use_frequency_pct": integer(None, 0, 200, "0 禁用固定设施，100 保留原频率，超过 100 提高使用倾向。") | dict(initial=100),
    "GlobalDriver": boolean(None, "空驾驶位可由同车地面载具乘客接管。") | dict(initial=False),
    "FixedYield": boolean(None, "步行贴近同队固定设施。单人按住 E，独立服从控制台请求让位。") | dict(initial=False),
    "SampleMovement": boolean(None, "每 5 秒记录人数、移动、乘车和角色出现与离开。") | dict(initial=False),
    "bot_extra_seconds": RESPAWN_PARAMETERS["bot_extra_seconds"] | dict(default=None, initial=0,
        description="仅人机。角色消失后首次获准再次部署时开始等待。首次部署、原地复活不延迟。"),
    "vehicle_spawn_grace_ms": integer(None, 0, 30000, "同队人机首次选中空闲部署点后留给你的时间，1000 毫秒为 1 秒，0 关闭。") | dict(initial=0),
    "observe_combat": boolean(None, "每 5 秒统计各类士兵受击事件，含游戏随后可能减免的伤害。") | dict(initial=False),
    "RespawnEnabled": boolean(None, "使用游戏启动参数，同步影响玩家和人机。") | dict(initial=False),
    "RespawnSeconds": RESPAWN_PARAMETERS["seconds"] | dict(default=None, initial=15, step=0.1),
}
TEST5_RULES = {k: spec | dict(rule=True) for k, spec in TEST5_RULES.items()}
OFFLINE_FIELDS = TEST5_AI_FIELDS | TEST5_TUNING | TEST5_LOADOUT | TEST5_PRIORITY | TEST5_RULES
# These options require the older MSK instruction layout. Keep the original
# schema for Test5/Alpha 0.4, but never transfer those keys to a 0.5 host.
ALPHA5_CONFLICTS = TEST5_AI_FIELDS.keys() | TEST5_TUNING.keys() | {
    "OpsCrowding", "aa_acquisition_m", "enable_bl9_howitzer", "fixed_aa_pause_ticks",
    "aim_accuracy_pct", "use_frequency_pct",
}
_ALPHA5_OBSOLETE = {"offlineai": {key.casefold() for key in ALPHA5_CONFLICTS}}
MOD_FIELDS = {
    "Squad": integer(None, 0, 32, "0 由 MSK 自动分队。1–32 指定人机优先加入的小队编号。") | dict(initial=0),
    "AimErrorPercent": integer(None, 0, 400, "0 稳准 / 100 原版 / 400 描边"),
    "MaxVehicleCrewPerTeam": integer(None, 0, 255, "每队载具乘员上限"),
    "UnlockAll": boolean(None, "开启全解或按等级解锁玩家装备。"),
    "Enable60Hz": boolean(None, "写入 [Network] Enable60Hz。测试5 和 Alpha 默认 30 Hz。"),
}
LEGACY_KEYS = {
    "match": {"mode"},
    "bots": {key.casefold() for key in (*BOT_SWITCHES, "Count", "Squad", "AimErrorPercent", "MaxVehicleCrewPerTeam")},
    "player": {"unlockall"}, "operations": {key.casefold() for key in OPERATIONS_PARAMETERS},
}
ALL_MOD_FIELDS = MOD_FIELDS | OFFLINE_FIELDS | {
    "UseDedicatedServer": boolean(None, "使用独立服务器进入对局。单人优化需要本机模拟，自动关闭此项。") | dict(initial=True),
}
TEST5_KEYS = LEGACY_KEYS | {"network": {"enable60hz"}, "offlineai": {k.lower() for k in OFFLINE_FIELDS}}
GAME_KEYS = TEST5_KEYS | {"match": {"mode", "usededicatedserver"}}
TEST4_KEYS = {"bots": {"count", "bayonetcharge"}, "match": {"mode"}, "operations": GAME_KEYS["operations"]}
GAME_KEYS_BY_VERSION = {V03: LEGACY_KEYS, TEST4: TEST4_KEYS, TEST5: TEST5_KEYS,
                        ALPHA5: LEGACY_KEYS | {"network": {"enable60hz"}, "match": GAME_KEYS["match"]},
                        ALPHA: LEGACY_KEYS | {"network": {"enable60hz"}}}

SPOT_PARAMETERS = {
    "enable_auto_spot": boolean(True, "启用主动标记。文件缺少此键时代理默认关闭。"),
    "spot_infantry_range_m": integer(175, 30, 350, "步兵标记距离（米）"),
    "spot_vehicle_range_m": integer(425, 50, 800, "载具标记距离（米）"),
    "spot_aa_range_m": integer(500, 50, 1000, "防空炮标记距离（米）"),
    "spot_bot_cooldown_ms": integer(6000, 1000, 30000, "同一人机的标记冷却（毫秒）"),
    "spot_target_cooldown_ms": integer(7500, 1000, 30000, "同一目标的标记冷却（毫秒）"),
    "spot_max_per_sec": integer(6, 0, 240, "全局每秒最多调用原生标记的次数（0 = 关闭该限流）"),
    "spot_min_interval_ms": integer(150, 0, 5000, "两次原生标记调用之间的最小间隔（毫秒，0 = 关闭）"),
    "spot_fail_cooldown_ms": integer(2500, 0, 30000, "原生标记被引擎拒绝后的冷却（毫秒，0 = 关闭）"),
    "spot_mounted_interval_ms": integer(250, 0, 5000, "乘员射线标记两轮之间的最小间隔（毫秒，0 = 关闭）"),
}
RESERVED_EXTENSIONS = (
    dict(id="primary_weapon_rules", title="主武器扩展包", status="reserved",
         description="可安装额外的主武器规则包。"),
    dict(id="secondary_weapon_rules", title="副武器扩展包", status="reserved",
         description="可安装额外的副武器规则包。"),
    dict(id="special_throwable_rules", title="特殊投掷物细化规则", status="reserved",
         description="需要对闭源模组的投掷物分类及各分支进行逆向验证。"),
)


ALPHA_SOLO = "BF1BOT_Alpha_Solo"
ALPHA_SERVER = "BF1BOT_Alpha_Server"
ALPHA_CLIENT = "BF1BOT_Alpha_Client"
SOLO_MARKER = ".bf1bot-alpha-solo"
ALPHA_FEATURES = ("test5_ai", "test5_diy", "test5_loadout", "test5_priority", "test5_rules")


def _alpha_source(upstream):
    source = _proxy_source()
    if source["problem"]:
        return None
    image = _proxy_dll_path().read_bytes()
    markers = (b"Alpha v0.5 solo verified", b"Alpha v0.5 server verified", b"Alpha v0.5 client verified",
               b"giant=%u loadout=%u cavalry=%u", b"alpha5 sight trigger=%ld",
               b"team_hook=%u smoke_hook=%u", b"alpha5 player_elite stage=ready") if upstream == ALPHA5 else (b"Alpha solo v2",)
    if any(marker not in image for marker in markers):
        return None
    return source["identity"]["sha256"]


def _initial_solo_settings(text, *, alpha5=False):
    """An unconfigured MSK Alpha installation ships with Count=0 and no OfflineAI."""
    mod = parse_mod_config(text)
    changes = {}
    if mod["bots"] in (None, 0) and all(mod[k] is None for k in OFFLINE_FIELDS):
        changes["bots"] = 63
    if mod["EliteBots"] is None:
        changes["EliteBots"] = True
    if alpha5 and mod["ElitePlayers"] is None:
        changes["ElitePlayers"] = True
    return changes


def _alpha_path(game, *, server=False, client=False, create=False):
    if client:
        folder = game / ALPHA_CLIENT
        marker, identity = folder / ".bf1bot-alpha-client", b"MSK 5161504 Alpha v0.5 client\n"
    elif server:
        folder = game / ALPHA_SERVER
        marker, identity = folder / ".bf1bot-alpha-server", b"MSK 5161504 Alpha v0.5 server\n"
    else:
        folder = game / ALPHA_SOLO
        marker, identity = folder / SOLO_MARKER, b"MSK 5161504 Alpha\n"
    if _safe_entry(folder, directory=True):
        if not _safe_entry(marker) or marker.read_bytes() != identity:
            raise ConfigError(f"{folder.name} 已被占用。请先移走同名目录。")
    elif create:
        folder.mkdir()
        marker.write_bytes(identity)
    return folder


def _alpha_seed(game, server):
    if server:
        solo = _alpha_path(game)
        if _safe_entry(solo / MOD_FILE):
            return solo
    return game


def _alpha5_text(text):
    return "".join(line for line, (_, match, _) in
                   zip(text.splitlines(keepends=True), _ini_lines(text, _ALPHA5_OBSOLETE)) if not match)


def alpha5_config(config):
    if not isinstance(config, dict) or not isinstance(config.get("mod_config"), dict):
        return config  # Preserve validation errors for malformed input.
    return config | {"mod_config": {k: v for k, v in config["mod_config"].items() if k not in ALPHA5_CONFLICTS}}


def _alpha_settings(game, *, server=False, alpha5=False):
    folder = _alpha_path(game, server=server, create=True)
    # Seed exactly once. Never share writable configs, logs, backups or progress.
    seed = _alpha_seed(game, server)
    for name in (MOD_FILE, MAP_FILE, NAME_FILE, "ServerSettings.txt"):
        source, target = seed / name, folder / name
        if _safe_entry(target):
            continue
        if server and (name == "ServerSettings.txt" or not _safe_entry(source)):
            source = game / name
        if name == MOD_FILE:
            data = source.read_bytes() if _safe_entry(source) else b""
            if alpha5:
                data = _game_document(data, {"UseDedicatedServer": server}, _update_alpha5)
            changes = _initial_solo_settings(_game_document(data), alpha5=alpha5)
            data = _game_document(data, changes, _update_offline_ai)
            _atomic_write(target, data)
        elif _safe_entry(source):
            _atomic_write(target, source.read_bytes())
    return folder


def _update_alpha5(text, changes, *, isolated=True):
    return update_mod_config(_alpha5_text(text) if isolated else text, changes, upstream=ALPHA5)


def _update_offline_ai(text, changes):
    return update_mod_config(text, changes, upstream=TEST5)


def _alpha_disabled(folder):
    tweaks = folder / TWEAK_FILE
    return _safe_entry(tweaks) and _upstream_only(_read_ini(tweaks))


def install_alpha_solo(game_dir):
    """Prepare and check the same isolated deployment used by the launcher, without starting it."""
    game = _game_path(game_dir)
    compat = resolve_compatibility(game)
    if compat["upstream"] not in ALPHAS or compat["mode"] != "native":
        raise ConfigError(compat["reason"] or "需要完整配对的 MSK Alpha。")
    if not compat["capabilities"]["test5_ai"]["available"]:
        raise ConfigError(compat["solo_problem"])
    if compat["upstream"] == ALPHA5:
        with tempfile.TemporaryDirectory(prefix=".bf1bot-upgrade-", dir=game) as temp:
            _install_import(game, {}, {}, Path(temp), ALPHA5)
    alpha5 = compat["upstream"] == ALPHA5
    folder = _alpha_settings(game, alpha5=alpha5)
    config = folder / MOD_FILE
    text = _game_document(config.read_bytes())
    cleaned = _alpha5_text(text) if alpha5 else text
    changes = _initial_solo_settings(cleaned, alpha5=alpha5)
    if alpha5 and (cleaned != text or parse_mod_config(cleaned)["UseDedicatedServer"] is not False):
        changes["UseDedicatedServer"] = False
    if changes or _alpha_disabled(folder):
        # Upgrade older, unconfigured solo copies through the normal backup and rollback path.
        deploy_to_game_dir({"mod_config": changes}, game, {"alpha_solo": True})
    _prepare_alpha(game, folder, compat, {"data_path": ""})
    current = load_game_config(game, compatibility=compat, solo=True)["config"]["mod_config"]
    if _alpha_disabled(folder) or any(current[k] != v for k, v in changes.items()):
        raise ConfigError("单人配置未能写入，请检查单人目录的写入权限。")
    return current


def install_alpha_server(game_dir):
    """Prepare the dedicated directory without opening any host or network socket."""
    game = _game_path(game_dir)
    compat = resolve_compatibility(game)
    if not compat["capabilities"]["server_ai"]["available"]:
        raise ConfigError(compat["capabilities"]["server_ai"]["reason"])
    folder = _alpha_settings(game, server=True, alpha5=True)
    text = _game_document((folder / MOD_FILE).read_bytes())
    saved = parse_mod_config(text)
    changes = {"ElitePlayers": True} if saved["ElitePlayers"] is None else {}
    if changes or text != _alpha5_text(text) or saved["UseDedicatedServer"] is not True or _alpha_disabled(folder):
        deploy_to_game_dir({"mod_config": changes}, game, {"headless": True, "alpha_server": True})
    _prepare_alpha(game, folder, compat, {"data_path": ""})
    config = parse_mod_config(_game_document((folder / MOD_FILE).read_bytes()))
    if config["UseDedicatedServer"] is not True or _alpha_disabled(folder):
        raise ConfigError("独立服务器配置校验失败。")
    return config


def _prepare_alpha_client(game, compat, status, *, local_server=False):
    """Mirror the native LAN settings. Leave the original MSK pair and saves intact."""
    folder = _alpha_path(game, client=True, create=True)
    exe = _prepare_alpha(game, folder, compat, status)
    names = (MOD_FILE, MAP_FILE, NAME_FILE, "ServerSettings.txt")
    source = _snapshot(game, names)
    client = {}
    if local_server:
        # The headless process has no local player. Carry only the two
        # client-facing settings to its companion, keeping the LAN identity.
        dedicated = _alpha_path(game, server=True) / MOD_FILE
        if _safe_entry(dedicated):
            mod = parse_mod_config(_alpha5_text(_game_document(dedicated.read_bytes())))
            client = {key: mod[key] for key in ("UnlockAll", "Enable60Hz") if mod[key] is not None}
    # A previously configured LAN root can still carry v0.4-only keys.
    # Remove them from the v0.5 client copy without editing the LAN source.
    if source[MOD_FILE] is not None or client:
        source[MOD_FILE] = _game_document(source[MOD_FILE], client, _update_alpha5)
    current = _snapshot(folder, names)
    changes = {name: data for name, data in source.items() if data is not None and data != current[name]}
    if any(current[name] is not None for name in changes):
        _create_backup(folder, {name: current[name] for name in changes}, changes, compat=compat)
    for name, data in changes.items():
        _atomic_write(folder / name, data)
    progress = "bf1stats.bin"
    if not _safe_entry(folder / progress) and _safe_entry(game / progress):
        _atomic_write(folder / progress, (game / progress).read_bytes())
    return exe


def _launch_alpha(exe, args, mode, *, local_pid=None, player_elites=False):
    env = {k: v for k, v in os.environ.items() if not k.startswith("BF1BOT_ALPHA_")}
    env["BF1BOT_ALPHA_" + mode] = "1"
    if local_pid is not None:
        env["BF1BOT_ALPHA_LOCAL_PID"] = str(local_pid)
    elif mode == "CLIENT" and player_elites:
        env["BF1BOT_ALPHA_PLAYER_ELITE"] = "1"
    subprocess.Popen(f'"{exe}" {args}', cwd=exe.parent, env=env)


def launch_native_client(game, compat, status, args, *, local_pid=None, player_elites=False):
    if compat["upstream"] == ALPHA5 and compat["capabilities"]["horse_report"]["available"]:
        exe = _prepare_alpha_client(game, compat, status, local_server=local_pid is not None)
        _launch_alpha(exe, args, "CLIENT", local_pid=local_pid, player_elites=player_elites)
    else:
        os.startfile(str(game / compat["host"]), arguments=args, cwd=str(game))


def _prepare_alpha(game, folder, compat, status):
    # The parent always retains the unmodified Alpha pair, including on launch failure.
    # Share read-only dependencies. Each mode owns its config, saves and logs.
    digest = _alpha_source(compat["upstream"])
    if not digest or resolve_compatibility(game) != compat:
        raise ConfigError("优化组件或原版文件已变化，请重新扫描。")
    for name in ("Core", "Data", "Patch", "ModData", status["data_path"]):
        if not name or "/" in name or not (game / name).is_dir():
            continue
        link = folder / name
        if not os.path.lexists(link):
            if os.name == "nt":
                import _winapi
                _winapi.CreateJunction(str(game / name), str(link))
            else:
                link.symlink_to(game / name, target_is_directory=True)
        if not link.is_dir() or not link.samefile(game / name):
            raise ConfigError(f"独立目录的 {name} 已指向其他位置。")
    host = compat["host"]
    for name in (host, LSX_FILE, NAV_FILE, "amd_ags_x64.dll", "dbdata.dll", "EAWebKit64.dll",
                 "Engine.BuildInfo_Win64_retail.dll", "Extension.Twinkle.Codec_Win64_retail.dll",
                 "Extension.Twinkle.JavaScriptCore_Win64_retail.dll", "steam_appid.txt", "version.json"):
        src, target = game / name, folder / name
        if not _safe_entry(src):
            if name in (host, LSX_FILE, NAV_FILE) or _safe_entry(target):
                raise ConfigError(f"独立目录与原版不一致，请检查 {name}。")
            continue
        if not _safe_entry(target):
            os.link(src, target)
        if not target.samefile(src):
            raise ConfigError(f"独立目录的 {name} 与原版不一致，请检查后再启动。")
    upstream = folder / "bf1bot.dll"
    if not _safe_entry(upstream):
        _atomic_write(upstream, (game / PROXY_FILE).read_bytes())
    if identify_upstream(upstream) != (compat["dinput8"] | {"filename": upstream.name}):
        raise ConfigError("独立目录的 MSK 组件与 Alpha 原版不符。")
    entry = folder / PROXY_FILE
    if identify_host(folder / host) != compat["hosts"][V04]:
        raise ConfigError("优化目录宿主与原版不匹配。")
    current = identify_upstream(entry)
    if current["sha256"] != digest:
        backup_name = ALPHA_SOLO_BACKUPS.get(current["sha256"])
        if current["kind"] != "missing" and not backup_name:
            raise ConfigError("优化组件校验未通过，已保留现有文件。请检查独立目录和控制台版本。")
        payload = _proxy_dll_path().read_bytes()
        if hashlib.sha256(payload).hexdigest() != digest:
            raise ConfigError("安装包中的优化组件已变化，请重新解压。")
        if backup_name:
            backup = folder / backup_name
            if not _safe_entry(backup):
                os.link(entry, backup)
            if identify_upstream(backup)["sha256"] != current["sha256"]:
                raise ConfigError("旧版优化组件备份已被占用，未覆盖。")
        if identify_upstream(entry) != current:
            raise ConfigError("优化组件在更新前已变化，请重新扫描。")
        _atomic_write(entry, payload)
        if identify_upstream(entry)["sha256"] != digest:
            raise ConfigError("写入的优化组件校验未通过。")
    return folder / host


def resolve_compatibility(game_dir):
    result = _resolve_pair(game_dir)
    features = result["capabilities"]
    if result["upstream"] in ALPHAS and result["mode"] == "native":
        if _alpha_source(result["upstream"]):
            for key in ALPHA_FEATURES:
                features[key] = dict(available=True, reason="", isolated=True, solo_only=result["upstream"] != ALPHA5)
        else:
            problem = _proxy_source()["problem"] or "安装包中的组件不支持 Alpha 单人优化。请完整解压修复包。"
            result["solo_problem"] = problem
            for key in ALPHA_FEATURES:
                features[key] = dict(available=False, reason=problem)
    server = result["upstream"] == ALPHA5 and features["test5_ai"].get("isolated") is True
    features["server_ai"] = dict(available=server, reason="" if server else result.get("solo_problem", "独立服优化需要完整的 MSK v0.5 Alpha 和配套控制台。"))
    features["horse_report"] = dict(available=server, reason="" if server else "马匹受击修正需要 MSK v0.5 和配套控制台。")
    features["Count"] = features["bots"]
    for name in TEST5_AI_FIELDS:
        features[name] = features["test5_ai"]
    for name in TEST5_RULES:
        features[name] = features["test5_rules"]
    for name in TEST5_PRIORITY:
        features[name] = features["test5_priority"]
    if result["upstream"] not in ALPHAS:
        for key in CAVALRY_FIELDS:
            features[key] = dict(available=False, reason="仅适用于 Alpha 优化的骑兵交战。")
        features["AimErrorBoost"] = dict(available=False, reason="仅适用于 Alpha 优化的步兵。")
        features["SimulationCores"] = dict(available=False, reason="仅适用于 Alpha 优化的模拟线程。")
        features["EngineProcessors"] = dict(available=False, reason="需要 Alpha 单人或独立服优化。")
    for name in TEST5_LOADOUT:
        features[name] = features["test5_loadout"]
    if result["upstream"] != ALPHA5:
        features["ElitePlayers"] = dict(available=False, reason="部署界面直接选精英兵需要 MSK v0.5 和配套优化。")
    for name in TEST5_TUNING:
        features[name] = features["test5_diy"]
    if result["upstream"] == ALPHA5:
        for name in ALPHA5_CONFLICTS:
            features[name] = dict(available=False, reason="此项只适用于旧版 MSK。")
    for name in BOT_SWITCHES:
        if name != "BayonetCharge":
            features[name] = features["bot_switches"]
    for name in OPERATIONS_PARAMETERS:
        features[name] = features["operations"]
    return result


def rva_text(rva):
    return f"0x{rva:X}"


def hex_bytes(data):
    return data.hex(" ").upper()


def defaults(fields):
    return {key: spec["default"] for key, spec in fields.items()}


def json_text(value, *, indent=2):
    return json.dumps(value, ensure_ascii=False, indent=indent, allow_nan=False) + "\n"


def _reject_json_constant(value):
    raise ValueError(f"invalid JSON constant: {value}")


def read_json(path, *, strict=False):
    return json.loads(path.read_text(encoding="utf-8-sig"),
                      parse_constant=_reject_json_constant if strict else None)


@cache
def _baseline():
    return read_json(BASELINE_PATH)


def baseline_rows():
    """Fresh copies in the exact original table order."""
    return [{key: value for key, value in row.items() if key != "module"} for row in _baseline()["patches"]]


def _canonical_groups():
    groups = {name: {} for name in PARAMETERS}
    for row in _baseline()["patches"]:
        groups[row["module"]][int(row["rva"], 16)] = row
    return groups


@dataclass(frozen=True)
class Operand:
    rva: int
    offset: int
    fmt: str
    prefix: str = ""
    squared: bool = False

    @property
    def size(self):
        return struct.calcsize(self.fmt)

    def encode(self, value):
        return struct.pack(self.fmt, value * value if self.squared else value)

    def decode(self, raw):
        data = raw[self.offset:self.offset + self.size]
        value, = struct.unpack(self.fmt, data)
        if self.fmt != "<f":
            return value
        if not math.isfinite(value) or (self.squared and value < 0):
            raise ConfigError(f"{rva_text(self.rva)} contains an invalid float operand")
        if self.squared:
            value = math.sqrt(value)
        # Recover a readable decimal that encodes to the installed float32 bytes.
        for precision in range(1, 18):
            candidate = float(format(value, f".{precision}g"))
            if self.encode(candidate) == data:
                return candidate
        raise ConfigError(f"{rva_text(self.rva)} contains an unrepresentable float operand")


# Prefixes end at the editable immediate. Offsets are relative to each patch row.
OPERANDS = {
    "grenades": {
        "min_targets": (Operand(0x11D2B4, 2, "<b", "83 C1"),),
        "cooldown_ticks": (Operand(0x11CFCE, 3, "<b", "48 83 C1"),
                           Operand(0x11CC4B, 3, "<b", "48 83 C1"),
                           Operand(0x11CF08, 3, "<b", "48 83 C0")),
    },
    "support": {
        "heal_health_threshold": (Operand(0x227800, 0, "<f"),),
        "search_radius_m": (Operand(0x227804, 0, "<f"),),
        "max_vertical_diff_m": (Operand(0x227808, 0, "<f"),),
        "ammo_reserve_threshold": (Operand(0x11F00B, 2, "<b", "83 F8"),),
        "cooldown_ticks": (Operand(0x11F70F, 1, "<I", "B9"),),
    },
    "vehicle_crew": {
        "max_seat_limit": (Operand(0x7D4DC, 1, "<I", "B9"), Operand(0x7D4E1, 2, "<b", "83 FE"),
                           Operand(0x7D565, 2, "<b", "83 FE"), Operand(0x7D568, 1, "<I", "B9")),
    },
    "autoboard": {
        # mov r8d, float32(range ** 2); 0x227741 computes dx² + dz² and compares it to r8d.
        "max_horizontal_m": (Operand(0x2274C0, 17, "<f", "41 B8", squared=True),),
        "max_altitude_m": (Operand(0x22778A, 0, "<f"),),
        # cmp eax, imm8; jae 0x2276a5 after the stock vehicle count read.
        "team_vehicle_cap": (Operand(0x227570, 4, "<b", "83 F8"),),
    },
    "mortar_nerf": {
        # The deployment cap and the native min/count used for reporting must agree.
        "team_limit": (Operand(0x11DC02, 1, "<I", "B9"), Operand(0x11E25A, 1, "<I", "BB"),
                       Operand(0x11E262, 2, "<b", "83 F8")),
        "dismount_cooldown_ticks": (Operand(0x227B1D, 2, "<I", "48 05"),),
        "failed_deploy_cooldown_ticks": (Operand(0x11DAF2, 2, "<I", "48 05"),),
        "poll_interval_ticks": (Operand(0x11DB4F, 3, "<b", "48 83 C2"),),
        "post_shot_ticks": (Operand(0x8E715, 3, "<b", "48 83 C0"),),
        "no_discharge_retry_ticks": (Operand(0x8EDC9, 3, "<b", "48 8D 46"),),
    },
    "aircraft_anti_aa": {
        "aa_acquisition_range_m": (Operand(0x227BDB, 0, "<f"),),
        "aa_priority_bonus": (Operand(0x227BDB, 4, "<f"),),
    },
    "dynamic_deploy": {
        "near_best_ratio": (Operand(0x227A02, 0, "<f"),),
        "crowding_weight": (Operand(0x227A02, 4, "<f"),),
        "crowding_cap": (Operand(0x227A02, 8, "<f"),),
    },
    "fixed_weapons": {
        "no_target_approach_m": (Operand(0x227A80, 18, "<f", "41 B8", squared=True),),
        "standby_hold_m": (Operand(0x227AA8, 17, "<f", "41 B8", squared=True),),
        "max_height_diff_m": (Operand(0x227ACF, 18, "<f", "B8"),),
    },
    "stuck_recovery": {
        "sample_seconds": (Operand(0x227DF0, 32, "<f"),),
        "min_progress_m": (Operand(0x227DF0, 36, "<f"),),
        "total_stall_seconds": (Operand(0x227DF0, 40, "<f"),),
        "obstruction_retry_ticks": (Operand(0xE9492, 3, "<b", "48 83 C0"),),
        "vault_fail_repath_ticks": (Operand(0xF51C2, 1, "<I", "BA"),),
    },
    "vault_optimization": {
        "low_motion_trigger_seconds": (Operand(0x227E7C, 0, "<f"),),
        "low_probe_height_m": (Operand(0x227E7C, 4, "<f"),),
        "low_motion_step_m": (Operand(0x227E7C, 8, "<f"),),
        "candidate_min_height_m": (Operand(0x227E7C, 12, "<f"),),
        "candidate_max_height_m": (Operand(0x227E7C, 16, "<f"),),
        "success_cooldown_ticks": (Operand(0xF5165, 1, "<I", "B9"),),
        "probe_retry_ticks": (Operand(0xF5AFD, 3, "<b", "48 83 C1"),),
    },
}
GRENADE_CONSTANTS = {36: 0x273570, 38: 0x273574, 40: 0x229158, 50: 0x273588}
GRENADE_DISTANCE = {0x11CF43: bytes.fromhex("0F 2F 35"), 0x11D219: bytes.fromhex("F3 44 0F 10 0D")}
OPTIONAL_ROWS = {
    "grenades": {"contact_mode": ("fast", "stock", (0x11D2D5, 0x11D2CB))},
    "support": {"remove_heal_score_bias": (True, False, (0x11EFED,))},
    "mortar_nerf": {"disable_auto_refill": (True, False, (0x8E74A,))},
    "fixed_weapons": {"allow_heavy_mg": (True, False, (0x6C9D4, 0x6CC15, 0xD23BE, 0x83DC0))},
    "stuck_recovery": {"prefer_lateral_detour": (True, False, (0x13DD3C, 0x13DD47))},
}


def _tokens(value):
    if not isinstance(value, str) or not BYTE_LIST.fullmatch(value.strip(" \t")):
        raise ConfigError("expected two-digit hex bytes or ?? wildcards separated by spaces or commas")
    return re.split(r"[ \t,]+", value.strip(" \t").upper())


def _row_key(row):
    return tuple(_tokens(row[key]) for key in ("expect", "bytes"))


def _index_rows(rows):
    index, lengths, errors = {}, {}, []
    if len(rows) > 512:
        errors.append("patch table exceeds the proxy limit of 512 rows")
    for line, row in enumerate(rows, 1):
        try:
            if not isinstance(row, dict) or not isinstance(row.get("rva"), str) or not RVA.fullmatch(row["rva"]):
                raise ConfigError("invalid RVA (expected 0x followed by 1–8 hex digits)")
            rva = int(row["rva"], 16)
            expect, replacement = _row_key(row)
            if not 1 <= len(expect) == len(replacement) <= 96:
                raise ConfigError("EXPECT and BYTES must have the same length in 1..96")
            if rva + len(expect) > 2**32:
                raise ConfigError("row goes past the 32-bit RVA space")
            if rva <= CAVE_END and rva + len(expect) > CAVE_START:
                if rva < CAVE_START or rva + len(expect) > CAVE_END + 1:
                    raise ConfigError("row crosses the mapped code-cave boundary")
                if expect != ["00"] * len(expect):
                    raise ConfigError("code-cave rows must expect zero-filled stock bytes")
            why = row.get("why", "")
            if not isinstance(why, str) or re.search(r"[\x00-\x1f\x7f]", why):
                raise ConfigError("comment contains an invalid character")
            safe_row = dict(rva=rva_text(rva), expect=" ".join(expect), bytes=" ".join(replacement), why=why)
            if len(_patch_line(safe_row).encode("utf-8")) > 1020:
                raise ConfigError("row exceeds the proxy line buffer")
            if rva in index:
                raise ConfigError(f"duplicate and overlapping RVA {rva_text(rva)}")
            index[rva] = safe_row
            lengths[rva] = len(expect)
        except (ConfigError, KeyError) as exc:
            errors.append(f"row {line}: {exc}")
    end = 0
    for rva in sorted(lengths):
        if rva < end:
            errors.append(f"overlapping row at {rva_text(rva)}")
        end = max(end, rva + lengths[rva])
    return index, lengths, errors


def _patch_line(row):
    return f'{row["rva"]} | {row["expect"]} | {row["bytes"]} | {row.get("why", "")}'


def _encode_module(module, settings, canonical):
    if not settings["enabled"]:
        return {}
    omit = {rva for key, (on, _, rvas) in OPTIONAL_ROWS.get(module, {}).items()
            if settings[key] != on for rva in rvas}
    encoded = {rva: bytearray.fromhex(row["bytes"]) for rva, row in canonical.items() if rva not in omit}
    for key, operands in OPERANDS.get(module, {}).items():
        for operand in operands:
            offset = operand.offset
            encoded[operand.rva][offset:offset + operand.size] = operand.encode(settings[key])
    if module == "grenades":
        target = GRENADE_CONSTANTS[settings["max_distance_m"]]
        for rva, opcode in GRENADE_DISTANCE.items():
            disp = target - (rva + len(opcode) + 4)
            encoded[rva] = opcode + struct.pack("<i", disp)
    return {rva: hex_bytes(data) for rva, data in encoded.items()}


def _verify_baseline():
    groups = _canonical_groups()
    snapshot = _baseline()
    counts = {module: len(rows) for module, rows in groups.items()}
    if snapshot["version"] != "v3.5" or counts != snapshot["modules"] or sum(counts.values()) != 113:
        raise RuntimeError("invalid v3.5 baseline partition")
    _, _, errors = _index_rows(baseline_rows())
    if errors:
        raise RuntimeError("invalid v3.5 baseline: " + "; ".join(errors))
    for module, rows in groups.items():
        for operands in OPERANDS.get(module, {}).values():
            for operand in operands:
                raw = bytes.fromhex(rows[operand.rva]["bytes"])
                prefix = bytes.fromhex(operand.prefix)
                if (operand.offset + operand.size > len(raw) or
                        raw[operand.offset-len(prefix):operand.offset] != prefix):
                    raise RuntimeError(f"operand signature mismatch at {rva_text(operand.rva)}")
        encoded = _encode_module(module, dict(enabled=True, **defaults(PARAMETERS[module])), rows)
        if encoded != {rva: row["bytes"] for rva, row in rows.items()}:
            raise RuntimeError(f"default operands do not reproduce {module}")


def _load_extensions():
    extensions = {}
    occupied = baseline_rows()
    for path in sorted((PATCHES / "extensions").glob("*.json")):
        try:
            spec = read_json(path)
            if not isinstance(spec, dict):
                raise ConfigError("extension must be an object")
            extension_id = spec.get("id", path.stem)
            if not isinstance(extension_id, str) or not ID.fullmatch(extension_id) or extension_id in extensions:
                raise ConfigError("invalid or duplicate extension ID")
            rows = spec.get("patches")
            if not isinstance(rows, list) or not rows:
                raise ConfigError("patches must be a nonempty array")
            parsed, _, errors = _index_rows(occupied + rows)
            if errors:
                raise ConfigError(*errors)
            requires = spec.get("requires_modules", [])
            if not isinstance(requires, list) or any(not isinstance(name, str) or name not in PARAMETERS for name in requires):
                raise ConfigError("requires_modules must contain known module IDs")
            required_rows = spec.get("requires_rows", [])
            if not isinstance(required_rows, list) or any(
                not isinstance(addr, str) or not RVA.fullmatch(addr) or int(addr, 16) not in parsed
                for addr in required_rows
            ):
                raise ConfigError("requires_rows must contain known, allocated patch RVAs")
            title, description = spec.get("title", extension_id), spec.get("description", "")
            if not isinstance(title, str) or not isinstance(description, str):
                raise ConfigError("title and description must be strings")
            enabled = spec.get("default", False)
            if not isinstance(enabled, bool):
                raise ConfigError("default must be a boolean")
            extensions[extension_id] = dict(id=extension_id, title=title, description=description, default=enabled,
                                            status="available", requires_modules=requires,
                                            requires_rows=[rva_text(int(addr, 16)) for addr in required_rows],
                                            patches=[parsed[int(row["rva"], 16)] for row in rows])
            occupied += rows
        except (OSError, ValueError) as exc:
            raise ConfigError(f"extension {path.name}: {exc}") from exc
    return extensions


def default_config(extensions=None):
    if extensions is None:
        extensions = _load_extensions()
    return {
        "modules": {name: dict(enabled=True, **defaults(fields)) for name, fields in PARAMETERS.items()},
        "spot": defaults(SPOT_PARAMETERS),
        "rules": defaults(RULE_PARAMETERS),
        "elite_kits": defaults(ELITE_PARAMETERS),
        "tweak_operations": defaults(TWEAK_OPERATIONS_PARAMETERS),
        "conquest": defaults(CONQUEST_PARAMETERS),
        "performance": defaults(PERFORMANCE_PARAMETERS),
        "aircraft": defaults(AIRCRAFT_PARAMETERS),
        "respawn": defaults(RESPAWN_PARAMETERS),
        "diagnostics": defaults(COMBAT_DIAGNOSTICS),
        "vehicle_claims": defaults(VEHICLE_CLAIM_PARAMETERS),
        "bot_names": None,
        "mod_config": _normalize_mod({}),
        "map_list": {"mode": None},
        "operations": defaults(OPERATIONS_PARAMETERS),
        "weapon_extensions": {key: True for key, entry in extensions.items() if entry["default"]},
        "mortar_enabled": True,
    }


def _object(value, allowed, path):
    if not isinstance(value, dict):
        raise ConfigError(f"{path} must be an object")
    unknown = value.keys() - allowed
    if unknown:
        raise ConfigError(f"{path} has {len(unknown)} unknown key(s)")
    return value


def _check_field(value, spec, path):
    kind = spec["type"]
    if kind == "elite_classes":
        if not isinstance(value, str):
            raise ConfigError("精英兵职业名单须为字符串。")
        selected = {_elite_token(token) for token in re.findall(r"[^, \t]+", value)}
        if selected - {key.lower() for key in ELITE_CLASSES}:
            raise ConfigError("精英兵职业名单包含不支持的职业。")
        return ",".join(key for key in ELITE_CLASSES if key.lower() in selected)
    if kind in ("weapon_ids", "gadget_ids"):
        if value == "":
            return ""
        limit = MAX_BANNED_WEAPONS if kind == "weapon_ids" else MAX_BANNED_GADGETS
        noun = "禁用武器" if kind == "weapon_ids" else "禁用道具"
        ids = [s.strip(" \t") for s in value.split(",")] if isinstance(value, str) else []
        if not 1 <= len(ids) <= limit or not all(re.fullmatch(r"[A-Za-z0-9_-]{1,63}", s) for s in ids):
            raise ConfigError(
                f"{noun}须填写 1–{limit} 个以英文逗号分隔的资源标识，"
                "每项限 63 个字母、数字、连字符或下划线。")
        return ",".join(dict.fromkeys(ids))
    valid = {
        "bool": lambda: type(value) is bool,
        "int": lambda: type(value) is int and (
            ("stock" in spec and value == spec["stock"]) or spec["min"] <= value <= spec["max"]),
        "float": lambda: type(value) in (int, float) and spec["min"] <= value <= spec["max"],
        "enum": lambda: any(type(value) is type(item) and value == item for item in spec["choices"]),
    }[kind]()
    if valid and "step" in spec and not math.isclose(value / spec["step"], round(value / spec["step"]), abs_tol=1e-6):
        raise ConfigError(f'{path} 请按 {spec["step"]} 的步长输入。')
    if not valid:
        detail = f'{spec["min"]}..{spec["max"]}' if "min" in spec else spec.get("choices", kind)
        raise ConfigError(f"{path} must be {kind} ({detail})")
    return float(value) if kind == "float" else value


def _normalize_fields(value, specs, path):
    _object(value, specs.keys(), path)
    return {key: _check_field(value.get(key, spec["default"]), spec, f"{path}.{key}")
            for key, spec in specs.items()}


def _normalize_module(module, settings):
    fields = PARAMETERS[module]
    if module == "vault_optimization" and isinstance(settings, dict):
        minimum = settings.get("candidate_min_height_m", fields["candidate_min_height_m"]["default"])
        maximum = settings.get("candidate_max_height_m", fields["candidate_max_height_m"]["default"])
        if type(minimum) in (int, float) and type(maximum) in (int, float) and minimum >= maximum:
            raise ConfigError("modules.vault_optimization.candidate_min_height_m must be less than candidate_max_height_m")
    return _normalize_fields(settings, {"enabled": boolean(True, ""), **fields}, f"modules.{module}")


def _normalize_mod(value):
    base = {"bots": None, "match_mode": None, "bots_switches": dict.fromkeys(BOT_SWITCHES), **dict.fromkeys(ALL_MOD_FIELDS)}
    mod = _object(value, base.keys(), "mod_config")
    bots = mod.get("bots")
    if bots is not None:
        _check_field(bots, integer(0, 0, 255, ""), "mod_config.bots")
    switches = _object(mod.get("bots_switches", {}), base["bots_switches"].keys(), "mod_config.bots_switches")
    for key, enabled in switches.items():
        if enabled is not None:
            _check_field(enabled, boolean(False, ""), f"mod_config.bots_switches.{key}")
    if all(mod.get(key) == 0 for key in CLASS_WEIGHTS):
        raise ConfigError("至少保留一个权重大于 0 的步兵兵种。")
    mode = mod.get("match_mode")
    if mode is not None and (not isinstance(mode, str) or not MODE.fullmatch(mode)):
        raise ConfigError("mod_config.match_mode must be a game mode identifier")
    return dict(bots=bots, match_mode=mode, bots_switches=base["bots_switches"] | switches,
                **{key: None if mod.get(key) is None else _check_field(mod[key], spec, f"mod_config.{key}")
                   for key, spec in ALL_MOD_FIELDS.items()})


def normalize_names(names):
    if names is None:
        return None
    if isinstance(names, str):
        names = names.split("\n")
    if not isinstance(names, list):
        raise ConfigError("人机名单需每行一个名字。")
    unique = {}
    for line, item in enumerate(names, 1):
        if not isinstance(item, str):
            raise ConfigError("人机名字须为文本。")
        name = item.strip(" \t\r")
        if not name:
            continue
        if not name.isprintable() or len(name.encode("utf-8")) > 23:
            raise ConfigError(f"第 {line} 行名字含控制字符或超过 23 个 UTF-8 字节。")
        unique.setdefault(name.casefold(), name)
    if len(unique) > 255:
        raise ConfigError("去重后最多保留 255 个人机名字。")
    return list(unique.values())


def _normalize_map_list(value):
    entry = _object(value, {"mode"}, "map_list")
    mode = entry.get("mode")
    if mode is not None and (not isinstance(mode, str) or not MODE.fullmatch(mode)):
        raise ConfigError("map_list.mode must be a game mode identifier")
    return {"mode": mode}


def normalize_config(config, extensions=None):
    if extensions is None:
        extensions = _load_extensions()
    base = default_config(extensions)
    _object(config, base.keys(), "config")
    modules = _object(config.get("modules", {}), PARAMETERS.keys(), "modules")
    normalized = {}
    for name in PARAMETERS:
        settings = _normalize_module(name, modules.get(name, {}))
        # Store floats at the same precision that can be recovered from the compiled image.
        for key, operands in OPERANDS.get(name, {}).items():
            operand = operands[0]
            if operand.fmt == "<f":
                data = bytes(operand.offset) + operand.encode(settings[key])
                settings[key] = operand.decode(data)
        normalized[name] = settings
    selected = _object(config.get("weapon_extensions", base["weapon_extensions"]), extensions.keys(), "weapon_extensions")
    chosen = {}
    for key, value in selected.items():
        if _check_field(value, boolean(False, ""), f"weapon_extensions.{key}"):
            missing = [name for name in extensions[key]["requires_modules"] if not normalized[name]["enabled"]]
            if missing:
                raise ConfigError(f"weapon_extensions.{key} requires {', '.join(missing)}")
            chosen[key] = True
    rules = _normalize_fields(config.get("rules", {}), RULE_PARAMETERS, "rules")
    if all(rules[key] or not rules[key.replace("ban_", "class_weight_")] for key in INFANTRY_BANS):
        raise ConfigError("至少保留一个可部署的 AI 步兵兵种。")
    return dict(mortar_enabled=_check_field(config.get("mortar_enabled", True), boolean(True, ""), "mortar_enabled"), modules=normalized, spot=_normalize_fields(config.get("spot", {}), SPOT_PARAMETERS, "spot"),
                rules=rules, elite_kits=_normalize_fields(config.get("elite_kits", {}), ELITE_PARAMETERS, "elite_kits"),
                tweak_operations=_normalize_fields(config.get("tweak_operations", {}), TWEAK_OPERATIONS_PARAMETERS, "tweak_operations"),
                conquest=_normalize_fields(config.get("conquest", {}), CONQUEST_PARAMETERS, "conquest"),
                performance=_normalize_fields(config.get("performance", {}), PERFORMANCE_PARAMETERS, "performance"),
                aircraft=_normalize_fields(config.get("aircraft", {}), AIRCRAFT_PARAMETERS, "aircraft"),
                respawn=_normalize_fields(config.get("respawn", {}), RESPAWN_PARAMETERS, "respawn"),
                diagnostics=_normalize_fields(config.get("diagnostics", {}), COMBAT_DIAGNOSTICS, "diagnostics"),
                vehicle_claims=_normalize_fields(config.get("vehicle_claims", {}), VEHICLE_CLAIM_PARAMETERS, "vehicle_claims"),
                operations=_normalize_fields(config.get("operations", {}), OPERATIONS_PARAMETERS, "operations"),
                mod_config=_normalize_mod(config.get("mod_config", {})), bot_names=normalize_names(config.get("bot_names")),
                map_list=_normalize_map_list(config.get("map_list", {})), weapon_extensions=chosen)


def _compile(config, extensions):
    changes = {}
    for module, rows in _canonical_groups().items():
        changes.update(_encode_module(module, config["modules"][module], rows))
    rows = []
    for row in baseline_rows():
        rva = int(row["rva"], 16)
        if rva in changes:
            rows.append(dict(row, bytes=changes[rva]))
    for key, ext in extensions.items():
        if config["weapon_extensions"].get(key):
            rows.extend(row.copy() for row in ext["patches"])
    return rows


def compile_patches(config):
    extensions = _load_extensions()
    rows = _compile(normalize_config(config, extensions), extensions)
    checked = validate_patch_table(rows, extensions)
    if checked["errors"]:
        raise ConfigError(*checked["errors"])
    return rows


def _decode_module(module, canonical, index):
    settings = dict(enabled=False, **defaults(PARAMETERS[module]))
    present = index.keys() & canonical.keys()
    if not present:
        return settings
    settings["enabled"] = True
    optional = {rva for _, _, rvas in OPTIONAL_ROWS.get(module, {}).values() for rva in rvas}
    missing = canonical.keys() - present - optional
    if missing:
        addresses = ", ".join(map(rva_text, sorted(missing)))
        raise ConfigError(f"{module}: incomplete atomic group; missing {addresses}")
    for rva in present:
        if index[rva]["expect"] != canonical[rva]["expect"]:
            raise ConfigError(f"{module}: EXPECT mismatch at {rva_text(rva)}")
    for key, (on, off, rvas) in OPTIONAL_ROWS.get(module, {}).items():
        active = [rva for rva in rvas if rva in index and index[rva]["bytes"] != index[rva]["expect"]]
        if active and len(active) != len(rvas):
            raise ConfigError(f"{module}.{key}: optional rows must be enabled or restored together")
        settings[key] = on if active else off
    for key, operands in OPERANDS.get(module, {}).items():
        operand = operands[0]
        row = index[operand.rva]
        if len(_tokens(row["bytes"])) != len(_tokens(canonical[operand.rva]["bytes"])) or "??" in row["bytes"]:
            raise ConfigError(f"{module}.{key}: invalid operand bytes at {row['rva']}")
        settings[key] = operand.decode(bytes.fromhex(row["bytes"]))
    if module == "grenades":
        rva = 0x11CF43
        raw = index[rva]["bytes"]
        if len(_tokens(raw)) != 7 or "??" in raw:
            raise ConfigError("grenades.max_distance_m: invalid distance instruction")
        target = rva + 7 + struct.unpack_from("<i", bytes.fromhex(raw), 3)[0]
        reversed_targets = {address: distance for distance, address in GRENADE_CONSTANTS.items()}
        if target not in reversed_targets:
            raise ConfigError("grenades.max_distance_m: unrecognized RIP-relative constant")
        settings["max_distance_m"] = reversed_targets[target]
    settings = _normalize_module(module, settings)
    # Re-encode and compare every byte. This checks all immutable opcodes, rel32
    # hooks/pool consumers (including cave-internal edges), and shared operands.
    encoded = _encode_module(module, settings, canonical)
    for rva in present:
        expected = encoded.get(rva, canonical[rva]["expect"])
        if index[rva]["bytes"] != expected:
            raise ConfigError(f"{module}: unexpected replacement at {rva_text(rva)}")
    return settings


def _decode_table(index, extensions):
    modules, selected, allowed, errors = {}, {}, set(), []
    for name, canonical in _canonical_groups().items():
        allowed.update(canonical)
        try:
            modules[name] = _decode_module(name, canonical, index)
        except ConfigError as exc:
            errors.extend(exc.errors)
    for key, spec in extensions.items():
        expected = {int(row["rva"], 16): row for row in spec["patches"]}
        allowed.update(expected)
        present = expected.keys() & index.keys()
        if not present:
            continue
        selected[key] = True
        if present != expected.keys() or any(_row_key(index[rva]) != _row_key(expected[rva]) for rva in present):
            errors.append(f"{key}: extension patch group is incomplete or modified")
        missing = [name for name in spec["requires_modules"] if not modules.get(name, {}).get("enabled")]
        if missing:
            errors.append(f"{key}: extension requires {', '.join(missing)}")
        absent = [addr for addr in spec["requires_rows"] if int(addr, 16) not in index]
        if absent:
            errors.append(f"{key}: extension requires rows {', '.join(absent)}")
    for rva in sorted(index.keys() - allowed):
        errors.append(f"unrecognized patch row at {rva_text(rva)}")
    return modules, selected, errors


def _cave_map(lengths, extensions):
    owners = {int(row["rva"], 16): row["module"] for row in _baseline()["patches"]}
    for key, spec in extensions.items():
        owners.update({int(row["rva"], 16): key for row in spec["patches"]})

    def segment(start, end, **extra):
        return dict(start_rva=rva_text(start), end_rva=rva_text(end - 1), size=end - start, **extra)

    allocations, free = [], []
    cursor = CAVE_START
    for rva in sorted(lengths):
        if not CAVE_START <= rva <= CAVE_END:
            continue
        if cursor < rva:
            free.append(segment(cursor, rva))
        end = rva + lengths[rva]
        allocations.append(segment(rva, end, module=owners.get(rva)))
        cursor = max(cursor, end)
    if cursor <= CAVE_END:
        free.append(segment(cursor, CAVE_END + 1))
    available = sum(gap["size"] for gap in free)
    return segment(CAVE_START, CAVE_END + 1, used_bytes=CAVE_END + 1 - CAVE_START - available,
                   free_bytes=available, allocations=allocations, free_gaps=free)


def validate_patch_table(rows, extensions=None):
    if extensions is None:
        extensions = _load_extensions()
    index, lengths, errors = _index_rows(rows)
    if not errors:
        _, _, errors = _decode_table(index, extensions)
    return dict(valid=not errors, errors=errors, row_count=len(rows), cave_map=_cave_map(lengths, extensions))


def _parse_patch_text(text):
    rows, dormant = [], {}
    for number, line in enumerate(text.splitlines(), 1):
        line = line.strip()
        if line.startswith(PARAM_COMMENT):
            try:
                hint = json.loads(line[len(PARAM_COMMENT):])
                _object(hint, PARAMETERS.keys(), "dormant parameters")
                if dormant.keys() & hint.keys():
                    raise ConfigError("duplicate dormant parameter record")
                dormant.update(hint)
            except ValueError as exc:
                raise ConfigError(f"patch text line {number}: {exc}") from exc
        elif line and not line.startswith(("#", ";")):
            parts = line.split("|", 3)
            if len(parts) < 3:
                raise ConfigError(f"patch text line {number}: expected RVA | EXPECT | BYTES")
            rows.append(dict(zip(("rva", "expect", "bytes", "why"), (part.strip() for part in parts))))
    return rows, dormant


def parse_patch_text(text):
    return _parse_patch_text(text)[0]


def _line_ending(path):
    # The checkout can use either LF or CRLF regardless of the host platform.
    try:
        with path.open("rb") as handle:
            first_line = handle.readline(1024)
    except OSError:
        return os.linesep
    if first_line.endswith(b"\r\n"):
        return "\r\n"
    return "\n" if first_line.endswith(b"\n") else os.linesep


def format_patch_text(rows, config=None):
    line_ending = _line_ending(PATCHES / PATCH_FILE)
    snapshot = _baseline()
    layout = snapshot["text_layout"]
    # The original snapshot records which upstream mod these bytes target.
    target = layout["0"][0].partition(" / ")[0].removeprefix("# ").removeprefix("Target ")
    header = f"# Target {target} / patch baseline {snapshot['version']} / {len(rows)} entries: RVA | EXPECT | BYTES | WHY"
    if rows == baseline_rows():
        # Keep the section headings and row order on a full reset.
        lines = []
        for index, row in enumerate(rows):
            lines.extend(layout.get(str(index), ()))
            lines.append(_patch_line(row))
        lines.extend(layout.get(str(len(rows)), ()))
        lines[0] = header
        return line_ending.join([*lines, ""])
    lines = [header]
    if config:
        for name, fields in PARAMETERS.items():
            settings = config["modules"][name]
            if not settings["enabled"]:
                stored = {key: settings[key] for key, spec in fields.items() if settings[key] != spec["default"]}
                if stored:
                    lines.append(PARAM_COMMENT + json.dumps({name: stored}, separators=(",", ":"), allow_nan=False))
    return line_ending.join([*lines, "", *(_patch_line(row) for row in rows), ""])


INI_SECTION = re.compile(r"[ \t]*\[([^\]\r\n]+)\][ \t]*(?:[;#].*)?")
INI_ASSIGN = re.compile(r"([ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*=[ \t]*)([^;#]*)(.*)")
INTEGER_TEXT = re.compile(r"[+-]?[0-9]+")
WINDOWS_INT = re.compile(r"([+-]?(?:0[xX][0-9a-fA-F]+|[0-9]+))")


def _ini_lines(text, allowed=None):
    section = ""
    for index, line in enumerate(text.splitlines(keepends=True)):
        body = line.rstrip("\r\n")
        if index == 0:
            body = body.removeprefix("\ufeff")
        if match := INI_SECTION.fullmatch(body):
            section = match[1].strip().casefold()
            yield section, None, True
        elif allowed is None or (section in allowed and "=" in body
                                 and body[:body.index("=")].strip().casefold() in allowed[section]):
            yield section, INI_ASSIGN.fullmatch(body), False
        else:
            yield section, None, False


def _unquote(value):
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
        return value[1:-1]
    return value


def _win32_uint(value, default=0):
    match = WINDOWS_INT.match(_unquote(value).lstrip())
    if not match:
        return default
    token = match[1]
    base = 16 if token.lstrip("+-").lower().startswith("0x") else 10
    return int(token, base) % 2**32 if len(token) <= 32 else default


def _win32_int(value):
    return _win32_uint(value) == 1


def _elite_token(token):
    name = token.strip().casefold()
    return "sentrysmg" if name == "villarperosa" else name


def _elite_classes(value):
    if len(value.encode("utf-16-le", errors="surrogatepass")) >= 255 * 2:
        return ""
    names = {_elite_token(token) for token in value.split(",")}
    return ",".join(name for name in ELITE_CLASSES if name.casefold() in names)


def parse_spot_ini(text):
    spot = defaults(SPOT_PARAMETERS) | {"enable_auto_spot": False}
    seen = set()
    for section, match, _ in _ini_lines(text):
        if section != "bf1bot" or not match:
            continue
        key = match[2].lower()
        if key not in spot or key in seen:
            continue
        seen.add(key)
        value = _unquote(match[3])
        if key == "enable_auto_spot":
            spot[key] = _win32_int(value)
        elif INTEGER_TEXT.fullmatch(value) and len(value) < 63:
            spec = SPOT_PARAMETERS[key]
            spot[key] = max(spec["min"], min(spec["max"], int(value)))
    return spot


def format_spot_ini(spot):
    lines = ["[bf1bot]", "; Optional integer overrides use the shown v3.3 defaults when omitted."]
    for key, spec in SPOT_PARAMETERS.items():
        if key == "enable_auto_spot":
            lines.append("; Missing enable_auto_spot is treated as 0 by the proxy.")
        else:
            lines.append(f'; default {spec["default"]}, range {spec["min"]}..{spec["max"]}')
        lines.append(f"{key}={int(spot[key])}")
    return "\n".join(lines) + "\n"


def parse_mod_config(text):
    """Only interpret allowlisted gameplay assignments."""
    config = _normalize_mod({})
    switches = {key.casefold(): key for key in BOT_SWITCHES}
    tokens = {"1": True, "0": False, "true": True, "false": False, "on": True, "off": False,
              "yes": True, "no": False}
    seen = set()
    extra = {key.casefold(): key for key in ALL_MOD_FIELDS}
    for section, match, _ in _ini_lines(text, GAME_KEYS):
        if not match:
            continue
        key, value = match[2].casefold(), _unquote(match[3])
        if (section, key) in seen:
            continue
        seen.add((section, key))
        if section == "match" and key == "mode" and MODE.fullmatch(value):
            config["match_mode"] = value
        elif section == "bots" and key == BOT_COUNT_KEY.casefold() and re.fullmatch(r"[0-9]{1,3}", value):
            if int(value) <= 255:
                config["bots"] = int(value)
        elif section == "bots" and key in switches:
            config["bots_switches"][switches[key]] = tokens.get(value.casefold())
        elif key in extra:
            name = extra[key]
            if ALL_MOD_FIELDS[name]["type"] == "bool":
                config[name] = tokens.get(value.casefold())
            elif name in ("banned_weapons", "banned_gadgets"):
                config[name] = _check_field(value, TEST5_LOADOUT[name], name)
            elif ALL_MOD_FIELDS[name]["type"] == "enum":
                config[name] = _check_field(value.casefold(), ALL_MOD_FIELDS[name], name)
            elif name in OFFLINE_FIELDS:
                spec = OFFLINE_FIELDS[name]
                if not re.fullmatch(r"\d+(?:\.\d+)?", value):
                    raise ConfigError(f"请检查 [OfflineAI] 下的 {name} 数值。")
                number = float(value)
                config[name] = _check_field(int(number) if spec["type"] == "int" and number.is_integer() else number, spec, name)
            elif re.fullmatch(r"[0-9]{1,3}", value) and int(value) <= ALL_MOD_FIELDS[name]["max"]:
                config[name] = int(value)
    return config


def update_mod_config(text, mod_config, *, upstream=V03):
    """Only explicit, supported assignments are eligible for replacement."""
    mod = _normalize_mod(mod_config)
    current = parse_mod_config(text)
    allowed = GAME_KEYS_BY_VERSION[upstream]
    if mod["match_mode"] is not None and mod["match_mode"] != current["match_mode"]:
        text = _update_ini_section(text, {}, "match", {"mode": ("Mode", mod["match_mode"])},
                                   header="Match", allowed=GAME_KEYS)
    bots = {}
    if mod["bots"] is not None and mod["bots"] != current["bots"]:
        bots[BOT_COUNT_KEY.casefold()] = (BOT_COUNT_KEY, str(mod["bots"]))
    bots.update({key.casefold(): (key, str(int(val))) for key, val in mod["bots_switches"].items()
                 if val is not None and key.casefold() in allowed["bots"] and val != current["bots_switches"][key]})
    for key in ("Squad", "AimErrorPercent", "MaxVehicleCrewPerTeam"):
        if key.casefold() in allowed["bots"] and mod[key] is not None and mod[key] != current[key]:
            bots[key.casefold()] = (key, str(mod[key]))
    text = _update_ini_section(text, {}, "bots", bots, allowed=GAME_KEYS)
    for section, key in (("Player", "UnlockAll"), ("Network", "Enable60Hz"), ("Match", "UseDedicatedServer")):
        if key.lower() in allowed.get(section.lower(), ()) and mod[key] is not None and mod[key] != current[key]:
            text = _update_ini_section(text, {}, section.lower(), {key.lower(): (key, str(int(mod[key])))},
                                       header=section, allowed=GAME_KEYS)
    if "offlineai" in allowed:
        if any(mod[k] is not None for k in CLASS_WEIGHTS) and all(
                (mod[k] if mod[k] is not None else current[k]) == 0 for k in CLASS_WEIGHTS):
            raise ConfigError("合并现有配置后，四个兵种的权重不能全部为 0。")
        changes = {k.lower(): (k, mod[k] if isinstance(mod[k], str) else format(mod[k], "g")) for k in OFFLINE_FIELDS
                   if mod[k] is not None and mod[k] != current[k]}
        text = _update_ini_section(text, {}, "offlineai", changes, header="OfflineAI", allowed=GAME_KEYS)
    return text


def parse_map_list(text):
    """Return the first rotation mode independently of config.txt [Match]."""
    for line in text.splitlines():
        body = line.strip()
        if not body or body.startswith(("#", ";", "//")):
            continue
        match = MAP_LINE.fullmatch(body)
        if match:
            return {"mode": match["mode"]}
    return {"mode": None}


def update_map_list(text, map_list):
    """Rewrite the mode field of every map entry, leaving level and repeat count alone."""
    mode = _normalize_map_list(map_list)["mode"]
    if mode is None:
        return text
    lines = text.splitlines(keepends=True)
    for index, line in enumerate(lines):
        body = line.rstrip("\r\n")
        stripped = body.strip()
        if not stripped or stripped.startswith(("#", ";", "//")):
            continue
        match = MAP_LINE.fullmatch(body)
        if match:
            start, end = match.span("mode")
            lines[index] = line[:start] + mode + line[end:]
    return "".join(lines)


def parse_operations(text):
    """Read the original mod's [Operations] ticket overrides. -1 keeps the stock value."""
    values = defaults(OPERATIONS_PARAMETERS)
    seen = set()
    for section, match, _ in _ini_lines(text, GAME_KEYS):
        if section != OPERATIONS_SECTION or not match:
            continue
        key = match[2].casefold()
        canonical = next((name for name in OPERATIONS_PARAMETERS if name.casefold() == key), None)
        if canonical is None or canonical in seen:
            continue
        seen.add(canonical)
        value = _unquote(match[3]).strip()
        spec = OPERATIONS_PARAMETERS[canonical]
        if INTEGER_TEXT.fullmatch(value) and len(value) <= 9:
            number = int(value)
            if number == spec.get("stock") or spec["min"] <= number <= spec["max"]:
                values[canonical] = number
    return values


# A synthetic, fully populated section so previews always show the effective values.
OPERATIONS_PREVIEW = f"[{OPERATIONS_HEADER}]\n" + "".join(
    f"{key}={spec['default']}\n" for key, spec in OPERATIONS_PARAMETERS.items())
# Stand-in for game_dir/MapList.txt when only the mode is being previewed.
MAP_PREVIEW = "Levels/MP/MP_Amiens/MP_Amiens;Conquest0;1\n"


def update_operations(text, operations, *, reset_existing=True, keys=None):
    """Edit the [Operations] ticket overrides while leaving an untouched file alone."""
    values = _normalize_fields(operations, OPERATIONS_PARAMETERS, "operations")
    existing = {match[2].casefold() for section, match, _ in _ini_lines(text, GAME_KEYS)
                if section == OPERATIONS_SECTION and match}
    current = parse_operations(text)
    entries = {key.casefold(): (key, str(value)) for key, value in values.items()
               if (keys is None or key in keys) and current[key] != value and
               (value != OPERATIONS_PARAMETERS[key]["default"] or (reset_existing and key.casefold() in existing))}
    return _update_ini_section(text, {}, OPERATIONS_SECTION, entries, header=OPERATIONS_HEADER, allowed=GAME_KEYS)


def update_game_config(text, config, *, upstream=V03):
    """Apply the [Bots] switches and the [Operations] tickets in one pass."""
    return update_operations(update_mod_config(text, config["mod_config"], upstream=upstream), config["operations"],
                             keys=config["operations"] if upstream in NATIVE_VERSIONS else None)


def restore_gameplay(text, original, *, allowed=LEGACY_KEYS):
    """Restore only gameplay keys; later account changes and comments remain local and untouched."""
    source, headers = {}, set()
    for section, match, header in _ini_lines(original, allowed):
        if header:
            headers.add(section)
        if match:
            source.setdefault(section, {}).setdefault(match[2].casefold(), (match[2], _unquote(match[3])))
    lines = text.splitlines(keepends=True)
    for i, (section, match, _) in enumerate(_ini_lines(text, allowed)):
        if match and match[2].casefold() not in source.get(section, {}):
            lines[i] = match[4] + lines[i][match.end():] if match[4] else ""
    # Drop only newly created, now-empty gameplay sections; never remove unknown text.
    end = len(lines)
    for i, (section, _, header) in reversed(list(enumerate(_ini_lines(text, allowed)))):
        if header:
            if section in allowed and section not in headers and not any(lines[i+1:end]):
                lines[i] = ""
            end = i
    text = "".join(lines)
    for section, entries in source.items():
        text = _update_ini_section(text, {}, section, entries, header=section.title(), allowed=allowed)
    return text


def operations_active(operations):
    """True when any [Operations] ticket differs from the stock -1 override."""
    return any(value != OPERATIONS_PARAMETERS[key]["default"] for key, value in operations.items())


def _update_ini_section(text, root, target_section, bots, header=None, allowed=None):
    newline = (re.search(r"\r\n|\n|\r", text) or ["\n"])[0]
    bom, text = ("\ufeff", text[1:]) if text.startswith("\ufeff") else ("", text)
    lines = text.splitlines(keepends=True)
    seen_root, seen_bots = set(), set()
    first_section, bots_end, in_bots = len(lines), None, False
    for index, (section, match, is_header) in enumerate(_ini_lines(text, allowed)):
        if is_header:
            first_section = min(first_section, index)
            if in_bots and bots_end is None:
                bots_end = index
            in_bots = section == target_section
            continue
        if not match:
            continue
        key = match[2].casefold()
        if not section and key in root:
            value = root[key]
            seen_root.add(key)
        elif section == target_section and key in bots:
            value = bots[key][1]
            seen_bots.add(key)
        else:
            continue
        original_value = match[3].rstrip(" \t")
        if _unquote(original_value) != value:
            if len(original_value) >= 2 and original_value[0] == original_value[-1] and original_value[0] in "'\"":
                value = original_value[0] + value + original_value[-1]
            lines[index] = match[1] + value + match[3][len(original_value):] + match[4] + lines[index][match.end():]

    def insert(index, values):
        if values:
            if index and not lines[index - 1].endswith(("\r", "\n")):
                lines[index - 1] += newline
            lines[index:index] = [line + newline for line in values]

    new_bots = [f"{name}={value}" for key, (name, value) in bots.items() if key not in seen_bots]
    if new_bots:
        if bots_end is None and not in_bots:
            new_bots.insert(0, f"[{header or ('Bots' if target_section == 'bots' else target_section)}]")
        # Keep the leading comments of the next section with its header.
        if allowed and bots_end is not None:
            while bots_end and lines[bots_end - 1].lstrip().startswith("#"):
                bots_end -= 1
        insert(bots_end if bots_end is not None else len(lines), new_bots)
    insert(first_section, [f"{key}={value}" for key, value in root.items() if key not in seen_root])
    return bom + "".join(lines)


def update_tweaks(text, config):
    new_file = not text
    existing_keys = {(section, match[2].casefold()) for section, match, _ in _ini_lines(text) if match}
    # A gameplay preset must not switch off a capture already armed in the local INI.
    if ("diagnostics", "observe_combat") not in existing_keys:
        observe = config["diagnostics"]["observe_combat"]
        if new_file or observe:
            text = _update_ini_section(text, {}, "diagnostics", {"observe_combat": ("observe_combat", str(int(observe)))})
    support = config["modules"]["support"]
    fields = {key: (key, str(support[param])) for key, param in
              (("radius_m", "search_radius_m"), ("ammo_threshold", "ammo_reserve_threshold"))
              if new_file or ("support", key) in existing_keys or support[param] != PARAMETERS["support"][param]["default"]}
    text = _update_ini_section(text, {}, "support", fields)
    for section, specs in (("respawn", RESPAWN_PARAMETERS), ("vehicle_claims", VEHICLE_CLAIM_PARAMETERS), ("conquest", CONQUEST_PARAMETERS)):
        fields = {key: (key, str(int(value) if isinstance(value, bool) else value))
                  for key, value in config[section].items()
                  if new_file or (section, key) in existing_keys or value != specs[key]["default"]}
        text = _update_ini_section(text, {}, section, fields)
    values = {"enabled": int(config["mortar_enabled"]),
              "post_shot_ticks": config["modules"]["mortar_nerf"]["post_shot_ticks"]}
    text = _update_ini_section(text, {}, "mortar", {k: (k, str(v)) for k, v in values.items()})
    for section, module, key in WEAPON_INI_PARAMETERS:
        value = config["modules"][module][key]
        if new_file or (section, key) in existing_keys or value != PARAMETERS[module][key]["default"]:
            text = _update_ini_section(text, {}, section, {key: (key, str(int(value)) if isinstance(value, bool) else str(value))})
    aircraft = {key: (key, str(value)) for key, value in config["aircraft"].items()}
    text = _update_ini_section(text, {}, "aircraft", aircraft)
    existing = {match[2].lower() for section, match, _ in _ini_lines(text) if section == "rules" and match}
    rules = {key: (key, str(int(value)) if isinstance(value, bool) else str(value)) for key, value in config["rules"].items()
             if value != RULE_PARAMETERS[key]["default"] or key in existing}
    text = _update_ini_section(text, {}, "rules", rules)
    existing = {match[2].lower() for section, match, _ in _ini_lines(text) if section == "performance" and match}
    performance = {key: (key, str(int(value)) if isinstance(value, (bool, int)) else value)
                   for key, value in config["performance"].items()
                   if key in existing or value != PERFORMANCE_PARAMETERS[key]["default"]}
    text = _update_ini_section(text, {}, "performance", performance)
    tweak_ops = {key: (key, str(int(value))) for key, value in config["tweak_operations"].items()}
    text = _update_ini_section(text, {}, "operations", tweak_ops)
    elite = config["elite_kits"]
    previous = next((_unquote(m[3]) for section, m, _ in _ini_lines(text)
                     if section == "elite_kits" and m and m[2].casefold() == "classes"), None)
    return _update_ini_section(text, {}, "elite_kits", {
        key: (key, str(int(value)) if isinstance(value, bool) else str(value))
        for key, value in elite.items() if key != "classes" or previous is None or _elite_classes(previous) != value
    })


def _read_ini(path):
    data = path.read_bytes()
    return data.decode("utf-16") if data.startswith((b"\xff\xfe", b"\xfe\xff")) else data.decode("utf-8-sig", errors="surrogateescape")


def _game_document(data, settings=None, update=None, *, allowed=GAME_KEYS):
    """Decode gameplay assignments only. Opaque lines/comments round-trip as their original bytes."""
    data = data or b""
    bom, codec = next(((b, c) for b, c in ((b"\xff\xfe","utf-16-le"), (b"\xfe\xff","utf-16-be"),
                                          (b"\xef\xbb\xbf","utf-8")) if data.startswith(b)), (b"","utf-8"))
    raw = data[len(bom):]
    wide = codec.startswith("utf-16")
    width = 2 if wide else 1
    units = [u for u, in struct.iter_unpack("<H" if codec.endswith("le") else ">H",raw[:len(raw)//2*2])] if wide else raw
    opaque, lines, section = [], [], ""

    def mark(chunk, header=None, *, comment=False):
        opaque.append(chunk)
        prefix = f"[{header}];\0H" if header else "#\0V" if comment else ";\0V"
        return f"{prefix}{len(opaque)-1}\0"

    start = 0
    while start < len(units):
        end = start
        while end < len(units) and units[end] not in (10,13):
            end += 1
        nxt = end
        if nxt < len(units) and units[nxt] == 13:
            nxt += 1
        if nxt < len(units) and units[nxt] == 10:
            nxt += 1
        body = raw[start*width:end*width]
        syntax = bytes(u if u < 128 else 255 for u in units[start:end]) if wide else body
        visible = None
        if not syntax.strip() or syntax.lstrip().startswith((b"#", b";")):
            visible = mark(body, comment=True)
        elif m := re.match(rb"[ \t]*\[([^\r\n]+?)\][ \t]*(?:[;#]|$)",syntax):
            section = next((s for s in allowed if s.encode() == m[1].strip().lower()), "other")
            visible = mark(body, section)
        elif section in allowed and (m := re.match(rb"[ \t]*([a-zA-Z_][a-zA-Z0-9_]*)[ \t]*=",syntax)):
            if m[1].decode("ascii").lower() in allowed[section]:
                comment = re.search(rb"[;#]", syntax[m.end():])
                stop = (m.end()+comment.start())*width if comment else len(body)
                visible = body[:stop].decode(codec, errors="surrogatepass" if wide else "surrogateescape")
                if comment:
                    visible += mark(body[stop:])
        lines.append((visible if visible is not None else mark(body)) + raw[end*width:nxt*width].decode(codec))
        start = nxt
    if wide and len(raw)%2:
        lines.append(mark(raw[-1:]))
    view = "".join(lines)
    if update is None:
        return view
    parts = re.split(r"(?:\[[a-z]+\];\0H|[;#]\0V)(\d+)\0", update(view, settings))
    return bom + b"".join(opaque[int(p)] if i % 2 else p.encode(codec, errors="surrogatepass" if wide else "surrogateescape")
                          for i,p in enumerate(parts))


def _read_numeric_section(text, section_name, specs, *, include_defaults=True):
    values = {}
    for section, match, _ in _ini_lines(text):
        if section != section_name or not match:
            continue
        key, raw = match[2].casefold(), _unquote(match[3]).strip()
        if key not in specs or key in values:
            continue
        spec = specs[key]
        try:
            if spec["type"] == "bool":
                # An unrecognized opt-in must never change the whole round's timing.
                value = raw.casefold() in ("1", "true")
            elif spec["type"] == "int":
                if not INTEGER_TEXT.fullmatch(raw):
                    raise ValueError
                value = int(raw, 10)
            else:
                if not re.fullmatch(r"[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?", raw):
                    raise ValueError
                value = float(raw)
            values[key] = _check_field(value, spec, f"{section_name}.{key}")
        except (ValueError, OverflowError):
            values[key] = spec["default"]
    return defaults(specs) | values if include_defaults else values


def _parse_elite_kits(text):
    elite = defaults(ELITE_PARAMETERS)
    seen_elite = set()
    for section, match, _ in _ini_lines(text):
        if section == "elite_kits" and match:
            key, value = match[2].lower(), _unquote(match[3])
            if key in ELITE_PARAMETERS and key not in seen_elite:
                if key == "classes":
                    elite[key] = _elite_classes(value)
                elif ELITE_PARAMETERS[key]["type"] == "bool":
                    elite[key] = _win32_int(value)
                else:
                    number = _win32_uint(value, ELITE_PARAMETERS[key]["default"])
                    elite[key] = min(number, ELITE_PARAMETERS[key]["max"])
                seen_elite.add(key)
    return elite


def _parse_config_from_files(patches_txt_path, spot_ini_path, mod_config_path=None, map_list_path=None):
    patches_txt_path, spot_ini_path = Path(patches_txt_path), Path(spot_ini_path)
    rows, dormant = _parse_patch_text(patches_txt_path.read_text(encoding="utf-8-sig"))
    extensions = _load_extensions()
    index, _, errors = _index_rows(rows)
    if errors:
        raise ConfigError(*errors)
    modules, selected, errors = _decode_table(index, extensions)
    if errors:
        raise ConfigError(*errors)
    for name, values in dormant.items():
        if modules[name]["enabled"]:
            raise ConfigError(f"{name}: dormant parameter metadata on enabled module")
        _object(values, PARAMETERS[name].keys(), f"dormant.{name}")
        modules[name].update(values)
    spot = parse_spot_ini(_read_ini(spot_ini_path) if spot_ini_path.is_file() else "")
    mod, operations = {}, {}
    if mod_config_path and Path(mod_config_path).is_file():
        mod_text = _game_document(Path(mod_config_path).read_bytes())
        mod = parse_mod_config(mod_text)
        operations = parse_operations(mod_text)
    map_list = {}
    if map_list_path and Path(map_list_path).is_file():
        map_list = parse_map_list(_read_ini(Path(map_list_path)))
    tweaks = patches_txt_path.with_name(TWEAK_FILE)
    mortar_enabled = True
    rules = defaults(RULE_PARAMETERS)
    tweak_operations = defaults(TWEAK_OPERATIONS_PARAMETERS)
    performance = {}
    aircraft = {}
    seen_rules = set()
    tweak_text = _read_ini(tweaks) if tweaks.is_file() else ""
    elite = _parse_elite_kits(tweak_text)
    if tweak_text:
        for section, match, _ in _ini_lines(tweak_text):
            if section == "aircraft" and match:
                key, value = match[2].lower(), _unquote(match[3])
                if key in AIRCRAFT_PARAMETERS and INTEGER_TEXT.fullmatch(value):
                    aircraft[key] = min(AIRCRAFT_PARAMETERS[key]["max"], max(AIRCRAFT_PARAMETERS[key]["min"], int(value)))
            if section == "performance" and match and match[2].lower() not in performance:
                key = match[2].lower()
                if key in PERFORMANCE_PARAMETERS and PERFORMANCE_PARAMETERS[key]["type"] == "bool":
                    performance[key] = _win32_uint(match[3], int(PERFORMANCE_PARAMETERS[key]["default"])) == 1
                    continue
                if key == "boost_priority":
                    raw = _unquote(match[3]).strip()
                    if INTEGER_TEXT.fullmatch(raw):
                        performance[key] = min(2, max(0, int(raw)))
                    continue
                if key != "prefer_vcache_or_pcores":
                    continue
                value = _unquote(match[3]).strip().lower()
                # The native reader accepts legacy boolean forms of off.
                if value in ("soft", "force", "all"):
                    mode = value
                elif not value or value == "off" or value.startswith(("0", "f", "n")):
                    mode = "off"
                else:
                    mode = "auto"
                performance["prefer_vcache_or_pcores"] = mode
            if section == "operations" and match and match[2].lower() in TWEAK_OPERATIONS_PARAMETERS:
                tweak_operations[match[2].lower()] = _win32_uint(match[3], 1) == 1
            if section == "rules" and match and match[2].lower() in RULE_PARAMETERS:
                key = match[2].lower()
                if key not in seen_rules:
                    value = _unquote(match[3])
                    spec = RULE_PARAMETERS[key]
                    if spec["type"] == "bool":
                        rules[key] = _win32_int(value)
                    elif spec["type"] == "int":
                        number = int(value) if INTEGER_TEXT.fullmatch(value) and len(value) <= 10 else spec["default"]
                        rules[key] = number if spec["min"] <= number <= spec["max"] else spec["default"]
                    elif spec["type"] == "enum":
                        rules[key] = value.lower() if value.lower() in spec["choices"] else spec["default"]
                    else:
                        rules[key] = value
                    seen_rules.add(key)
            if section != "mortar" or not match:
                continue
            key, value = match[2].lower(), _unquote(match[3])
            if key == "enabled":
                mortar_enabled = value != "0"
            elif key == "post_shot_ticks" and INTEGER_TEXT.fullmatch(value):
                modules["mortar_nerf"][key] = min(127, max(60, int(value)))
    for section, module, key in WEAPON_INI_PARAMETERS:
        modules[module].update(_read_numeric_section(tweak_text, section, {key: PARAMETERS[module][key]},
                                                     include_defaults=False))
    support_keys = {"radius_m": "search_radius_m", "ammo_threshold": "ammo_reserve_threshold"}
    for key, value in _read_numeric_section(tweak_text, "support",
            {k: PARAMETERS["support"][v] for k, v in support_keys.items()}, include_defaults=False).items():
        modules["support"][support_keys[key]] = value
    name_path = patches_txt_path.with_name(NAME_FILE)
    config = normalize_config(dict(mortar_enabled=mortar_enabled, rules=rules, elite_kits=elite, tweak_operations=tweak_operations, performance=performance, aircraft=aircraft,
                                   respawn=_read_numeric_section(tweak_text, "respawn", RESPAWN_PARAMETERS),
                                   conquest=_read_numeric_section(tweak_text, "conquest", CONQUEST_PARAMETERS),
                                   diagnostics=_read_numeric_section(tweak_text, "diagnostics", COMBAT_DIAGNOSTICS),
                                   vehicle_claims=_read_numeric_section(tweak_text, "vehicle_claims", VEHICLE_CLAIM_PARAMETERS),
                                   operations=operations, modules=modules, spot=spot, mod_config=mod,
                                   map_list=map_list, weapon_extensions=selected,
                                   bot_names=read_names(name_path) if name_path.is_file() else None), extensions)
    return config, len(rows)


def parse_config_from_files(patches_txt_path, spot_ini_path, mod_config_path=None, map_list_path=None):
    return _parse_config_from_files(patches_txt_path, spot_ini_path, mod_config_path, map_list_path)[0]


def read_names(path):
    _safe_entry(path)
    name = path.name.casefold()
    if name == MOD_FILE or name.startswith(MOD_FILE + ".") or path.stat().st_nlink > 1:
        raise ConfigError("名单须为独立的文本文件，不能使用原模组配置或其备份。")
    data = path.read_bytes()
    try:
        text = data.decode("utf-8-sig")
    except UnicodeDecodeError:
        text = data.decode("gbk")
    return normalize_names(text)


_EQUIPMENT_CATALOG = None


def load_equipment_catalog():
    """Chinese class/equipment catalog shipped as data next to the console.

    Each entry is {"id": "U_Dynamite", "name_cn": "炸药", "short": "Dynamite"}.
    The panel uses it to offer the full weapon/gadget list by Chinese name; the
    configuration still stores the same comma-separated resource ids.
    """
    global _EQUIPMENT_CATALOG
    if _EQUIPMENT_CATALOG is None:
        path = GUI / "data" / "class_equipment.json"
        try:
            _EQUIPMENT_CATALOG = read_json(path) if path.is_file() else {}
        except (OSError, ValueError):
            _EQUIPMENT_CATALOG = {}
    return _EQUIPMENT_CATALOG


def pristine_package_table():
    """Identify the untouched table shipped for the installer before applying factory defaults."""
    if not PACKAGED:
        return False
    try:
        expected = read_json(REPO / "manifest.json")["files"][f"files/{PATCH_FILE}"]
        return hashlib.sha256((PATCHES / PATCH_FILE).read_bytes()).hexdigest() == expected
    except (OSError, ValueError, KeyError, TypeError):
        return False


def load_repo_config():
    with diagnostics.Operation("config_load", "parse", category="config_parse_error",
                               source="repo", fallback_source="baseline", row_count=len(_baseline()["patches"])) as op:
        folder = USER_DATA / "files" if PACKAGED and (USER_DATA / "files" / PATCH_FILE).is_file() else PATCHES
        config, row_count = _parse_config_from_files(folder / PATCH_FILE, folder / SPOT_FILE)
        op.emit("Repository configuration loaded", row_count=row_count, fallback_source=None)
        return config


ELITE_AI_MOD = "BF1 Bot Elite Deployment"
ELITE_PLAYER_MOD = "BF1 Player Elite Menu"
ELITE_MOD = ELITE_AI_MOD  # Public name used by the 3.6.x launch helpers.
SIX_CLASS_DEPLOY = "BF1-Bot-Elite-Deploy-6Class"


FRONTLINE_PROFILE = "BF1Bot-Frontline"
FRONTLINE_MOD = "BF1 Verdun Frontline Spawns"
ELITE_AI_PROFILE = "BF1Bot-Elite-AI-PostSpawn"
ELITE_AI_FRONTLINE_PROFILE = "BF1Bot-Elite-AI-PostSpawn-Frontline"
CUSTOM_PROFILE_PREFIX = "custom:"
_MANAGED_FROSTY_MODS = {ELITE_AI_MOD, ELITE_PLAYER_MOD, FRONTLINE_MOD}

# The auto profile preserves the mainline's deployed AI/player configuration.
# The four explicit choices are persisted by the 3.6.x console.
LAUNCH_PROFILES = {
    "auto": None,
    "none": None,
    "frontline": (FRONTLINE_PROFILE, (FRONTLINE_MOD,)),
    "elite": (ELITE_AI_PROFILE, (ELITE_AI_MOD,)),
    "elite-frontline": (ELITE_AI_FRONTLINE_PROFILE, (ELITE_AI_MOD, FRONTLINE_MOD)),
}
LAUNCH_PROFILE_LABELS = {
    "auto": "按已部署的人机和玩家开关匹配",
    "none": "原游戏资源",
    "frontline": "凡尔登末区出生点修正",
    "elite": "PostSpawn 人机精英兵（实验）",
    "elite-frontline": "PostSpawn 人机精英兵 + 凡尔登出生点修正",
}


def custom_profile_name(key):
    if not isinstance(key, str) or not key.startswith(CUSTOM_PROFILE_PREFIX):
        return None
    name = key[len(CUSTOM_PROFILE_PREFIX):]
    if (not name or len(name) > 128 or name != name.strip() or name.startswith(".") or name.endswith(".")
            or re.search(r"(^|[._ -])(temp|tmp|rollback|staging|backup)([._ -]|$)", name, re.I)
            or re.search(r'[/\\:"*?<>|\x00-\x1f\x7f\ud800-\udfff]', name)):
        return None
    return name


def is_valid_launch_profile_key(key):
    return isinstance(key, str) and (key in LAUNCH_PROFILES or custom_profile_name(key) is not None)


def custom_profile_label(name):
    return f"自定义 Frosty 方案：{name}"


def _custom_profiles(game):
    root = game / "ModData"
    if not root.is_dir():
        return
    built_in = {entry[0].casefold() for entry in LAUNCH_PROFILES.values() if entry}
    for path in sorted(root.iterdir(), key=lambda p: p.name.casefold()):
        if path.name.casefold() in built_in or not custom_profile_name(CUSTOM_PROFILE_PREFIX + path.name):
            continue
        if not path.is_dir() or not (path / "Patch/mods.json").is_file():
            continue
        try:
            mods = _read_profile_mods(path, strict=True)
            if not mods:
                continue
            _check_frosty_layout(game, path)
            external = _check_six_class(game, path, mods)
        except (ConfigError, OSError):
            # A damaged profile is excluded from discovery. Explicit inspection reports its error.
            continue
        yield path, mods, external


def discover_custom_profiles(game):
    return [(CUSTOM_PROFILE_PREFIX + path.name, path.name) for path, _, _ in _custom_profiles(Path(game))]


def _mod_id(mod):
    # Frosty saves the package path separately from its localized display name.
    filename = mod.get("file_name") or mod.get("fileName") or mod.get("filename") or mod.get("file")
    if isinstance(filename, str) and filename:
        return PureWindowsPath(filename).stem
    if mod["name"] == ELITE_AI_MOD and str(mod.get("version")).endswith("-6class"):
        return SIX_CLASS_DEPLOY
    return re.sub(r"\.fbmod$", "", mod["name"], flags=re.I)


def _check_six_class(game, profile, mods):
    """Validate the six-class integration from the selected local Frosty manifest only."""
    ids = [_mod_id(m) for m in mods]
    if SIX_CLASS_DEPLOY not in ids and not any(name.endswith("_Op6_Unified_EliteCompat") for name in ids):
        return False
    roles = ("_EliteCompat", "_Stage1", "_StartScreen", "_Elite_Bridge", "_VisualLOD")
    if (len(ids) != 6 or ids[0] != SIX_CLASS_DEPLOY or
            any(not name.endswith(role) for name, role in zip(ids[1:], roles)) or
            any(not isinstance(m.get("version"), str) or not m["version"].strip() for m in mods)):
        raise ConfigError(f"{profile.name} 的六职业扩展缺项、次序或版本信息有误。")
    init = profile / "Patch/initfs_win32"
    if not init.is_file() or not init.stat().st_size:
        raise ConfigError(f"{profile.name} 缺少有效的 Patch/initfs_win32。")
    if not (game / "Data").is_dir() or not (profile / "Data").samefile(game / "Data"):
        raise ConfigError(f"{profile.name} 的 Data 链接没有指向当前游戏资源。")
    return True


def managed_elite_profile(profile):
    marker = profile / ".bf1bot-oneclick"
    if not _safe_entry(marker) or marker.read_text(encoding="ascii") != profile.name:
        return False
    mods = _read_profile_mods(profile, strict=True)
    return ([m["name"] for m in mods] == [ELITE_AI_MOD, ELITE_PLAYER_MOD] and
            not any(_mod_id(m) == SIX_CLASS_DEPLOY for m in mods))


def _read_profile_mods(profile, *, strict=False):
    try:
        mods = read_json(profile / "Patch" / "mods.json", strict=strict)
        if not isinstance(mods, list) or not all(isinstance(m, dict) and isinstance(m.get("name"), str) for m in mods):
            raise ValueError("invalid Frosty mod list")
        return mods
    except (OSError, UnicodeError, ValueError) as exc:
        problem = "无法读取或格式无效" if strict else "缺失或无法读取"
        raise ConfigError(f"{profile.name} 的 Patch/mods.json {problem}。请在 Frosty Mod Manager 中重新应用方案。") from exc


def _managed_profile_mods(mods, *, include_frontline):
    managed = _MANAGED_FROSTY_MODS if include_frontline else (ELITE_AI_MOD, ELITE_PLAYER_MOD)
    return [m for m in mods if m["name"] in managed]


def _profile_mods(profile, *, include_frontline=False):
    return _managed_profile_mods(_read_profile_mods(profile), include_frontline=include_frontline)


def _check_profile_mods(profile, expected, selected, *, postspawn):
    patch = profile / "Patch"
    if sorted(m["name"] for m in selected) != sorted(expected):
        if postspawn and any(m["name"] == ELITE_PLAYER_MOD for m in selected):
            raise ConfigError(f"{profile.name} 含有玩家精英兵菜单。请单独应用人机方案，或改选按已部署开关匹配。")
        raise ConfigError(f"{profile.name} 的资源组合不符。此组合需要 {'、'.join(expected)}。")
    versions = set()
    minimum = LEGACY_PLAYER_MINIMUM if ELITE_PLAYER_MOD in expected else LEGACY_AI_MINIMUM
    for mod in selected:
        if mod["name"] == FRONTLINE_MOD:
            continue
        category = mod.get("category")
        value = mod.get("version", "")
        if postspawn:
            if category == "Gameplay" and value == "1.0" and has_legacy_postspawn_graph(patch):
                continue
            try:
                current_graph = category == RELEASE_CATEGORY and parse_version(value).precedence_key() >= POSTSPAWN_FIRST_RELEASE
            except ValueError:
                current_graph = False
            if not current_graph:
                raise ConfigError(f"{profile.name} 无法确认已应用 PostSpawn 人机资源。"
                                  "请在 Frosty 中重新应用匹配的 BF1-Bot-Elite-Deploy.fbmod。")
        if category != RELEASE_CATEGORY:
            value = str(value).strip()  # Preserve the legacy reader's numeric coercion and whitespace handling.
        try:
            versions.add(elite_resource_version(value, category, minimum))
        except ValueError as exc:
            required = ("有效的项目 SemVer 发行号" if category == RELEASE_CATEGORY else
                        f"受支持的旧资源分类和 {'.'.join(map(str, minimum))} 或更高的旧资源版本")
            raise ConfigError(f"{profile.name} 的 {mod['name']} 需要{required}。请用随包工具重新生成资源，并在 Frosty 中重新应用。") from exc
    if len(versions) > 1:
        raise ConfigError(f"{profile.name} 的人机包和玩家包版本不一致。请在 Frosty 中重新应用同一版插件导出的两个包。")


def _check_frosty_layout(game, profile):
    if (profile / ".bf1bot-oneclick").is_file():
        check_oneclick_runtime(game)
    if not (profile / "Data").is_dir() or ((game / "Update").is_dir() and not (profile / "Update").is_dir()):
        raise ConfigError(f"{profile.name} 的 Data 或 Update 目录未连接到游戏资源。请从当前游戏目录重新应用此方案。")
    # Frosty links the base Data folder and copies Patch/initfs_win32 when present.
    # A detached link can leave both mods.json and the patched layout on disk.
    files = [Path("Patch/layout.toc")]
    for relative in ("Data/layout.toc", "Patch/initfs_win32"):
        if (game / relative).is_file():
            files.append(Path(relative))
    for relative in files:
        target = profile / relative
        try:
            with target.open("rb") as stream:
                if stream.read(1):
                    continue
        except OSError:
            pass
        raise ConfigError(f"{profile.name} 的 {relative.as_posix()} 缺失、为空或无法读取。请在 Frosty 中重新应用此方案。")
    source_head = patch_head(game / "Patch" / "layout.toc")
    if source_head is not None:
        profile_head = patch_head(profile / "Patch" / "layout.toc")
        if profile_head is not None and source_head != profile_head:
            raise ConfigError(f"{profile.name} 的游戏补丁版本与当前安装不同。请用当前游戏目录在 Frosty 中重新应用方案。")


def _check_profile(game, profile, expected, selected, *, postspawn=False):
    _check_profile_mods(profile, expected, selected, postspawn=postspawn)
    _check_frosty_layout(game, profile)


def _custom_elite_ready(profile, mods, expected):
    selected = [m for m in mods if m["name"] in expected]
    if not selected:
        return False
    # Arbitrary profiles may use either the legacy AI export or the PostSpawn graph.
    for postspawn in ((False, True) if expected == (ELITE_AI_MOD,) else (False,)):
        try:
            _check_profile_mods(profile, expected, selected, postspawn=postspawn)
        except (ConfigError, OSError):
            continue
        return True
    return False


def _required_elite_mods(game):
    if active_upstream(game) in NATIVE_VERSIONS:
        return []
    tweaks = game / TWEAK_FILE
    values = {}
    if tweaks.is_file():
        text = _read_ini(tweaks)
        if _upstream_only(text):
            return []
        for section, m, _ in _ini_lines(text):
            if section == "elite_kits" and m:
                values.setdefault(m[2].lower(), _unquote(m[3]))
    expected = []
    capacity = _win32_uint(values.get("max_per_team", ""), 1)
    classes = _elite_classes(values.get("classes", ELITE_PARAMETERS["classes"]["default"]))
    if _win32_int(values.get("enabled", "")) and 0 < capacity <= 256 and classes:
        expected.append(ELITE_AI_MOD)
    if _win32_int(values.get("player_enabled", "")):
        expected.append(ELITE_PLAYER_MOD)
    return expected


def check_oneclick_runtime(game):
    if not (game / "CryptBase.dll").is_file():
        raise ConfigError("此目录缺少一键精英兵方案所需的 Frosty 运行组件。普通 AI 安装不需要它。")


def _find_elite_profile(game, expected):
    if not expected:
        return None
    if len(expected) == 2:
        # Releases before 1.1 used this second name for the combined pack.
        names = ("BF1Bot-Elite-Both", "BF1Bot-Elite-Player")
        managed = game / "ModData" / "BF1Bot-Elite-Both-OneClick"
        if (managed / ".bf1bot-oneclick").is_file():
            # A managed installation selects this exact pair, not another local mod pack.
            _check_profile(game, managed, expected, _read_profile_mods(managed))
            return managed.absolute()
    else:
        names = ("BF1Bot-Elite-Player",) if ELITE_PLAYER_MOD in expected else ("BF1Bot-Elite-AI", ELITE_AI_PROFILE)
    root = game / "ModData"
    first_error = None
    for name in names:
        profile = root / name
        if profile.is_dir():
            try:
                _check_profile(game, profile, expected, _profile_mods(profile), postspawn=name == ELITE_AI_PROFILE)
            except ConfigError as exc:
                if first_error is None:
                    first_error = exc
                continue
            return profile.absolute()
    matches = []
    for profile, mods, external in _custom_profiles(game):
        if profile.name.casefold() in {n.casefold() for n in names}:
            continue
        if external:
            if list(expected) == [ELITE_AI_MOD]:
                matches.append(profile)
            continue
        selected = _managed_profile_mods(mods, include_frontline=False)
        if {m["name"] for m in selected} != set(expected):
            continue
        try:
            _check_profile_mods(profile, expected, selected, postspawn=False)
        except ConfigError as exc:
            if first_error is None:
                first_error = exc
        else:
            matches.append(profile)
    if len(matches) == 1:
        return matches[0].absolute()
    if matches:
        raise ConfigError(f"有多个可用的自定义方案（{'、'.join(p.name for p in matches)}）。请在 Frosty 中将要使用的方案另存并应用为 {names[0]}。")
    if first_error is not None:
        raise first_error
    raise ConfigError(f"未找到已应用的 {names[0]}。请在 Frosty Mod Manager 中应用该方案对应的资源包。")


def elite_launch_profile(game):
    return _find_elite_profile(game, _required_elite_mods(game))


def elite_profile_status(game, expected=None):
    try:
        if expected is None:
            expected = _required_elite_mods(game)
    except (ValueError, OSError) as exc:
        return dict(enabled=None, ready=False, profile=None, error=str(exc))
    try:
        profile = _find_elite_profile(game, expected)
    except (ValueError, OSError) as exc:
        return dict(enabled=bool(expected), ready=False, profile=None, error=str(exc))
    return dict(enabled=bool(expected), ready=True, profile=profile.name if profile else None, error=None)


def elite_launch_args(game):
    profile = elite_launch_profile(game)
    return f'-dataPath "{profile_data_path(profile, prepare=True)}"' if profile else ""


def profile_data_path(profile, *, prepare=False):
    # BF1OFFLINE misreads non-ASCII text in -dataPath, even when Windows opens the same directory.
    if profile.name.isascii():
        return "ModData/" + profile.name
    alias = ".bf1bot-profile-" + uuid.uuid5(uuid.NAMESPACE_URL, os.path.normcase(str(profile.absolute()))).hex
    if prepare:
        link = profile.parent.parent / alias
        if not os.path.lexists(link):
            if os.name == "nt":
                import _winapi
                _winapi.CreateJunction(str(profile.absolute()), str(link.absolute()))
            else:
                link.symlink_to(profile.absolute(), target_is_directory=True)
        if not link.is_dir() or not link.samefile(profile):
            raise ConfigError(f"启动别名 {alias} 被占用，未更改原方案。")
    return alias


def launch_profile_status(game, key="auto", *, native=None, expected=None):
    if not is_valid_launch_profile_key(key):
        raise ConfigError(f"未知的启动方案：{key}")
    game = Path(game)
    if native is None:
        native = active_upstream(game) in NATIVE_VERSIONS
    profile = None
    mods = []
    elite_ai_ready = False
    name = custom_profile_name(key)
    status = dict(key=key, custom=name is not None, external_six_class=False, elite_player_ready=False,
                  elite_both_ready=False, elite_ai_ready=False)
    try:
        if name is not None:
            profile = game / "ModData" / name
            status["elite_ai_ready"] = False
            status["mods_json_present"] = (profile / "Patch" / "mods.json").exists()
            if not profile.is_dir():
                raise ConfigError(f"缺少 ModData/{name} 方案。请在 Frosty 中应用该方案，或选择其他启动方案。")
            _check_frosty_layout(game, profile)
            if not status["mods_json_present"] and native:
                raise ConfigError(f"{name} 缺少 Patch/mods.json，无法核验资源。")
            if status["mods_json_present"]:
                mods = _read_profile_mods(profile, strict=True)
                status["external_six_class"] = _check_six_class(game, profile, mods)
                elite_ai_ready = status["external_six_class"] or _custom_elite_ready(profile, mods, (ELITE_AI_MOD,))
                status["elite_player_ready"] = _custom_elite_ready(profile, mods, (ELITE_PLAYER_MOD,))
                status["elite_both_ready"] = _custom_elite_ready(profile, mods, (ELITE_AI_MOD, ELITE_PLAYER_MOD))
                if status["external_six_class"]:
                    status["elite_player_ready"] = status["elite_both_ready"] = False
        elif key == "auto":
            if expected is None:
                expected = [] if native else _required_elite_mods(game)
            profile = _find_elite_profile(game, expected)
            if profile:
                mods = _read_profile_mods(profile, strict=True)
                status["external_six_class"] = _check_six_class(game, profile, mods)
                status["elite_player_ready"] = ELITE_PLAYER_MOD in expected
                status["elite_both_ready"] = len(expected) == 2
            elite_ai_ready = ELITE_AI_MOD in expected
            if not elite_ai_ready and not native and profile is None:
                try:
                    elite_ai_ready = _find_elite_profile(game, [ELITE_AI_MOD]) is not None
                except (ValueError, OSError):
                    pass
        elif key != "none":
            name, expected = LAUNCH_PROFILES[key]
            profile = game / "ModData" / name
            if not profile.is_dir():
                hint = "请在 Frosty 中应用 BF1-Verdun-Frontline.fbmod。" if key == "frontline" else "请在 Frosty 中应用对应资源。"
                raise ConfigError(f"缺少 ModData/{name} 方案。{hint}")
            mods = _read_profile_mods(profile)
            _check_profile(game, profile, expected, _managed_profile_mods(mods, include_frontline=True),
                           postspawn=ELITE_AI_MOD in expected)
            elite_ai_ready = ELITE_AI_MOD in expected
    except (ValueError, OSError) as exc:
        status.update(ready=False, path=str(profile) if profile else "", reason=str(exc))
    else:
        status.update(ready=True, path=str(profile.absolute()) if profile else "", reason="", elite_ai_ready=elite_ai_ready)
    names = [mod["name"] for mod in mods]
    details = [dict(name=_mod_id(m), version=m.get("version")) for m in mods]
    return dict(status, profile=profile.name if profile else None, data_path=profile_data_path(profile) if profile else "", mods=names,
                mod_details=details, ai_elite_ready=status["elite_ai_ready"], player_elite_ready=status["elite_player_ready"],
                third_party_mods=[name for name in names if name not in _MANAGED_FROSTY_MODS])


def frontline_profile(game):
    return launch_profile_status(game, "frontline")


def _upstream_only(text):
    return next((_win32_int(_unquote(m[3])) for section, m, _ in _ini_lines(text)
                 if section == "rules" and m and m[2].lower() == "upstream_only"), False)


def respawn_launch_args(game, *, solo=None):
    """Both native settings affect every participant. A bot opt-out must keep the stock rules."""
    upstream = active_upstream(game)
    if upstream in NATIVE_VERSIONS:
        path = (solo if solo else Path(game)) / MOD_FILE
        if (upstream != TEST5 and not (upstream in ALPHAS and solo)) or not _safe_entry(path):
            return ""
        mod = parse_mod_config(_game_document(path.read_bytes()))
        if not mod["RespawnEnabled"] or not resolve_compatibility(game)["capabilities"]["test5_rules"]["available"]:
            return ""
        seconds = mod["RespawnSeconds"] if mod["RespawnSeconds"] is not None else 15
    else:
        path = Path(game) / TWEAK_FILE
        text = _read_ini(path) if path.is_file() else ""
        if _upstream_only(text):
            return ""
        settings = _read_numeric_section(text, "respawn", RESPAWN_PARAMETERS)
        if not settings["enabled"] or not settings["apply_to_bots"]:
            return ""
        seconds = settings["seconds"]
    return (f"-Server.SoldierRespawnTimeScale {seconds / 15:.12g} "
            f"-SyncedGame.ManDownTimeModifier {min(1, seconds / 29):.12g}")


def _launch_arguments(game, status, native, *, solo=None):
    if not status["ready"]:
        raise ConfigError(f"启动方案不可用：{status['reason']}")
    args = respawn_launch_args(game, solo=solo)
    if solo is not None and native and active_upstream(game) in ALPHAS:
        path = solo / MOD_FILE
        if _safe_entry(path):
            count = parse_mod_config(_game_document(path.read_bytes()))["EngineProcessors"]
            if count:
                jobs = (f"-Thread.ProcessorCount {count} -Thread.MaxProcessorCount {count} "
                        "-Thread.MinFreeProcessorCount 0")
                args = jobs + (" " + args if args else "")
    if status["profile"]:
        path = profile_data_path(Path(status["path"]), prepare=True)
        args = f'-dataPath "{path}"' + (" " + args if args else "")
    return status["profile"], args


def launch_selection(game, key, *, native=None):
    if native is None:
        native = active_upstream(game) in NATIVE_VERSIONS
    return _launch_arguments(game, launch_profile_status(game, key, native=native), native)


def launch_args(game, frontline=False, profile=None):
    key = profile if profile is not None else ("frontline" if frontline else "none")
    return launch_selection(game, key)[1]


def load_game_config(game_dir, *, compatibility=None, solo=False, server=False):
    with diagnostics.Operation("game_load", "validate", game_dir="<GAME_DIR>") as op:
        game_dir = _game_path(game_dir)
        op.stage, op.category = "parse", "config_parse_error"
        compat = resolve_compatibility(game_dir) if compatibility is None else compatibility
        if compat["upstream"] in NATIVE_VERSIONS:
            source_dir = game_dir
            if (server or solo) and compat["capabilities"]["test5_ai"].get("isolated"):
                folder = _alpha_path(game_dir, server=server)
                source_dir = folder if _safe_entry(folder / MOD_FILE) else _alpha_seed(game_dir, server)
            mod, maps = source_dir / MOD_FILE, source_dir / MAP_FILE
            text = _game_document(mod.read_bytes()) if _safe_entry(mod) else ""
            if compat["upstream"] == ALPHA5:
                text = _alpha5_text(text)
            config = default_config()
            # Preserve dormant class selections for presets without activating proxy features.
            tweaks = source_dir / TWEAK_FILE
            if _safe_entry(tweaks):
                config["elite_kits"] = _parse_elite_kits(_read_ini(tweaks))
            if compat["capabilities"]["test5_priority"]["available"] and _safe_entry(source_dir / NAME_FILE):
                config["bot_names"] = read_names(source_dir / NAME_FILE)
            config.update(mod_config=parse_mod_config(text), operations=parse_operations(text),
                          map_list=parse_map_list(_read_ini(maps)) if _safe_entry(maps) else {"mode": None})
            if (solo or server) and compat["upstream"] in ALPHAS and source_dir == game_dir:
                config["mod_config"].update(_initial_solo_settings(text, alpha5=compat["upstream"] == ALPHA5))
            if (solo or server) and compat["upstream"] == ALPHA5:
                config["mod_config"]["UseDedicatedServer"] = server
                for name in ("EliteBots", "ElitePlayers"):
                    if config["mod_config"][name] is None:
                        config["mod_config"][name] = True
            row_count = 0
        else:
            config, row_count = _parse_config_from_files(game_dir / PATCH_FILE, game_dir / SPOT_FILE,
                                                          game_dir / MOD_FILE, game_dir / MAP_FILE)
        op.emit("Installed configuration loaded", row_count=row_count)
        return dict(game_dir=str(game_dir), config=config, compatibility=compat, capabilities=compat["capabilities"])


def version_metadata():
    return dict(release=RELEASE_VERSION, build=BUILD_INFO.copy(), patch_baseline=_baseline()["version"],
                config_schema=CONFIG_SCHEMA_VERSION, upstream_compatibility=UPSTREAM_COMPATIBILITY)


def get_schema():
    extensions = _load_extensions()
    return {
        "version": _baseline()["version"],  # Existing API clients read the patch baseline here.
        **version_metadata(),
        "updates_in_tools": (REPO / "tools/一键检查更新.bat").is_file(),
        "offline_hosts": HOSTS,
        "baseline_rows": len(_baseline()["patches"]),
        "default_patch_count": len(_baseline()["patches"]) + sum(len(e["patches"]) for e in extensions.values() if e["default"]),
        "modules": {
            name: dict(title=MODULE_LABELS[name], default_enabled=True, patch_count=_baseline()["modules"][name],
                       parameters=fields)
            for name, fields in PARAMETERS.items()
        },
        "spot": SPOT_PARAMETERS,
        "rules": RULE_PARAMETERS,
        "elite_kits": ELITE_PARAMETERS,
        "elite_masks": ELITE_MASKS,
        "performance": PERFORMANCE_PARAMETERS,
        "aircraft": AIRCRAFT_PARAMETERS,
        "respawn": RESPAWN_PARAMETERS,
        "vehicle_claims": VEHICLE_CLAIM_PARAMETERS,
        "operations": OPERATIONS_PARAMETERS,
        "tweak_operations": TWEAK_OPERATIONS_PARAMETERS,
        "conquest": CONQUEST_PARAMETERS,
        "mod_config": {
            **ALL_MOD_FIELDS,
            "match_mode": dict(type="string", default=None, choices=list(GAME_MODES),
                               description="仅写入 config.txt 的 [Match] Mode，null 保留原值。"),
            "bots": integer(None, 0, 255, "写入 [Bots] Count 的初始人机数量。null 保留文件现有值。"),
            "bots_switches": {name: boolean(None, "null 保留文件现有值。") for name in BOT_SWITCHES},
        },
        "map_list": {
            "mode": dict(type="string", default=None, choices=list(GAME_MODES),
                         description="写入游戏目录 MapList.txt 的模式字段。null 表示不改动。"),
        },
        "weapon_extensions": [entry for entry in RESERVED_EXTENSIONS if entry["id"] not in extensions] + [
            {k: v for k, v in ext.items() if k != "patches"} | {"patch_count": len(ext["patches"])}
            for ext in extensions.values()
        ],
        "default_config": default_config(extensions),
    }


def preview_config(config, *, upstream=V03):
    with diagnostics.Operation("config_preview", "validate") as op:
        result = _preview_config(config, op, upstream=upstream)
        if not result["valid"]:
            op.emit("Configuration preview failed", level="WARNING", valid=False, row_count=result["row_count"],
                    error_category="validation_error", root_cause=result["errors"][0], errors=result["errors"])
            return result
        if upstream in NATIVE_VERSIONS:
            op.emit("Native configuration preview generated", valid=True, row_count=0)
            return result
        diff, cave = result["diff"], result["cave_map"]
        op.emit("Configuration preview compiled", valid=True, row_count=result["row_count"],
                changed_count=len(diff["changed"]), removed_count=len(diff["removed"]), added_count=len(diff["added"]),
                changed_rvas=diff["changed"], cave_used_bytes=cave["used_bytes"], cave_free_bytes=cave["free_bytes"])
        return result


def _preview_config(config, op, *, upstream=V03):
    try:
        extensions = _load_extensions()
        config = normalize_config(config, extensions)
    except ConfigError as exc:
        return dict(valid=False, errors=exc.errors, config=None, row_count=0, files=None, cave_map=None, diff=None)
    if upstream in NATIVE_VERSIONS:
        files = {MOD_FILE: update_game_config(OPERATIONS_PREVIEW, config, upstream=upstream)}
        if upstream == TEST5 and config["bot_names"] is not None:
            files[NAME_FILE] = "".join(name + "\n" for name in config["bot_names"])
        if config["map_list"]["mode"] is not None:
            files[MAP_FILE] = update_map_list(MAP_PREVIEW, config["map_list"])
        return dict(valid=True, errors=[], config=config, row_count=0, files=files, diff=None, cave_map=None)
    op.stage = "compile"
    rows = _compile(config, extensions)
    op.stage = "validate"
    checked = validate_patch_table(rows, extensions)
    if not checked["valid"]:
        return dict(checked, config=config, files=None, diff=None)
    current = {row["rva"]: row for row in rows}
    baseline = {row["rva"]: row for row in baseline_rows()}
    diff = {
        "added": [rva for rva in current if rva not in baseline],
        "removed": [rva for rva in baseline if rva not in current],
        "changed": [rva for rva in current if rva in baseline and _row_key(current[rva]) != _row_key(baseline[rva])],
        "unchanged": sum(rva in baseline and _row_key(row) == _row_key(baseline[rva]) for rva, row in current.items()),
        "no_ops": [rva for rva, row in current.items() if row["expect"] == row["bytes"]],
    }
    files = {
        PATCH_FILE: format_patch_text(rows, config),
        "all.json": json_text(dict(area=_baseline()["area"], patches=rows)).replace(
            "\n", _line_ending(PATCHES / "all.json")
        ),
        SPOT_FILE: format_spot_ini(config["spot"]),
        TWEAK_FILE: update_tweaks("", config),
        MOD_FILE: update_game_config(OPERATIONS_PREVIEW, config),
    }
    if config["map_list"]["mode"] is not None:
        files[MAP_FILE] = update_map_list(MAP_PREVIEW, config["map_list"])
    if config["bot_names"] is not None:
        files[NAME_FILE] = "".join(name + "\n" for name in config["bot_names"])
    return dict(checked, config=config, files=files, diff=diff)


_verify_baseline()


BACKUP_ROOT = ".bf1bot_gui_backups"
BACKUP_ID = re.compile(r"[0-9]{8}_[0-9]{6}(?:_[0-9]{3,})?")
PATCH_HEAD = re.compile(r"^\[(?P<time>\d{2}:\d{2}:\d{2}\.\d{3}) pid=(?P<pid>\d+)]\s*(?P<body>.*)$")
RUNTIME_NAME = re.compile(r"runtime_(\d+)\.log")


def _game_path(path):
    if not isinstance(path, (str, os.PathLike)) or not os.fspath(path).strip():
        raise ConfigError("game_dir must be a nonempty directory path")
    diagnostics.add_game_dir(path)
    candidate = Path(path).expanduser().resolve()
    diagnostics.add_game_dir(candidate)
    if not candidate.is_dir():
        raise ConfigError(f"game directory not found: {candidate}", category="not_found")
    return candidate


def _safe_entry(path, *, directory=False):
    """Refuse to traverse links or Windows reparse points inside managed directories."""
    try:
        info = path.lstat()
    except FileNotFoundError:
        return False
    reparse = getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
    kind = stat.S_ISDIR if directory else stat.S_ISREG
    if reparse or not kind(info.st_mode):
        raise ConfigError(f"unsafe {'directory' if directory else 'file'}: {path}", category="security_guard")
    return True


def _atomic_write(path, content):
    fd, temporary = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".bak-tmp", dir=path.parent)
    temp = Path(temporary)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(content)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)


def _snapshot(directory, names):
    result = {}
    for name in names:
        path = directory / name
        result[name] = path.read_bytes() if _safe_entry(path) else None
    return result


def _vanilla_dir(game_dir):
    return game_dir / VANILLA_DIR


def ensure_vanilla_backup(game_dir):
    """Snapshot the untouched game files once, before this console first writes.

    Kept apart from the per-deployment backups so one pristine copy always
    survives, no matter how many times the player redeploys.
    """
    game_dir = _game_path(game_dir)
    dest = _vanilla_dir(game_dir)
    manifest = dest / "manifest.json"
    with WRITE_LOCK, diagnostics.Operation("vanilla_backup", "write", game_dir="<GAME_DIR>") as op:
        exists = _safe_entry(dest, directory=True)
        if exists and _safe_entry(manifest):
            files = read_json(manifest)
            if not isinstance(files, dict) or not isinstance(files.get("files"), dict):
                raise ConfigError("纯净备份清单无法读取，请检查游戏目录中的备份。")
            return {"created": False, "path": str(dest), "files": files["files"]}
        dest.mkdir(exist_ok=True)
        entries = {}
        for name in VANILLA_FILES:
            source, target = game_dir / name, dest / name
            if not _safe_entry(target):
                if not _safe_entry(source):
                    continue
                _atomic_write(target, source.read_bytes())
            entries[name] = target.stat().st_size
        identities = [identify_upstream(dest / name) for name in (PROXY_FILE, "bf1bot.dll") if name in entries]
        payload = json_text({"created": datetime.now().isoformat(timespec="seconds"), "files": entries,
                             "identities": identities})
        _atomic_write(manifest, payload.encode("utf-8"))
        op.emit("Pristine backup created", target_files=sorted(entries))
        return {"created": True, "path": str(dest), "files": entries}


def vanilla_status(game_dir):
    game_dir = _game_path(game_dir)
    dest = _vanilla_dir(game_dir)
    manifest = dest / "manifest.json"
    if not _safe_entry(dest, directory=True) or not _safe_entry(manifest):
        return {"present": False, "path": str(dest), "files": {}}
    try:
        payload = read_json(manifest)
    except (OSError, ValueError):
        payload = {}
    return {"present": True, "path": str(dest), "created": payload.get("created"),
            "files": payload.get("files", {}), "identities": payload.get("identities", [])}


def _safe_member(name):
    reserved = ntpath.isreserved if hasattr(ntpath, "isreserved") else lambda part: PureWindowsPath(part).is_reserved()
    return all(part and part not in (".", "..") and not part.endswith((" ", "."))
               and not re.search(r'[<>:"|?*\x00-\x1f]', part) and not reserved(part)
               for part in name.split("/"))


def _offline_mod_files(archive):
    entries = {}
    for info in archive.infolist():
        if info.is_dir():
            continue
        name = info.filename.replace("\\", "/")
        if not _safe_member(name):
            raise ConfigError(f"压缩包内含有非法路径：{name}")
        path = PurePosixPath(name)
        if path in entries:
            raise ConfigError(f"压缩包中有重复文件：{path}")
        entries[path] = info
    roots = {(path.parent, version) for version, required in OFFLINE_MOD_REQUIRED.items()
             for path in entries if path.name == required[0] and all(path.parent / name in entries for name in required)}
    if len(roots) != 1:
        raise ConfigError("压缩包须包含唯一且完整的 v0.3 或 v0.4 测试4 / 测试5 / Alpha 或 v0.5 Alpha 离线模组目录。")
    root, version = roots.pop()
    allowed = set(OFFLINE_MOD_REQUIRED[version]) | {LSX_FILE}
    if version == V03:
        allowed.update((MOD_FILE, MAP_FILE, NAV_FILE, PATCH_FILE, TWEAK_FILE, SPOT_FILE))
    files = {}
    seen = set()
    for path, info in entries.items():
        if not path.is_relative_to(root):
            continue
        rel = path.relative_to(root)
        if rel.parts[0].casefold() in (VANILLA_DIR.casefold(), BACKUP_ROOT.casefold()):
            raise ConfigError(f"压缩包不能包含配置台备份目录：{rel}")
        if rel.as_posix() not in allowed:
            if rel.suffix.lower() in (".dll", ".exe") or rel.as_posix().casefold() in {s.casefold() for s in allowed}:
                raise ConfigError(f"压缩包中有冲突的文件：{rel}")
            continue
        key = rel.as_posix().casefold()
        if key in seen:
            raise ConfigError(f"压缩包中有重复目标文件：{rel}")
        seen.add(key)
        files[rel] = info
    if sum(info.file_size for info in files.values()) > OFFLINE_MOD_MAX_BYTES:
        raise ConfigError("压缩包解压后的体积超出上限。")
    return version, files


def _test5_defaults(data):
    # The route flag belongs to MSK. Supply its package default once, never edit it in the console.
    defaults = {"Player": ("UnlockAll", "1"), "Bots": ("ManualGroundRoute", "1"), "Network": ("Enable60Hz", "0")}
    allowed = {s.lower(): {key.lower()} for s, (key, _) in defaults.items()}

    def merge(text, values):
        present = {s for s, match, _ in _ini_lines(text, allowed) if match}
        for section, (key, value) in values.items():
            if section.lower() not in present:
                text = _update_ini_section(text, {}, section.lower(), {key.lower(): (key, value)},
                                           header=section, allowed=allowed)
        return text

    return _game_document(data, defaults, merge, allowed=allowed)


def _install_import(game_dir, prepared, before, work, version):
    # Include both incompatible save files in the same rollback transaction as the DLLs.
    if version == ALPHA5:
        solo = _alpha_path(game_dir)
        prior = identify_upstream(game_dir / PROXY_FILE)["kind"]
        local = identify_upstream(solo / "bf1bot.dll")["kind"]
        if local not in ("missing", *ALPHAS):
            raise ConfigError("单人目录中的 bf1bot.dll 无法认证，已保留原文件。")
        if local == ALPHA:
            source = prepared.get(game_dir / PROXY_FILE, game_dir / PROXY_FILE)
            staged = work / "solo-upstream.dll"
            shutil.copyfile(source, staged)
            if identify_upstream(staged)["kind"] != ALPHA5:
                raise ConfigError("单人升级文件与 v0.5 原件不一致。")
            prepared[solo / "bf1bot.dll"], before[solo / "bf1bot.dll"] = staged, True
            for name in ("bf1stats.bin", "bf1bot_test5.log"):
                if _safe_entry(solo / name):
                    prepared[solo / name], before[solo / name] = None, True
        if prior in (ALPHA, TEST4, TEST5) and _safe_entry(game_dir / "bf1stats.bin"):
            prepared[game_dir / "bf1stats.bin"], before[game_dir / "bf1stats.bin"] = None, True
        for root, dedicated in ((game_dir, True), (solo, False)):
            target = root / MOD_FILE
            if not _safe_entry(target):
                continue
            original = prepared.get(target, target).read_bytes()
            if dedicated and parse_mod_config(_game_document(original))["UseDedicatedServer"] is not None:
                continue
            updated = _game_document(original, {"UseDedicatedServer": dedicated},
                                     lambda text, values: _update_alpha5(text, values, isolated=not dedicated))
            if updated != original:
                staged = work / ("host-v05.txt" if dedicated else "solo-v05.txt")
                staged.write_bytes(updated)
                prepared[target], before[target] = staged, True
    # Keep original files on the same volume until all replacements succeed.
    restored = []
    saved = work / "original"
    saved.mkdir()
    try:
        for target, staged in prepared.items():
            previous = None
            if before[target]:
                previous = saved / target.relative_to(game_dir)
                previous.parent.mkdir(parents=True, exist_ok=True)
                os.replace(target, previous)
            restored.append((target, previous))
            if staged is not None:
                target.parent.mkdir(parents=True, exist_ok=True)
                os.replace(staged, target)
        module = game_dir / ("bf1bot.dll" if version == V03 else PROXY_FILE)
        if (identify_upstream(module)["kind"] != version or
                identify_host(game_dir / HOSTS[host_family(version)])["kind"] != required_host(version) or
                version in (TEST5, *ALPHAS) and identify_upstream(game_dir / LSX_FILE)["kind"] != "lsx"):
            raise ConfigError("上游和宿主写入后身份复核失败。")
        if version == ALPHA5 and local == ALPHA and identify_upstream(solo / "bf1bot.dll")["kind"] != version:
            raise ConfigError("单人组件写入后身份复核失败。")
        if version in ALPHAS and resolve_compatibility(game_dir)["mode"] != "native":
            raise ConfigError("导入后 Alpha 配套检查失败。")
        if (version in ALPHAS and any(saved.iterdir())) or (
                version == TEST5 and ((saved / PROXY_FILE).exists() or (saved / MOD_FILE).exists())):
            prefix = "bf1bot_before_alpha_" if version in ALPHAS else "bf1bot_before_test5_"
            recovery = game_dir / (prefix + uuid.uuid4().hex)
            saved.rename(recovery)
            return str(recovery)
    except (OSError, ConfigError) as exc:
        failures = []
        for target, previous in reversed(restored):
            try:
                if previous is None:
                    target.unlink(missing_ok=True)
                else:
                    os.replace(previous, target)
            except OSError:
                failures.append(str(target))
        if failures:
            recovery = game_dir / ("bf1bot_import_recovery_" + uuid.uuid4().hex)
            saved.rename(recovery)
            raise ConfigError(f"导入中断。以下文件未能还原：{', '.join(failures)}。原文件保存在 {recovery}。") from exc
        raise ConfigError(f"导入中断，已还原原文件：{exc}") from exc


def import_offline_mod(zip_path, game_dir):
    """Stage an original archive or an extracted Alpha directory before replacing game files."""
    diagnostics.add_game_dir(game_dir)
    with WRITE_LOCK, diagnostics.Operation("game_import_mod", "validate", game_dir="<GAME_DIR>") as op:
        if not isinstance(zip_path, str) or not zip_path.strip():
            raise ConfigError("请选择 v0.3 或 v0.4 测试4 / 测试5 / Alpha 或 v0.5 Alpha 原版离线模组压缩包。")
        source = Path(zip_path.strip().strip('"')).expanduser().resolve()
        folder = source.is_dir()
        if folder:
            if not _safe_entry(source, directory=True) or not _safe_entry(source / MOD_FILE):
                raise ConfigError("请选中包含 config.txt 的 Alpha 原包目录。")
            pair = _resolve_pair(source)
            if pair["mode"] != "native" or pair["upstream"] not in ALPHAS:
                raise ConfigError(pair["reason"] or "请选中完整的 Alpha 原包目录。")
        elif not _safe_entry(source):
            raise ConfigError("找不到所选压缩包。", category="not_found")
        elif source.suffix.lower() != ".zip" or source.stat().st_size > OFFLINE_MOD_MAX_BYTES:
            raise ConfigError("请选择有效的原版离线模组 .zip 压缩包。")
        game_dir = _game_path(game_dir)
        op.stage = "parse"
        preserved = []
        prepared, before = {}, {}
        with tempfile.TemporaryDirectory(prefix=".bf1bot-import-", dir=game_dir) as temp:
            work = Path(temp)
            try:
                with (nullcontext() if folder else zipfile.ZipFile(source)) as archive:
                    if folder:
                        family = V04
                        files = {PurePosixPath(name): source / name for name in (*OFFLINE_MOD_REQUIRED[V04], LSX_FILE)}
                        if sum(path.stat().st_size for path in files.values()) > OFFLINE_MOD_MAX_BYTES:
                            raise ConfigError("原版目录体积超出上限。")
                    else:
                        family, files = _offline_mod_files(archive)
                    host_name = HOSTS[family]
                    entry = identify_upstream(game_dir / PROXY_FILE)
                    bot = identify_upstream(game_dir / "bf1bot.dll")
                    if family == V03:
                        if entry["kind"] not in ("missing", "proxy", V03) or bot["kind"] not in ("missing", V03):
                            raise ConfigError("存在不同版本或未认证 DLL，拒绝导入 v0.3。")
                    elif entry["kind"] not in ("missing", V03, *NATIVE_VERSIONS) and entry["sha256"] not in PREVIOUS_PROXIES:
                        raise ConfigError("现有 dinput8.dll 身份冲突，拒绝覆盖。")
                    host = identify_host(game_dir / host_name)
                    if host["kind"] not in ("missing", family) and not (family == V04 and host["kind"] == ALPHA):
                        raise ConfigError("已有宿主 SHA-256 不符，拒绝覆盖。")
                    settings = {n.casefold() for n in (MOD_FILE, MAP_FILE, PATCH_FILE, SPOT_FILE, TWEAK_FILE)}
                    # Verify the small binaries before extracting the multi-GB navigation pack.
                    order = (PROXY_FILE, host_name, LSX_FILE, MOD_FILE, NAV_FILE)
                    for rel in sorted(files, key=lambda p: order.index(p.name) if p.name in order else len(order)):
                        info = files[rel]
                        parent = game_dir
                        for part in rel.parts[:-1]:
                            parent /= part
                            _safe_entry(parent, directory=True)
                        target = game_dir / ("bf1bot.dll" if rel.name == PROXY_FILE and family == V03 else rel.name)
                        exists = _safe_entry(target)
                        if exists and rel.as_posix().casefold() in settings:
                            if rel.name == MOD_FILE and version in (TEST5, *ALPHAS):
                                original = target.read_bytes()
                                migrated = _test5_defaults(original)
                                if migrated != original:
                                    staged = work / MOD_FILE
                                    staged.write_bytes(migrated)
                                    prepared[target], before[target] = staged, True
                                    continue
                            preserved.append(rel.as_posix())
                            continue
                        if folder and rel.name == NAV_FILE and exists and version == ALPHA5 and not navigation_error(target, version):
                            # The existing Alpha navigation file is also hard-linked into the solo folder.
                            preserved.append(target.name)
                            continue
                        staged = work / rel.name
                        with (info.open("rb") if folder else archive.open(info)) as handle, staged.open("xb") as out:
                            shutil.copyfileobj(handle, out, 1024 * 1024)
                        if rel.name == PROXY_FILE:
                            version = identify_upstream(staged)["kind"]
                            if host_family(version) != family:
                                raise ConfigError(f"压缩包 {rel.name} 的 SHA-256 与 {family} 不符。")
                            if version in (TEST5, *ALPHAS) and PurePosixPath(LSX_FILE) not in files:
                                raise ConfigError(f"{version} 压缩包缺少 {LSX_FILE}。")
                            if family == V04 and exists and entry["kind"] != version:
                                if entry["kind"] == ALPHA5 or (version not in ALPHAS and (entry["kind"], version) != (TEST4, TEST5)):
                                    raise ConfigError("不允许用旧版压缩包覆盖当前上游。")
                            elif exists:
                                preserved.append(target.name)
                                continue
                        elif rel.name == host_name:
                            if identify_host(staged)["kind"] != required_host(version):
                                raise ConfigError(f"压缩包 {host_name} 的 SHA-256 与 {version} 不符。")
                            if exists and host["kind"] != required_host(version):
                                if version not in ALPHAS or host["kind"] != V04:
                                    raise ConfigError("不能用旧版宿主覆盖当前 Alpha。")
                            elif exists:
                                preserved.append(target.name)
                                continue
                        elif rel.name == LSX_FILE and family == V04:
                            if identify_upstream(staged)["kind"] != "lsx":
                                raise ConfigError(f"压缩包 {LSX_FILE} 的 SHA-256 与 {family} 不符。")
                            if exists:
                                if identify_upstream(target)["kind"] != "lsx":
                                    raise ConfigError(f"现有 {LSX_FILE} 与原包不匹配，拒绝覆盖。")
                                preserved.append(target.name)
                                continue
                        prepared[target], before[target] = staged, exists
            except (zipfile.BadZipFile, RuntimeError, NotImplementedError) as exc:
                raise ConfigError(f"无法解压原版离线模组：{exc}") from exc
            problem = navigation_error(prepared.get(game_dir / NAV_FILE, game_dir / NAV_FILE), version)
            if problem:
                raise ConfigError(problem)
            nav = game_dir / NAV_FILE
            if version == ALPHA5 and nav in prepared and before[nav] and not navigation_error(nav, version):
                del prepared[nav], before[nav]
                preserved.append(NAV_FILE)
            proxy = game_dir / PROXY_FILE
            if version == V03 and entry["kind"] == V03:
                prepared[proxy], before[proxy] = None, True
            if version in ALPHAS and bot["kind"] in (V03, TEST4, TEST5, *ALPHAS):
                previous_bot = game_dir / "bf1bot.dll"
                prepared[previous_bot], before[previous_bot] = None, True
            op.stage = "snapshot"
            backup = ensure_vanilla_backup(game_dir)
            op.stage = "write"
            previous_build = _install_import(game_dir, prepared, before, work, version)
        written = sorted(path.relative_to(game_dir).as_posix() for path in prepared)
        op.emit("Offline mod imported", renamed=version == V03, files=len(written))
        return dict(game_dir=str(game_dir), files=written, renamed=version == V03, upstream=version, preserved=sorted(set(preserved).difference(written)),
                    vanilla_backup=backup["path"], created_backup=backup["created"], previous_build=previous_build)


def _conquest_preference():
    local = os.environ.get("LOCALAPPDATA") or Path.home() / "AppData" / "Local"
    return Path(local) / "BF1BotPatch" / "conquest-target.txt"


def read_conquest_target(game_dir=None):
    if game_dir is not None:
        path = _game_path(game_dir) / TWEAK_FILE
        text = _read_ini(path) if _safe_entry(path) else ""
        return {"target": _read_numeric_section(text, "conquest", CONQUEST_PARAMETERS)["target_score"]}
    try:
        with _conquest_preference().open("rb") as handle:
            raw = handle.read(65)
    except FileNotFoundError:
        return {"target": 1000}
    value = raw.strip()
    if len(raw) <= 64 and re.fullmatch(rb"[0-9]{1,6}", value) and 1 <= int(value) <= 100000:
        return {"target": int(value)}
    raise ConfigError("已保存的征服分数无效，请输入 1 至 100000 的整数并重新保存")


def save_conquest_target(target, game_dir=None):
    if game_dir is not None:
        _check_field(target, CONQUEST_PARAMETERS["target_score"], "conquest.target_score")
        with WRITE_LOCK:
            path = _game_path(game_dir) / TWEAK_FILE
            compat = resolve_compatibility(path.parent)
            if not compat["capabilities"]["conquest"]["available"] and not _offline_workspace(path.parent, compat):
                raise ConfigError(compat["capabilities"]["conquest"]["reason"])
            before = path.read_bytes() if _safe_entry(path) else None
            content = _ini_update_bytes(before, target, lambda text, value: _update_ini_section(
                text, {}, "conquest", {"target_score": ("target_score", str(value))}))
            if content != before:
                _atomic_write(path, content)
        return {"target": target}
    # Older Frosty exporters use this machine-local preference, not the active game INI.
    if type(target) is not int or not 1 <= target <= 100000:
        raise ConfigError("征服基础目标分数须为 1 至 100000 之间的整数")
    with WRITE_LOCK:
        path = _conquest_preference()
        path.parent.mkdir(parents=True, exist_ok=True)
        _atomic_write(path, f"{target}\n".encode("ascii"))
    return {"target": target}


def _commit(directory, desired, before, op):
    changed = []
    try:
        for name, content in desired.items():
            if content == before[name]:
                continue
            path = directory / name
            if content is None:
                path.unlink()
            else:
                _atomic_write(path, content)
            changed.append(name)
    except OSError as exc:
        recovery, restored = [], []
        for name in reversed(changed):
            try:
                path = directory / name
                if before[name] is None:
                    path.unlink(missing_ok=True)
                else:
                    _atomic_write(path, before[name])
                restored.append(name)
            except OSError as undo:
                recovery.append(f"{name}: {undo}")
        op.stage = "rollback"
        op.emit("Automatic recovery after a failed write", level="ERROR" if recovery else "WARNING",
                error_category="io_error", root_cause=f"{type(exc).__name__}: {exc}", restored=restored, recovery_errors=recovery)
        op.stage = "commit"
        detail = [f"write failed: {exc}", *(f"recovery failed: {message}" for message in recovery)]
        raise ConfigError(*detail) from exc
    return changed


def _checked_preview(config, *, upstream=V03):
    preview = preview_config(config, upstream=upstream)
    if not preview["valid"]:
        raise ConfigError(*preview["errors"])
    return preview


def save_repo(config):
    with diagnostics.Operation("repo_save", "validate") as op:
        preview = _checked_preview(config)
        names = (PATCH_FILE, "all.json", SPOT_FILE, TWEAK_FILE)
        if preview["config"]["bot_names"] is not None:
            names += (NAME_FILE,)
        op.fields.update(row_count=preview["row_count"], target_files=list(names))
        with WRITE_LOCK:
            op.stage = "snapshot"
            folder = USER_DATA / "files" if PACKAGED else PATCHES
            if PACKAGED:
                folder.mkdir(parents=True, exist_ok=True)
            before = _snapshot(folder, names)
            op.stage = "commit"
            desired = {name: preview["files"][name].encode("utf-8") for name in names if name != TWEAK_FILE}
            original = before[TWEAK_FILE]
            if PACKAGED and original is None:
                original = (PATCHES / TWEAK_FILE).read_bytes()
            desired[TWEAK_FILE] = _ini_update_bytes(original, preview["config"], update_tweaks)
            changed = _commit(folder, desired, before, op)
        op.emit("Repository configuration saved", saved=list(names), written=changed)
        return dict(saved=list(names), row_count=preview["row_count"])


def _ini_update_bytes(before, config, update):
    before = before or b""
    for bom, encoding in ((b"\xff\xfe", "utf-16-le"), (b"\xfe\xff", "utf-16-be"), (b"\xef\xbb\xbf", "utf-8")):
        if before.startswith(bom):
            text = before[len(bom):].decode(encoding, errors="surrogateescape")
            return bom + update(text, config).encode(encoding, errors="surrogateescape")
    return update(before.decode("utf-8", errors="surrogateescape"), config).encode("utf-8", errors="surrogateescape")


def _create_backup(game_dir, before, writes, *, compat=None):
    backups = game_dir / BACKUP_ROOT
    if not _safe_entry(backups, directory=True):
        backups.mkdir(exist_ok=True)
    _safe_entry(backups, directory=True)
    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    suffix = 0
    while True:
        backup = backups / (stamp if suffix == 0 else f"{stamp}_{suffix:03d}")
        try:
            backup.mkdir()
            break
        except FileExistsError:
            suffix += 1
    files = [name for name, data in before.items() if data is not None and
             (name != MOD_FILE or name in writes and data != writes[name])]
    absent = [name for name in writes if before[name] is None]
    for name in files:
        dest = game_dir / f"{MOD_FILE}.{backup.name}.bak" if name == MOD_FILE else backup / name
        _atomic_write(dest, before[name])
    compat = resolve_compatibility(game_dir) if compat is None else compat
    manifest = dict(files=files, absent=absent, config_bak=MOD_FILE in files, upstream=compat["upstream"],
                    identities=[compat["dinput8"], compat["bf1bot"]],
                    sha256={name: hashlib.sha256(before[name]).hexdigest() for name in files})
    _atomic_write(backup / "manifest.json", json_text(manifest).encode("utf-8"))
    return backup.name


def _proxy_product_version(path):
    """Read the full SemVer from proxy/version.rc without loading the DLL."""
    if os.name != "nt":
        return None
    import ctypes
    api = ctypes.WinDLL("version.dll", winmode=0x800)  # System32
    size = api.GetFileVersionInfoSizeW(str(path), None)
    if not size:
        return None
    block = ctypes.create_string_buffer(size)
    if not api.GetFileVersionInfoW(str(path), 0, size, block):
        raise ctypes.WinError()
    value, length = ctypes.c_wchar_p(), ctypes.c_uint()
    if not api.VerQueryValueW(block, r"\StringFileInfo\040904b0\ProductVersion",
                              ctypes.byref(value), ctypes.byref(length)):
        return None
    version = value.value
    try:
        parse_version(version)
    except ValueError:
        return None
    return version


def _proxy_source():
    dll = _proxy_dll_path()
    identity = identify_upstream(dll)
    actual = _proxy_product_version(dll) if identity["kind"] == "proxy" else None
    expected, _ = read_version(REPO)
    fix = "请重新解压完整补丁包。" if PACKAGED else "请运行 proxy/build.ps1 重新编译，再扫描目录。"
    problem = None
    if identity["kind"] == "missing":
        problem = "缺少待部署的 dinput8.dll。" + fix
    elif identity["kind"] != "proxy" or actual is None:
        problem = "无法认证待部署的 dinput8.dll 或读取其 ProductVersion。" + fix
    elif expected != RELEASE_VERSION.removeprefix("v"):
        problem = "VERSION 已变化，请重启控制台。"
    elif actual != expected:
        problem = f"待部署的 dinput8.dll 版本为 {actual}，与 VERSION {expected} 不符。" + fix
    elif PACKAGED:
        manifest = read_json(REPO / "manifest.json")
        if identity["sha256"] != manifest["files"]["files/dinput8.dll"].lower():
            problem = "待部署的 dinput8.dll 与发行清单不符。" + fix
    else:
        inputs = [REPO / "VERSION", GUI / "upstreams.h", GUI / "test5_tuning.inc", REPO / "tools/component_version.ps1"]
        inputs.extend(p for p in PROXY.iterdir() if p.suffix.lower() in {".c", ".inc", ".s", ".h", ".def", ".rc"}
                      or p.name == "build.ps1")
        built = dll.stat().st_mtime_ns
        newer = next((p for p in inputs if p.stat().st_mtime_ns > built), None)
        if newer:
            problem = f"待部署的 dinput8.dll 早于 {newer.name}。" + fix
    return dict(identity=identity, version=actual, problem=problem)


def _installed_semver(game_dir, compat):
    if compat["dinput8"]["kind"] != "proxy":
        return None
    # A previous console could change just the DLL and leave the installer marker behind.
    actual = _proxy_product_version(game_dir / PROXY_FILE)
    if actual is not None:
        return actual
    try:
        marker = {m[2].lower(): _unquote(m[3]) for section, m, _ in
                  _ini_lines(_read_ini(game_dir / "bf1bot_patch_version.txt")) if not section and m}
        if marker.get("version_scheme") == "semver":
            version = marker.get("version")
            parse_version(version)
            return version
    except (OSError, ValueError):
        pass
    return None


def _proxy_downgrade(installed):
    return installed is not None and (
        parse_version(installed).precedence_key() > parse_version(RELEASE_VERSION.removeprefix("v")).precedence_key())


PROXY_INSTALL_HINT = ("补丁代理需要游戏目录中有效的原版 bf1bot.dll。请从完整补丁包运行「一键安装.bat」，"
                      "确认安装成功时显示的目录与游戏目录一致。若安装器找不到原版，请先导入原版离线模组 ZIP。")


def _has_upstream_module(game_dir):
    return identify_upstream(Path(game_dir) / "bf1bot.dll")["kind"] == V03


def _proxy_install_hint(game_dir, compat):
    if compat["upstream"] in NATIVE_VERSIONS:
        return None
    if (game_dir / HOSTS[V03]).is_file() and compat["bf1bot"]["kind"] != V03:
        return PROXY_INSTALL_HINT
    return None


def check_launch_proxy_layout(game_dir, compat=None):
    compat = resolve_compatibility(game_dir) if compat is None else compat
    if not compat["capabilities"]["launch"]["available"]:
        raise ConfigError(compat["reason"])
    return compat


def _proxy_deployment(game_dir, compat):
    installed = _installed_semver(game_dir, compat)
    downgrade = _proxy_downgrade(installed)
    hint = _proxy_install_hint(game_dir, compat)
    supplied, error = None, None
    if compat["capabilities"]["copy_proxy_dll"]["available"] and not downgrade:
        source = _proxy_source()
        if source["identity"]["kind"] == "missing":
            hint = source["problem"]
        elif source["problem"]:
            error = source["problem"]
        else:
            supplied = source["identity"]
    update = supplied is not None and supplied["sha256"] != compat["dinput8"]["sha256"]
    return supplied, dict(installed_version=installed, proxy_version=installed, proxy_downgrade_blocked=downgrade,
                          proxy_install_hint=hint, proxy_source_error=error, proxy_update_available=update)


def _offline_workspace(game, compat):
    # The existing export/round-trip API can stage text files in an empty directory.
    return not (game / "bf1.exe").exists() and all(item["kind"] == "missing" for item in
               (compat["dinput8"], compat["bf1bot"], *compat["hosts"].values()))


def _map_update(before, settings):
    if not before:
        raise ConfigError("未找到可编辑的 MapList.txt 地图轮换。")
    def change(text, values):
        current = parse_map_list(text)["mode"]
        if current is None:
            raise ConfigError("无法识别 MapList.txt 地图轮换，未写入。")
        # A loaded first row must not flatten a rotation containing several modes.
        return text if current == values["mode"] else update_map_list(text, values)
    return _ini_update_bytes(before, settings, change)


def _native_files(game, config, raw, write_config, upstream, names_text=None, *, alpha5=False):
    settings = dict(mod_config=config["mod_config"] if write_config else {},
                    operations={k: config["operations"][k] for k in raw.get("operations", {})})
    names = []
    if write_config or settings["operations"]:
        names.append(MOD_FILE)
    if config["map_list"]["mode"] is not None:
        names.append(MAP_FILE)
    if names_text is not None:
        names.append(NAME_FILE)
    before = _snapshot(game, names)
    desired = {}
    if NAME_FILE in before:
        desired[NAME_FILE] = names_text.encode("utf-8")
    if MOD_FILE in before:
        def update(text, values):
            return update_game_config(_alpha5_text(text) if alpha5 else text, values, upstream=upstream)
        changed = _game_document(before[MOD_FILE], settings, update)
        if changed or before[MOD_FILE] is not None:
            desired[MOD_FILE] = changed
    if MAP_FILE in before:
        desired[MAP_FILE] = _map_update(before[MAP_FILE], config["map_list"])
    return before, desired


def deploy_to_game_dir(config, game_dir, options=None):
    with WRITE_LOCK:
        return _deploy(config, _game_path(game_dir), options)


def _deploy(config, game_dir, options, *, launch_profile=None, remember=None):
    with diagnostics.Operation("game_deploy", "validate", game_dir="<GAME_DIR>") as op:
        options = _object({} if options is None else options, {"write_mod_config", "copy_proxy_dll", "restore_gameplay", "alpha_solo", "headless", "alpha_server"}, "options")
        for name, value in options.items():
            _check_field(value, boolean(False, ""), name)
        compat = resolve_compatibility(game_dir)
        native = compat["mode"] == "native"
        if compat["state"] == "navigation_mismatch":
            raise ConfigError(compat["reason"])
        supplied, proxy = _proxy_deployment(game_dir, compat)
        if options.get("copy_proxy_dll", True) and proxy["proxy_source_error"]:
            raise ConfigError(proxy["proxy_source_error"])
        copy_proxy = options.get("copy_proxy_dll", proxy["proxy_update_available"])
        if copy_proxy:
            if not compat["capabilities"]["copy_proxy_dll"]["available"]:
                raise ConfigError(compat["capabilities"]["copy_proxy_dll"]["reason"] if native else PROXY_INSTALL_HINT)
            if proxy["proxy_downgrade_blocked"]:
                installed = proxy["installed_version"]
                raise ConfigError(f"游戏目录已安装 v{installed}，请使用新版补丁包目录中的「参数控制台.bat」。")
            if supplied is None:
                raise ConfigError(proxy["proxy_install_hint"])
        if compat["mode"] == "blocked" and not copy_proxy and not _offline_workspace(game_dir, compat):
            raise ConfigError(compat["reason"])
        if launch_profile is not None and not copy_proxy:
            check_launch_proxy_layout(game_dir, compat)
        solo = options.get("alpha_solo", False)
        alpha = compat["upstream"] in ALPHAS
        if solo and not (alpha and native and compat["capabilities"]["test5_ai"]["available"]):
            raise ConfigError("Alpha 单人优化组件未就绪，请重新扫描。")
        # Both builds use the same OfflineAI settings, never the same binary.
        headless = options.get("headless", False)
        if headless and (solo or not compat["capabilities"]["UseDedicatedServer"]["available"]):
            raise ConfigError("独立开服仅支持 MSK v0.5 Alpha。")
        server = options.get("alpha_server", headless)
        if server and (not headless or not compat["capabilities"]["server_ai"]["available"]):
            raise ConfigError("独立服优化只能用于配套的 MSK v0.5 独立开服。")
        isolated = solo or server
        config_version = TEST5 if isolated else compat["upstream"]
        alpha5 = isolated and compat["upstream"] == ALPHA5
        if alpha5:
            config = alpha5_config(config)
        preview = _checked_preview(config, upstream=config_version)
        cfg = preview["config"]
        if native:
            for name in OFFLINE_FIELDS:
                if (alpha and not isolated) or not compat["capabilities"][name]["available"]:
                    cfg["mod_config"][name] = None
        write_config = options.get("write_mod_config", native or launch_profile is not None)
        install_hint = None if copy_proxy else proxy["proxy_install_hint"]
        op.fields.update(write_mod_config=write_config, row_count=preview["row_count"], copy_proxy_dll=copy_proxy)
        if launch_profile is not None:
            elite = cfg["elite_kits"]
            expected = []
            if not native and not cfg["rules"]["upstream_only"]:
                if elite["enabled"] and elite["max_per_team"] and elite["classes"]:
                    expected.append(ELITE_AI_MOD)
                if elite["player_enabled"]:
                    expected.append(ELITE_PLAYER_MOD)
            selected = launch_profile_status(game_dir, launch_profile, native=native, expected=expected)
            if not selected["ready"]:
                raise ConfigError("启动方案不可用：" + selected["reason"])
            if ((ELITE_AI_MOD in expected and not selected["ai_elite_ready"]) or
                    (ELITE_PLAYER_MOD in expected and not selected["player_elite_ready"])):
                raise ConfigError("所选资源方案不支持已启用的人机或玩家精英兵。")
        op.emit("Deployment preflight passed")
        op.stage = "snapshot"
        target = _alpha_settings(game_dir, server=server, alpha5=alpha5) if isolated else game_dir
        if native:
            names = preview["files"].get(NAME_FILE) if compat["capabilities"]["test5_priority"]["available"] else None
            before, desired = _native_files(target, cfg, config, write_config, config_version, names, alpha5=alpha5)
            if compat["upstream"] == ALPHA5 and (solo or headless):
                # Always enforce the simulation owner, even on a launch with no edits.
                if MOD_FILE not in before:
                    before.update(_snapshot(target, [MOD_FILE]))
                data = desired.get(MOD_FILE, before[MOD_FILE])
                desired[MOD_FILE] = _game_document(data, {"UseDedicatedServer": headless},
                                                  lambda text, values: _update_alpha5(text, values, isolated=isolated))
            # Older packages copied v0.3's opt-out into the isolated Alpha folder.
            if isolated and _alpha_disabled(target):
                before.update(_snapshot(target, [TWEAK_FILE]))
                desired[TWEAK_FILE] = _ini_update_bytes(
                    before[TWEAK_FILE], {"upstream_only": ("upstream_only", "0")},
                    lambda text, fields: _update_ini_section(text, {}, "rules", fields))
        else:
            files = list(DEPLOY_FILES if copy_proxy else (PATCH_FILE, SPOT_FILE, MOD_FILE, TWEAK_FILE))
            if MOD_FILE in files and not write_config and not operations_active(preview["config"]["operations"]):
                files.remove(MOD_FILE)
            if preview["config"]["bot_names"] is not None:
                if NAME_FILE not in files:
                    files.append(NAME_FILE)
            elif NAME_FILE in files:
                files.remove(NAME_FILE)
            if preview["config"]["map_list"]["mode"] is not None and MAP_FILE not in files:
                files.append(MAP_FILE)
            before = _snapshot(game_dir, files)
            desired = {name: preview["files"][name].encode("utf-8") for name in (PATCH_FILE, SPOT_FILE)}
            desired[TWEAK_FILE] = _ini_update_bytes(before[TWEAK_FILE], preview["config"], update_tweaks)
            if NAME_FILE in files:
                desired[NAME_FILE] = preview["files"][NAME_FILE].encode("utf-8")
            if preview["config"]["map_list"]["mode"] is not None:
                op.stage = "parse"
                desired[MAP_FILE] = _map_update(before[MAP_FILE], cfg["map_list"])
            if write_config:
                op.stage = "parse"
                cfg = preview["config"]
                if cfg["rules"]["upstream_only"] and options.get("restore_gameplay", True):
                    for prior in reversed(list_backups(game_dir)):
                        if MOD_FILE in prior["files"] or MOD_FILE in prior["absent"]:
                            backup = game_dir / BACKUP_ROOT / prior["id"]
                            metadata = read_json(backup / "manifest.json")
                            if metadata.get("upstream", compat["upstream"]) != compat["upstream"]:
                                continue
                            existed = MOD_FILE in prior["files"]
                            original = _game_document(_backup_file(backup, MOD_FILE, prior["config_bak"]).read_bytes()) if existed else ""
                            merged = _game_document(before[MOD_FILE], original, restore_gameplay)
                            desired[MOD_FILE] = merged if merged or existed else None
                            break
                    if options.get("restore_gameplay"):
                        # The stock scene restores first, then applies explicit edits made on top of it.
                        restored = desired.get(MOD_FILE, before[MOD_FILE])
                        def overlay(text, config):
                            return update_operations(update_mod_config(text, config["mod_config"]),
                                                     config["operations"], reset_existing=False)
                        merged = _game_document(restored, cfg, overlay)
                        if merged or restored is not None:
                            desired[MOD_FILE] = merged
                else:
                    desired[MOD_FILE] = _game_document(before[MOD_FILE], preview["config"], update_game_config)
            elif operations_active(preview["config"]["operations"]):
                # Ticket overrides are explicit numbers (-1 keeps the stock value), so
                # they are written even when the [Bots] switches are left untouched.
                op.stage = "parse"
                desired[MOD_FILE] = _game_document(before[MOD_FILE], preview["config"]["operations"],
                                                      update_operations)
            if copy_proxy:
                op.stage = "snapshot"
                desired[PROXY_FILE] = _proxy_dll_path().read_bytes()
                if hashlib.sha256(desired[PROXY_FILE]).hexdigest() != supplied["sha256"]:
                    raise ConfigError("待部署的代理已变化。")
        op.stage = "backup"
        if not isolated:
            ensure_vanilla_backup(game_dir)
        backup_id = _create_backup(target, before, desired, compat=compat)
        op.fields["backup_id"] = backup_id
        op.emit("Deployment backup created", target_files=list(desired))
        op.stage = "commit"
        if _snapshot(target, before) != before:
            raise ConfigError("部署前文件已变化，请重新读取。")
        if resolve_compatibility(game_dir) != compat:
            raise ConfigError("部署前上游或宿主已变化，请重新扫描。")
        try:
            changed = _commit(target, desired, before, op)
        except ConfigError as exc:
            op.fields["rollback_hint"] = f"Restore backup {backup_id} from the game directory panel"
            raise ConfigError(*exc.errors, f"backup available: {backup_id}") from exc
        op.stage = "verify"
        try:
            if _snapshot(target, desired) != desired:
                raise ConfigError("部署文件复核失败。")
            after = resolve_compatibility(game_dir)
            if copy_proxy:
                if (after["dinput8"] != supplied or after["bf1bot"] != compat["bf1bot"]
                        or after["hosts"] != compat["hosts"] or after["mode"] != "legacy_v03"):
                    raise ConfigError("代理部署后身份复核失败。")
            elif after != compat:
                raise ConfigError("部署期间上游或宿主已变化。")
            elite_profile = elite_profile_status(game_dir, [] if native else None)
            result = dict(game_dir=str(game_dir), backup_id=backup_id, written=changed, row_count=preview["row_count"],
                          elite_profile=elite_profile, proxy_install_hint=install_hint, compatibility=after,
                          capabilities=after["capabilities"])
            if alpha5 and launch_profile is None:
                _prepare_alpha(game_dir, target, after, {"data_path": ""})
            if launch_profile is not None:
                current = launch_profile_status(game_dir, launch_profile, native=native)
                if current != selected:
                    raise ConfigError("部署后资源方案与预检不一致。")
                name, args = _launch_arguments(game_dir, current, native, solo=target if isolated else None)
                if headless:
                    args = ("-server " + args).rstrip()
                if remember is not None:
                    remember(str(game_dir), "game", launch_profile=launch_profile)
                op.stage = "launch"
                if isolated:
                    exe = _prepare_alpha(game_dir, target, after, current)
                    _launch_alpha(exe, args, "SERVER" if server else "SOLO")
                elif headless:
                    os.startfile(str(game_dir / after["host"]), arguments=args, cwd=str(game_dir))
                else:
                    launch_native_client(game_dir, after, current, args)
                if alpha:
                    op.emit("Alpha launch submitted", launch_mode="solo" if solo else "server" if headless else "host",
                            executable=after["host"], game_build=after["game_build"], patch_version=RELEASE_VERSION)
                result.update(launched=True, host=after["host"], profile=name, arguments=args)
        except (OSError, ValueError) as exc:
            # Never replace a DLL that another installer switched during this transaction.
            op.stage = "rollback"
            undo = {n: before[n] for n in changed if n != PROXY_FILE or identify_upstream(game_dir / n) == supplied}
            _commit(target, undo, _snapshot(target, undo), op)
            raise ConfigError(f"{exc} 备份编号 {backup_id}") from exc
        op.stage = "commit"
        op.emit("Deployment committed", written=changed)
        return result


def deploy_and_launch(config, game_dir, options=None, *, profile="auto", remember=None):
    from gui.server import _game_launch_guard
    game = _game_path(game_dir)
    if not is_valid_launch_profile_key(profile):
        raise ConfigError("未知的启动方案。")
    dedicated = isinstance(options, dict) and options.get("headless") is True and options.get("alpha_server", True) is True
    with WRITE_LOCK, _game_launch_guard(game, strict=True, dedicated=dedicated):
        return _deploy(config, game, options, launch_profile=profile, remember=remember)


def _backup_contents(path):
    if not _safe_entry(path, directory=True) or not _safe_entry(path / "manifest.json"):
        raise ConfigError(f"backup not found: {path.name}", category="not_found")
    manifest = read_json(path / "manifest.json")
    if not isinstance(manifest, dict):
        raise ConfigError(f"invalid backup manifest: {path.name}")
    files, absent = manifest.get("files"), manifest.get("absent")
    for names in (files, absent):
        if not isinstance(names, list) or any(name not in DEPLOY_FILES for name in names) or len(names) != len(set(names)):
            raise ConfigError(f"invalid backup manifest: {path.name}")
    if set(files) & set(absent):
        raise ConfigError(f"invalid backup manifest: {path.name}")
    use_bak = manifest.get("config_bak") is True
    if any(not _safe_entry(_backup_file(path, name, use_bak)) for name in files):
        raise ConfigError(f"incomplete backup: {path.name}")
    return dict(id=path.name, files=files, absent=absent, config_bak=use_bak,
                upstream=manifest.get("upstream"))


def _backup_file(backup, name, config_bak):
    return backup.parent.parent / f"{MOD_FILE}.{backup.name}.bak" if config_bak and name == MOD_FILE else backup / name


def list_backups(game_dir):
    root = _game_path(game_dir) / BACKUP_ROOT
    with WRITE_LOCK:
        if not _safe_entry(root, directory=True):
            return []
        results = []
        for path in sorted(root.iterdir(), key=lambda p: (p.name[:15], int(p.name[16:] or "0")) if BACKUP_ID.fullmatch(p.name) else ("", 0), reverse=True):
            if BACKUP_ID.fullmatch(path.name):
                try:
                    results.append(_backup_contents(path))
                except (ValueError, OSError):
                    continue
    return results


def rollback_backup(game_dir, backup_id, *, alpha_solo=False, alpha_server=False):
    with diagnostics.Operation("game_rollback", "validate", game_dir="<GAME_DIR>") as op:
        game_dir = _game_path(game_dir)
        if not isinstance(backup_id, str) or not BACKUP_ID.fullmatch(backup_id):
            raise ConfigError("invalid backup ID")
        op.fields["backup_id"] = backup_id
        original = game_dir
        with WRITE_LOCK:
            compat = resolve_compatibility(original)
            isolated = alpha_solo or alpha_server
            if not isinstance(alpha_server, bool) or not isinstance(alpha_solo, bool) or alpha_solo and alpha_server:
                raise ConfigError("请只选择一个备份目录。")
            if isolated:
                if not compat["capabilities"]["test5_ai"].get("isolated") or (alpha_server and not compat["capabilities"]["server_ai"]["available"]):
                    raise ConfigError("请选择已验证的 Alpha 优化目录。")
                game_dir = _alpha_path(original, server=alpha_server)
            root = game_dir / BACKUP_ROOT
            op.stage = "backup"
            if not _safe_entry(root, directory=True):
                raise ConfigError("backup directory not found", category="not_found")
            backup = root / backup_id
            op.category = "config_parse_error"
            manifest = _backup_contents(backup)
            op.stage, op.category = "snapshot", None
            restore = {name: _backup_file(backup, name, manifest["config_bak"]).read_bytes()
                       for name in manifest["files"]} | dict.fromkeys(manifest["absent"])
            if compat["mode"] == "blocked" and not _offline_workspace(game_dir, compat):
                raise ConfigError(compat["reason"])
            metadata = read_json(backup / "manifest.json")
            if "sha256" in metadata:
                if any(hashlib.sha256(restore[n]).hexdigest() != metadata["sha256"].get(n) for n in manifest["files"]):
                    raise ConfigError("备份 SHA-256 不符，已停止回退。")
            if metadata.get("upstream") != compat["upstream"] and ("upstream" in metadata or compat["upstream"] in NATIVE_VERSIONS):
                raise ConfigError("备份上游身份与当前目录不符。")
            allowed = {MOD_FILE, MAP_FILE}
            if isolated:
                allowed.add(TWEAK_FILE)
            if compat["capabilities"]["test5_priority"]["available"]:
                allowed.add(NAME_FILE)
            if compat["upstream"] in NATIVE_VERSIONS and set(restore) - allowed:
                raise ConfigError("v0.4 仅允许回退原生配置。")
            if PROXY_FILE in restore:
                if (compat["mode"] != "legacy_v03" or compat["dinput8"]["kind"] != "proxy" or
                        (restore[PROXY_FILE] is not None and identify_upstream(backup / PROXY_FILE)["kind"] != "proxy")):
                    raise ConfigError("代理备份身份不匹配，拒绝覆盖 dinput8.dll。")
            before = _snapshot(game_dir, restore)
            if MOD_FILE in restore and before[MOD_FILE] is not None:
                prior = _game_document(restore[MOD_FILE])
                allowed = GAME_KEYS if isolated else GAME_KEYS_BY_VERSION.get(compat["upstream"], LEGACY_KEYS)
                merged = _game_document(before[MOD_FILE], prior, lambda text, old: restore_gameplay(text, old, allowed=allowed))
                if isolated and compat["upstream"] == ALPHA5:
                    merged = _game_document(merged, {"UseDedicatedServer": alpha_server}, _update_alpha5)
                if merged or restore[MOD_FILE] is not None:
                    restore[MOD_FILE] = merged
                if restore[MOD_FILE] != before[MOD_FILE]:
                    _create_backup(game_dir, {MOD_FILE: before[MOD_FILE]}, {MOD_FILE: restore[MOD_FILE]}, compat=compat)
            op.stage = "commit"
            _commit(game_dir, restore, before, op)
        op.stage = "rollback"
        op.emit("Deployment backup restored", restored=manifest["files"], removed=manifest["absent"])
        return dict(game_dir=str(original), backup_id=backup_id, restored=manifest["files"],
                    removed=manifest["absent"], upstream=compat["upstream"])


def _runtime_logs(game_dir):
    paths = (path for path in (game_dir / "reports").glob("runtime_*.log")
             if RUNTIME_NAME.fullmatch(path.name) and path.is_file())
    return sorted(paths, key=lambda p: (p.stat().st_mtime_ns, p.name), reverse=True)


def _numbers(text, *fields):
    tokens = dict((k, int(v)) for k, v in re.findall(r"\b([a-z_]+)=(\d+)\b", text))
    return {key: tokens[key] for key in fields if key in tokens}


def _solo_combat_report(last):
    settings = re.findall(rb"solo tuning global=(\d+) dealt=(\d+) taken=(\d+) bots=(\d+) aim=(\d+) boost=([01])", last)
    if not settings:
        return {}
    total, dealt, taken, bots, aim, boost = map(int, settings[-1])
    damage = f"上次读取 · 输出 {total*dealt/100:g}% · 承伤 {total*taken/100:g}% · 人机互伤 {total*bots/100:g}%"
    sight = f"上次读取 · 误差 {aim}% · 增强{'开' if boost else '关'}"
    current = last.rsplit(b"solo tuning ", 1)[-1]
    if b"team_hook=" in last:
        current = current.rsplit(b"test5 elite stage=world_reset", 1)[-1]
    samples = re.findall(rb"solo applied outgoing=(\d+) incoming=(\d+) bots=(\d+) unmatched=(\d+) "
                         rb"last=([\d.]+)/([\d.]+) aim_native=([\d.]+) aim_calls=(\d+) adjusted=(\d+)([^\r\n]*)", current)
    if not samples:
        return dict(aim_log=sight+" · 等待对局采样", damage_log=damage+" · 等待对局采样")
    out, inc, ai, skipped, before, after, native, calls, changes, extra = (x.decode("ascii") for x in samples[-1])
    proof = re.search(r" soldier=1 invalid=(\d+) ready=(\d+) firing=(\d+) spread=(\d+) "
                      r"hp_samples=(\d+) hp_down=(\d+) hit=([\d.]+)/([\d.]+) hp=([\d.]+)/(-?[\d.]+) "
                      r"taken_samples=(\d+) taken_down=(\d+) taken_hit=([\d.]+)/([\d.]+) taken_hp=([\d.]+)/(-?[\d.]+)", extra)
    if not proof:
        return dict(aim_log=sight+"。旧版只记录了瞄准计算，无法核实开火指令",
                    damage_log=damage+"。旧版记录来自载具，无法核实步兵扣血")
    invalid, ready, firing, spread, *pairs = proof.groups()
    damage += f"。步兵结算前调整输出 {out} 次、承伤 {inc} 次、人机互伤 {ai} 次"
    for label, multiplier, sample in (("玩家打人机", total*dealt, pairs[:6]), ("人机打玩家", total*taken, pairs[6:])):
        observed, lowered, raw, scaled, hp0, hp1 = sample
        if int(lowered):
            damage += f"。{label}确认扣血 {lowered} 次，最近原值 {raw} → 送入 {scaled}，生命值 {hp0} → {hp1}"
        elif multiplier != 10000:
            damage += f"。{label}配对 {observed} 次，尚未确认实际扣血"
    if int(skipped):
        damage += f"。另有 {skipped} 次未确认目标，已跳过"
    sight += f"。MSK 误差系数 {native}"
    if abs(float(native) * 100 - aim) >= 1:
        sight += "，与配置不一致，请重启对应模式"
    observed = re.findall(rb"alpha5 sight trigger=(\d+) types=(\d+) clouds=(\d+) crossed=(\d+) smoke=(\d+) "
                          rb"first=(\d+) pause=(\d+) shotgun=(\d+) rider=(\d+) failed=(\d+)",
                          current)
    if observed:
        pressed, types, clouds, crossed, smoke, first, pause, shotgun, rider, failed = map(int, observed[-1])
        sight += (f"。检测到扳机输入 {pressed} 次，放行 {firing} 次，其中额外偏移 {spread} 次。"
                  f"确认松开扳机 · 烟雾 {smoke} 次、首次瞄准 {first} 次、连射间隔 {pause} 次、"
                  f"霰弹枪 {shotgun} 次、骑兵限额 {rider} 次。识别烟弹 {types} 种，起爆 {clouds} 次，视线穿烟 {crossed} 次")
        if failed:
            sight += f"。有 {failed} 次松开扳机后回读失败"
    elif b"alpha5 host roster=" in last:
        sight += f"，额外偏移 {spread} 次。尚无扳机回读记录，无法确认停火"
    else:
        sight += f"，步兵开火指令 {firing} 次，其中额外偏移 {spread} 次"
    sight += "。按输入帧统计，不能据此推算命中率"
    return dict(aim_log=sight, damage_log=damage)


def test5_last_run(game, *, diy=False, loadout=False, rules=False, report=None):
    path = game / "bf1bot_test5.log"
    if not _safe_entry(path):
        return None
    with path.open("rb") as stream:
        size = path.stat().st_size
        start = max(0, size - 524288)
        stream.seek(start)
        last = stream.read(size-start)
        # A long Alpha match can fill the entire tail with periodic samples.
        # Include its actual client start before filtering by PID.
        if game.name in (ALPHA_SOLO, ALPHA_SERVER):
            blocks = [last]
            head = last
            while start and not re.search(rb"pid=\d+\] Alpha (?:solo v2|server v5) stage=(client|server|bootstrap|rejected)", head):
                length = min(start, 524288)
                start -= length
                stream.seek(start)
                blocks.append(stream.read(length))
                head = blocks[-1] + head[:64]
            last = b"".join(reversed(blocks))
    if game.name in (ALPHA_SOLO, ALPHA_SERVER):
        # A bootstrap process exits before MSK creates the actual game window.
        stages = list(re.finditer(rb"pid=(\d+)\] Alpha (?:solo v2|server v5) stage=(bootstrap|client|server|rejected)", last))
        if stages:
            stage = stages[-1]
            if stage[2] == b"rejected":
                return "启动参数未通过检查，请使用新版控制台。"
            if stage[2] == b"bootstrap":
                return "仅检测到引导进程，尚未确认游戏进程加载。"
            prefix = b"pid=" + stage[1] + b"]"
            last = b"\n".join(line for line in last[stage.start():].splitlines() if prefix in line)
            if b"stage=module_loaded" not in last:
                return "尚未确认加载 MSK 模组，请查看对应目录的日志。"
            # The proxy loads before MSK can accept or reject the host.
            # An older server's failure must not mask a subsequent launch.
            dedicated = game / "dedicated.log"
            if game.name == ALPHA_SERVER and _safe_entry(dedicated):
                with dedicated.open("rb") as stream:
                    stream.seek(max(0, dedicated.stat().st_size - 4096))
                    lines = stream.read().splitlines()
                if lines and lines[-1].startswith(b"[BF1 Server " + stage[1] + b"] Runtime did not start"):
                    status = ("上次独立服启动失败，MSK 未进入地图。请用新版控制台重新部署独立服，"
                              "启动记录见 BF1BOT_Alpha_Server/dedicated.log。")
                    if report is not None:
                        report.update(aim_log=status, damage_log=status, rules_log=status,
                                      loadout_log=status, cavalry_log=status)
                    return status
        elif b"Alpha solo v1" in last:
            return "旧版日志无法确认游戏进程，请用修订版重新启动单人。"
    last = last.rsplit(b"test5 AI start ", 1)[-1]
    if b"disabled: upstream_only" in last:
        return "原生模式，旧设置启用了仅运行原版模组"
    if b"cannot make pages writable (win32=5); nothing written" in last:
        status = "上次 MSK 代码页拒绝写入，增强瞄准误差、伤害倍率和让座均未加载。请部署新版并重启对应模式。"
        if report is not None:
            report.update(aim_log=status, damage_log=status, rules_log=status)
        return status
    if b"alpha5 host failed" in last:
        status = "上次离线主机接口校验失败，战斗和座位规则未启动。"
        if report is not None:
            report.update(aim_log=status, damage_log=status, rules_log=status)
        return status
    host = re.search(rb"alpha5 host roster=1 damage=([01]) aim=([01]) seats=([01]) panel=([01]) giant=([01])"
                     rb"(?: loadout=([01]) cavalry=([01]) vehicles=([01]) names=([01]) smoke=([01]) reaction=(\d+))?", last)
    latest_rules = re.findall(rb"alpha5 rules team=([01]) seats=([01]) drive=([01]) fixed=([01]) delay=(\d+) "
                              rb"grace=(\d+) respawn=(\d+) smoke=([01]) reaction=(\d+)", last)
    hooks = re.search(rb"team_hook=([01]) smoke_hook=([01])", last)
    has_loadout = b"test5_loadout installed=3" in last
    if host:
        damage, aim, seats, panel, giant, has_loadout, cavalry_on, vehicles, names, smoke, reaction = map(int, host.groups(b"0"))
        if latest_rules:
            team, seats, drive, fixed, delay, grace, respawn, smoke, reaction = map(int, latest_rules[-1])
        labels = [("伤害", damage), ("开火偏移", aim), ("换座", seats), ("巨兽上下车", giant)]
        if latest_rules:
            labels.extend([("自由换边", team), ("自动接替驾驶", drive), ("固定设施让位", fixed)])
        if host[6] is not None:
            labels.extend([("精英与配装", has_loadout), ("骑兵", cavalry_on), ("载具占用", vehicles), ("随机名", names)])
            if smoke:
                labels.append(("烟雾", smoke))
            if reaction:
                labels.append((f"霰弹延迟 {reaction} 毫秒", reaction))
        if game.name == ALPHA_SERVER:
            labels.append(("开服端控制", panel))
        host_status = "上次加载 · " + " · ".join(name + ("已加载" if active else "未启用") for name, active in labels)
        if latest_rules:
            host_status += f"。驾驶等待 {delay} 毫秒，空位预留 {grace} 毫秒，人机额外重生等待 {respawn} 秒"
        if hooks and hooks[2] == b"0":
            host_status += "。烟雾起爆接口未加载"
        samples = re.findall(rb"test5 perf roster bots=\d+ registered=(\d+)", last.rsplit(b"stage=world_reset", 1)[-1])
        if samples:
            counts = list(map(int, samples))
            host_status += f"。本图最近采样有 {counts[-1]} 名人机，最高 {max(counts)} 名"
        if report is not None:
            report.update(_solo_combat_report(last))
            if not damage:
                report["damage_log"] = "上次士兵伤害接口未加载，倍率没有应用。"
            if not aim:
                report["aim_log"] = "上次开火偏移接口未加载，仅使用 MSK 基础误差。"
            report["loadout_log"] = "配装已加载，等待读取记录。" if has_loadout else "上次精英部署和配装过滤未加载，请部署配套组件并重启。"
            report["cavalry_log"] = "骑兵已加载，等待交战记录。" if cavalry_on else "上次骑兵专项未加载。"
            report["rules_log"] = host_status
            actions = re.findall(rb"alpha5 behemoth action=(11|12) confirmed=([01])", last)
            if actions:
                action, ok = actions[-1]
                report["rules_log"] += "。最近一次巨兽" + ("登车" if action == b"11" else "下车") + ("已确认" if ok == b"1" else "未成功")
    if not host and rules and b"test5 rules v5:" not in last and b"test5 AI summary:" in last:
        return "规则版已安装，等待本版首次加载"
    if report is not None and (host or b"test5 rules v5:" in last):
        samples = re.findall(rb"test5 sample bots=(\d+) alive=(\d+) mounted=(\d+) moving=(\d+) still=(\d+) appeared=(\d+) disappeared=(\d+)", last)
        if samples:
            bots, alive, mounted, moving, still, entered, exited = map(int, samples[-1])
            report["movement_log"] = (f"上次采样 · 人机 {bots}，有角色 {alive}，乘车 {mounted}，"
                                      f"移动 {moving}，静止 {still}，角色出现 {entered}，离开 {exited}")
        events = re.findall(rb"test5 combat outgoing=(\d+) incoming=(\d+) bots=(\d+) other=(\d+)", last)
        if events:
            outgoing, incoming, bots, other = map(int, events[-1])
            report["combat_log"] = f"上次采样 · 玩家打出 {outgoing} 次，受到 {incoming} 次，人机互伤 {bots} 次，其他 {other} 次"
        if b"test5 rules unavailable:" in last:
            report["rules_log"] = "上次校验失败，载具、固定设施、伤害与人机等待规则未加载。"
        elif (host and cavalry_on) or b"test5 rules active " in last:
            if not host:
                report["rules_log"] = "上次已读取规则" + ("，已为玩家保留载具" if b"stage=reserved " in last else "")
            if game.name in (ALPHA_SOLO, ALPHA_SERVER):
                if not host:
                    report.update(_solo_combat_report(last))
                    report["cavalry_log"] = None
                cavalry = last.rsplit(b"solo cavalry ", 1)
                if len(cavalry) == 2:
                    world = cavalry[1].rsplit(b"test5 elite stage=world_reset", 1)[-1]
                    rider = re.findall(rb"solo rider peak=(\d+) redirected=(\d+) blocked=(\d+) fire=(\d+) lowered=(\d+) delayed=(\d+)", world)
                    if rider:
                        peak, redirected, blocked, fire, lowered, delayed = map(int, rider[-1])
                        focus = "未限制同时追踪人数" if cavalry[1].startswith(b"limit=0 ") else f"同时追踪峰值 {peak} 人"
                        subject = "真人骑兵合计" if game.name == ALPHA_SERVER else "你骑马时"
                        rejected = "超限跟踪采样" if host else "跳过选取目标"
                        report["cavalry_log"] = (
                            f"{subject} · {focus}，{rejected} {redirected} 次，拦下额外开火指令 {blocked} 次。"
                            f"剩余 {fire} 次开火指令中，{lowered} 次压低瞄点，{delayed} 次延迟跟枪。"
                            if peak or redirected or blocked or fire else "本图暂未记录到真人骑兵被步兵人机追踪。")
    if report is not None and (host or b"test5 priority v4:" in last):
        status = []
        if b"test5 priority unavailable" in last:
            status.append("接入失败，保留 MSK 行为")
        elif host or b"test5_priority installed=" in last:
            if hooks and hooks[1] == b"0":
                status.append("换边接口未加载")
            elif latest_rules:
                status.append("自由换边已开启" if latest_rules[-1][0] == b"1" else "自由换边已关闭")
            else:
                status.append("已加载")
            if game.name == ALPHA_SERVER:
                counts = re.findall(rb"test5 server roster humans=(\d+)", last)
                status.append(f"上次记录 {int(counts[-1])} 名真人" if counts else "等待服务端名单")
            elif b"test5 roster local=1" in last:
                status.append("已识别本地玩家")
            records = last.rsplit(b"test5 elite stage=world_reset", 1)[-1] if hooks else last
            change = records.rsplit(b"test5 team from=", 1)
            if len(change) == 2:
                request = change[1]
                checked = re.search(rb"test5 team check target=(\d+) actual=(\d+) teams=(\d+)/(\d+) confirmed=(\d)", request)
                if checked:
                    target, actual, a, b, ok = map(int, checked.groups())
                    status.append(f"已确认换边至队伍 {actual}，双方 {a} 对 {b}" if ok else
                                  f"换边未保持，目标队伍 {target}，现处队伍 {actual}")
                elif b"reason=roster" in request.splitlines()[0]:
                    status.append("名单已变化，请刷新后重新申请换边")
                elif b"confirmed=0" in request.splitlines()[0]:
                    status.append("最近一次换边失败，仍在原队")
                elif b"test5 team check unavailable" in request:
                    status.append("换边后名单有变，未能复核")
                else:
                    status.append("已请求换边，待队伍名单确认")
            elif host and not hooks:
                status.append("旧组件缺少已部署换边，请用新版控制台重新启动对应模式")
            elif latest_rules and latest_rules[-1][0] == b"1":
                status.append("本图尚未收到换边请求")
            if re.search(rb"test5 takeover [^\n]*confirmed=1", last):
                status.append("已确认接替驾驶")
            if b"confirmed=1 refill=1" in last:
                status.append("已确认换座和补位")
        else:
            status.append("未启用")
        report["priority_log"] = "上次启动 · " + " · ".join(status)
    if report is not None and loadout and has_loadout:
        recent = last.rsplit(b"test5 loadout v3:", 1)[-1]
        loaded = re.search(rb"elite=(\d+) limit=(\d+) cooldown=(\d+) weapons=(\d+) gadgets=(\d+)", recent)
        if loaded:
            mask, limit, delay, weapons, gadgets = map(int, loaded.groups())
            info = [f"人机精英每队 {limit} 人，冷却 {delay} 秒" if mask else "人机精英关闭",
                    f"禁用武器 {weapons} 项、道具 {gadgets} 项"]
            world = recent.rsplit(b"test5 elite stage=world_reset", 1)[-1]
            if b"stage=tripwire_blocked" in world:
                info.append("已拦截绊雷")
            if (weapons or gadgets) and b"stage=filtered " in (world if host else recent):
                info.append("已筛除禁用候选")
            if mask:
                modes = re.findall(rb"test5 elite mode=([A-Za-z0-9_]+)", last.rsplit(b"test5 elite stage=world_reset", 1)[-1])
                requests = re.findall(rb"test5 elite team=\d+ bot=\d+ stage=submit result=(\d+)", world)
                counts = re.findall(rb"test5 elite count active=(\d+)/(\d+) pending=(\d+) total=(\d+)/(\d+)(?: accepted=(\d+))?", world)
                spawned = re.findall(rb"test5 elite team=(\d+) bot=\d+ kit=([A-Za-z]+) stage=spawned", world)
                if not spawned and b"stage=selected" in world:
                    verified = world.count(b"stage=primary_verified")
                    info.append(f"配装通过 {verified} 次，部署获准 {requests.count(b'0')} 次")
                stages = re.findall(rb"test5 elite [^\r\n]*?stage=(\w+)", world)
                latest = stages[-1] if stages else None
                if counts:
                    a, b, pending, total_a, total_b = map(int, counts[-1][:5])
                    info.insert(0, f"最近采样在场 · 队伍 1 有 {a} 人，队伍 2 有 {b} 人，待确认 {pending} 人")
                    info.insert(1, f"本图累计确认出场 {total_a + total_b} 次（队伍 1 为 {total_a} 次，队伍 2 为 {total_b} 次）")
                if spawned:
                    team, name = spawned[-1]
                    key = name.decode("ascii")
                    title = "入侵者" if key == "Runner" else ELITE_CLASSES.get(key, "精英兵")
                    info.insert(0, f"最近出场 · 队伍 {int(team)} {title}")
                elif counts and counts[-1][5] and int(counts[-1][5]):
                    info.append(f"游戏已接受 {int(counts[-1][5])} 次精英部署请求，等待确认角色出场")
                elif b"stage=role_selector_unavailable" in last:
                    info.append("当前客户端的职业切换功能未通过检查，已保留普通步兵")
                elif latest in (b"build_rejected", b"loadout_rejected"):
                    info.append("精英配装未通过检查，已改回普通步兵")
                elif latest in (b"role_unavailable", b"role_restore_failed"):
                    info.append("本队步兵出生职业未能确认，已取消这次精英部署")
                elif requests and requests[-1] != b"0":
                    info.append(f"最近一次精英部署未获通过（返回码 {int(requests[-1])}），已释放名额")
                elif b"stage=spawn_unverified" in world:
                    info.append("角色已出现，未核实精英外观与主装备，已释放名额")
                elif b"stage=no_matching_kit" in world:
                    info.append("有队伍暂未找到匹配职业，先部署普通步兵")
                elif b"stage=not_deployed" in world or b"stage=loadout_rejected" in world:
                    info.append("精英配装未能出场，已释放名额")
                elif b"stage=primary_verified" in world:
                    info.append("已核对配装表，尚未确认精英兵出场")
                elif b"stage=selected" in world:
                    info.append("已选职业，尚未核对主装备")
                elif not counts:
                    info.append("暂无精英配装记录")
                if modes:
                    mode = modes[-1].decode("ascii")
                    info.insert(0, MODE_TITLES.get(mode, mode))
            report["loadout_log"] = "上次游戏读取 · " + " · ".join(info)
    if host and report is not None:
        if b"alpha5 player_elite stage=unavailable" in last:
            report["loadout_log"] += "。玩家精英兵未加载，请核对 v0.5 组件。"
        elif b"alpha5 player_elite stage=ready" in last:
            cards = re.findall(rb"alpha5 player_elite stage=(menu|simulation) team=([12]) ready=0x([0-9a-f]+) rejected=0x([0-9a-f]+)", last)
            if cards:
                stage, side, ready, rejected = cards[-1]
                where = "部署菜单" if stage == b"menu" else "主机"
                count = bin(int(ready, 16)).count("1")
                status = f"{where}队伍 {int(side)} 已识别 {count} 个职业"
                if int(rejected, 16):
                    status += "，部分职业校验未通过"
            else:
                status = "已加载，尚未读取地图职业"
            report["loadout_log"] += "。玩家精英兵 · " + status
    if host:
        return host_status
    match = re.search(rb"test5 AI summary: applied=(\d+)", last)
    if loadout and b"test5 loadout unavailable" in last:
        return "配装检查未通过，使用 MSK 配装"
    if loadout and b"test5_loadout installed=3" not in last:
        return "配装版已安装，等待首次启动" if match else "上次加载未通过，请查看 bf1bot_test5.log"
    if match:
        if diy and b"test5 AI controls v2" not in last:
            return "调校版已安装，等待首次启动"
        return f"上次加载 {int(match[1])} 处" + (" · 配装已加载" if loadout else "")
    return "上次加载未通过，请查看 bf1bot_test5.log"


def read_patch_log(path, pid=None):
    path = Path(path)
    if not path.is_file():
        return None
    sessions = {}
    latest = attached = None
    with path.open(encoding="utf-8-sig", errors="replace") as handle:
        for line in handle:
            match = PATCH_HEAD.match(line)
            if not match or (pid is not None and int(match["pid"]) != pid):
                continue
            body, current_pid = match["body"], int(match["pid"])
            attach = body.startswith("=== dinput8 proxy attach")
            if attach or current_pid not in sessions:
                sessions[current_pid] = dict(
                    pid=current_pid, **runtime.proxy_build_info(body if attach else ""),
                    patch_summary=None, watchdog=None, reverted=[], elite_startup=None, elite_deployment=None,
                    spot_engine=None, spot_hooks=None, spot_config=None, spot_stats=None, spot_stats_samples=[],
                )
            latest = sessions[current_pid]
            if attach:
                attached = latest
            elif body.startswith("elite_startup "):
                latest["elite_startup"] = _numbers(body, "ai_enabled", "player_enabled", "data_path_arg")
            elif body.startswith("elite_deployment ") and ("companion_missing_mask=" in body or "companion_ready_mask=" in body):
                status = _numbers(body, "companion_missing_mask", "companion_ready_mask", "ready_mask", "team",
                                  "carrier_match", "port_mask", "linked_mask", "blueprint_mask", "primary_mask", "rule_blocked_mask")
                if "companion_ready_mask" in status:
                    status["companion_missing_mask"] = 0
                latest["elite_deployment"] = status
            elif body.startswith("perf_topology "):
                topology = re.search(r"requested=(\w+) mode=([\w+]+) l3=(\d+)MB/(\d+)MB eff_tiers=(\d+).*?phys=(\d+) lps=(\d+) applied=([01])", body)
                if topology:
                    latest["topology"] = dict(zip(("requested","mode","l3_top","l3_next","tiers","cores","threads","applied"), topology.groups()))
            elif body.startswith("patch summary:"):
                latest["patch_summary"] = _numbers(body, "ok", "fail", "skipped")
            elif body.startswith("watchdog end:"):
                latest["watchdog"] = _numbers(body, "applied", "failed", "total")
            elif "REVERTED" in body:
                latest["reverted"].append(body)
            elif body.startswith("spot_engine "):
                latest["spot_engine"] = body.removeprefix("spot_engine ")
            elif body.startswith("spot_hooks "):
                if latest["spot_hooks"] is None:
                    latest["spot_hooks"] = dict(status=None, installed=None, watchdog=None)
                hooks = latest["spot_hooks"]
                if body.startswith("spot_hooks watchdog "):
                    hooks["watchdog"] = _numbers(body, "intact", "total")
                else:
                    hooks["status"] = body.removeprefix("spot_hooks ")
                    hooks["installed"] = _numbers(body, "installed").get("installed")
            elif body.startswith("spot_config "):
                latest["spot_config"] = _numbers(body, "inf", "veh", "aa", "bot_cd", "target_cd")
            elif body.startswith("spot_stats "):
                stats = _numbers(body, "total", "infantry", "vehicle", "aa")
                latest["spot_stats"] = stats
                latest["spot_stats_samples"].append(dict(time=match["time"], **stats))
    return attached or latest


def proxy_identity(patch):
    if patch is None:
        return None
    return {key: patch[key] for key in ("pid", "version", "build", "revision", "git_commit")}


def _file_info(path):
    try:
        info = path.stat()
    except FileNotFoundError:
        return dict(exists=False, size=None, mtime=None)
    directory = path.is_dir()
    return dict(exists=True, size=None if directory else info.st_size, mtime=info.st_mtime)


def test5_legacy_rules(text):
    """Only offer explicit, supported legacy keys. Keep all edits in the GUI draft."""
    values = {}
    for section, fields in (
        ("rules", RULE_PARAMETERS), ("vehicle_claims", VEHICLE_CLAIM_PARAMETERS),
        ("aircraft", AIRCRAFT_PARAMETERS | {"aa_acquisition_m": TEST5_RULES["aa_acquisition_m"]}), ("performance", PERFORMANCE_PARAMETERS),
        ("operations", {"vehicle_spawn_grace_ms": TEST5_RULES["vehicle_spawn_grace_ms"]}),
        ("mortar", {"aim_accuracy_pct": TEST5_RULES["aim_accuracy_pct"]}),
        ("fixed_weapons", {"use_frequency_pct": TEST5_RULES["use_frequency_pct"]}),
        ("vehicles", {"enable_bl9_howitzer": TEST5_RULES["enable_bl9_howitzer"]}),
    ):
        specs = {k: TEST5_RULES[k] for k in fields.keys() & TEST5_RULES.keys() if TEST5_RULES[k]["type"] != "enum"}
        values.update(_read_numeric_section(text, section, specs, include_defaults=False))
    for section, m, _ in _ini_lines(text):
        if section != "rules" or not m:
            continue
        key = m[2].lower()
        if key in ("team1_faction", "faction_weapons") and key not in values:
            val = _unquote(m[3]).strip().lower()
            if val in TEST5_RULES[key]["choices"]:
                values[key] = val
    for name, banned in _read_numeric_section(text, "rules", {k: RULE_PARAMETERS[k] for k in INFANTRY_BANS},
                                              include_defaults=False).items():
        if banned:
            values["class_weight_" + name[4:]] = 0
    respawn = _read_numeric_section(text, "respawn", RESPAWN_PARAMETERS, include_defaults=False)
    if "enabled" in respawn:
        values["RespawnEnabled"] = respawn["enabled"] and respawn.get("apply_to_bots", True)
    if "seconds" in respawn:
        values["RespawnSeconds"] = respawn["seconds"]
    if "bot_extra_seconds" in respawn:
        values["bot_extra_seconds"] = respawn["bot_extra_seconds"]
    return {k: v for k, v in values.items() if v is not None}


def inspect_game_dir(game_dir):
    with diagnostics.Operation("game_inspect", "validate", game_dir="<GAME_DIR>") as op:
        game_dir = _game_path(game_dir)
        op.stage = "inspect"
        with WRITE_LOCK:
            compat = resolve_compatibility(game_dir)
            _, proxy = _proxy_deployment(game_dir, compat)
            result = dict(
                game_dir=str(game_dir),
                files={name: _file_info(game_dir / name) for name in GAME_FILES},
                **proxy, upstream=compat["upstream"],
                compatibility=compat, capabilities=compat["capabilities"],
                elite_profile=elite_profile_status(game_dir, [] if compat["upstream"] in NATIVE_VERSIONS else None),
                test5_last_run=None, loadout_log=None,
                patch_log=None if compat["upstream"] in NATIVE_VERSIONS else read_patch_log(game_dir / LOG_FILE),
                runtime_logs=[dict(name=path.name, path=str(path), pid=int(RUNTIME_NAME.fullmatch(path.name)[1]),
                                   **_file_info(path)) for path in _runtime_logs(game_dir)[:20]],
                backups=list_backups(game_dir),
            )
            if compat["capabilities"]["test5_ai"]["available"]:
                run_dir = _alpha_path(game_dir) if compat["upstream"] in ALPHAS else game_dir
                if compat["upstream"] in ALPHAS:
                    result["solo_backups"] = list_backups(run_dir) if run_dir.is_dir() else []
                if compat["capabilities"]["server_ai"]["available"]:
                    server_dir = _alpha_path(game_dir, server=True)
                    result["server_backups"] = list_backups(server_dir) if server_dir.is_dir() else []
                    server_report = result["server_report"] = {}
                    server_report["test5_last_run"] = test5_last_run(server_dir, diy=True, loadout=True, rules=True, report=server_report)
                result["test5_last_run"] = test5_last_run(run_dir, diy=compat["capabilities"]["test5_diy"]["available"],
                    loadout=compat["capabilities"]["test5_loadout"]["available"],
                    rules=compat["capabilities"]["test5_rules"]["available"], report=result)
            try:
                mod_path = game_dir / MOD_FILE
                if _safe_entry(mod_path):
                    gameplay = _game_document(mod_path.read_bytes())
                    result["native_config"] = parse_mod_config(_alpha5_text(gameplay) if compat["upstream"] == ALPHA5 else gameplay)
                    result["native_switches"] = result["native_config"]["bots_switches"]
                    result["operations"] = parse_operations(gameplay)
                tweaks = game_dir / TWEAK_FILE
                text = _read_ini(tweaks) if _safe_entry(tweaks) else ""
                if compat["capabilities"]["test5_rules"]["available"]:
                    result["legacy_rules"] = test5_legacy_rules(text)
                    if compat["upstream"] == ALPHA5:
                        result["legacy_rules"] = {k: v for k, v in result["legacy_rules"].items() if k not in ALPHA5_CONFLICTS}
                aa = next((_win32_uint(m[3]) for section, m, _ in _ini_lines(text)
                           if section == "aircraft" and m and m[2].lower() == "aa_acquisition_m"), 800)
                result["aa_acquisition_m"] = max(300, min(1500, aa))
            except (ConfigError, OSError):
                result["settings_warning"] = "无法读取目录中的部分玩法设置。「保留」项以游戏文件为准。"
        patch = result["patch_log"]
        summary = None
        if patch:
            hooks = patch["spot_hooks"]
            summary = dict(**proxy_identity(patch), watchdog=patch["watchdog"],
                           reverted_count=len(patch["reverted"]),
                           spot_hooks=dict(installed=hooks["installed"], watchdog=hooks["watchdog"],
                                           status="installed" if hooks["installed"] else "reported") if hooks else None)
        op.emit("Game directory inspected", files={name: info["exists"] for name, info in result["files"].items()},
                patch_log=summary, backup_count=len(result["backups"]), runtime_log_count=len(result["runtime_logs"]))
        return result


def analyze_runtime_log(log_path_or_game_dir, *, game_dir=None):
    diagnostics.add_game_dir(game_dir)
    with diagnostics.Operation("runtime_log_verify", "validate") as op:
        return _analyze_runtime_log(log_path_or_game_dir, game_dir, op)


def _analyze_runtime_log(log_path_or_game_dir, game_dir, op):
    selected = Path(log_path_or_game_dir).expanduser().resolve()
    if selected.name.lower() == MOD_FILE or selected.name.lower().startswith(MOD_FILE + "."):
        raise ConfigError("config.txt 及其备份不能作为诊断日志读取。")
    if selected.is_dir():
        game_dir = selected
        diagnostics.add_game_dir(game_dir)
        candidates = _runtime_logs(game_dir)
        if not candidates:
            raise ConfigError(f"no runtime_<pid>.log found in {game_dir / 'reports'}", category="not_found")
        selected = candidates[0]
    elif not selected.is_file():
        raise ConfigError(f"runtime log not found: {selected}", category="not_found")
    name = RUNTIME_NAME.fullmatch(selected.name)
    pid = int(name[1]) if name else None
    if game_dir is None:
        game_dir = selected.parent.parent if selected.parent.name.lower() == "reports" else selected.parent
    else:
        game_dir = _game_path(game_dir)
    diagnostics.add_game_dir(game_dir)
    op.fields.update(game_dir="<GAME_DIR>", pid=pid)
    op.stage, op.category = "parse", "config_parse_error"
    patch_log = read_patch_log(game_dir / LOG_FILE, pid) if pid is not None else None
    op.fields["runtime_proxy"] = proxy_identity(patch_log)
    count, detail, objectives, points, ranges, movement = Counter(), [], Counter(), Counter(), [], []
    air_deployment = []
    try:
        with selected.open(encoding="utf-8", errors="replace") as handle:
            counts, plans, minutes, bots = runtime.read_log(handle, (count, detail, objectives, points, ranges),
                                                           movement, air_deployment)
        movement_counts, stalls, phases = runtime.movement_stats(movement)
        from_stuck, from_candidate = runtime.vault_delays(movement)
    except (KeyError, ValueError) as exc:
        raise ConfigError(f"malformed runtime telemetry: {type(exc).__name__}", category="config_parse_error") from exc
    op.stage, op.category = "verify_subprocess", None
    op.fields["active_minutes"] = minutes
    try:
        report = subprocess.run([sys.executable, "-X", "utf8", str(REPO / "tools" / "verify_runtime_log.py"), str(selected)],
                                capture_output=True, encoding="utf-8", errors="replace", check=False)
    except OSError as exc:
        raise ConfigError("runtime verifier could not start", category="subprocess_error") from exc
    op.fields["exit_code"] = report.returncode
    if report.returncode:
        # A verifier can echo file contents in stderr. Keep only the last
        # diagnostic line and let the log sanitizer redact it before truncation.
        stderr = report.stderr.rstrip().rpartition("\n")[2]
        op.fields["stderr"] = stderr
        raise ConfigError(f"runtime verifier exited {report.returncode}", category="subprocess_error")
    op.emit("Runtime verifier completed")


    def delay_stats(samples):
        return dict(count=len(samples), mean_seconds=mean(samples) / 1000 if samples else None,
                    median_seconds=median(samples) / 1000 if samples else None)

    accepted, detours = movement_counts["vault_native_accepted"], movement_counts["route_local_recovery_begin"]
    metrics = dict(
        active_minutes=minutes, effective_bots=sorted(map(int, bots)),
        events={name: dict(count=counts[name], per_minute=counts[name] / minutes if minutes else None)
                for name in runtime.BASE},
        telemetry=dict(count),
        vehicle_crew_plans=plans,
        autoboard_confirmed=len(detail),
        deployment=dict(choices=sum(objectives.values()), objectives=len(objectives), points=len(points),
                        air_assault=air_deployment,
                        squad_spawns=count["operations_defender_squad_spawn"],
                        front_distance_m=dict(min=min(ranges), median=median(ranges), max=max(ranges)) if ranges else None),
        movement=dict(
            counts=dict(movement_counts), stalls=len(stalls), stall_median_seconds=median(stalls) if stalls else None,
            phases=[dict(serial=p["serial"], begin_ms=p["begin"], end_ms=p["end"], prior_goals=len(p["prior"]),
                         changed_goals=len(p["delays"]), stale_goals=len(p["stale"] - p["delays"].keys()),
                         median_switch_seconds=median(p["delays"].values()) if p["delays"] else None)
                    for p in phases],
            vault=dict(candidates=movement_counts["vault_candidate"], accepted=accepted, detours=detours,
                       vault_ratio=accepted / (accepted + detours) if accepted + detours else None,
                       stuck_to_accept=delay_stats(from_stuck), candidate_to_accept=delay_stats(from_candidate)),
        ),
    )
    return dict(log_path=str(selected), pid=pid, metrics=metrics, report=report.stdout, patch_log=patch_log,
                spot_config=patch_log["spot_config"] if patch_log else None,
                spot_stats=patch_log["spot_stats"] if patch_log else None)


def _preset(path, preset_id, builtin):
    entry = read_json(path)
    config = entry["config"]
    if not builtin and isinstance(config, dict):
        switches = config.get("mod_config", {}).get("bots_switches", {})
        for retired in ("Squad", "Loadout", "Spawn", "Simulate", "RandomClassRanks", "GeometryProbe", "VehicleProbe"):
            switches.pop(retired, None)
    if not builtin and isinstance(config, dict) and "weapon_extensions" not in config:
        # Earlier user presets without this field selected only the baseline.
        config = config | {"weapon_extensions": {}}
    normalized = normalize_config(config)
    result = dict(id=preset_id, builtin=builtin, name=entry["name"], description=entry["description"], config=normalized)
    if not builtin and not any(normalized["mod_config"][k] is not None for k in TEST5_RULES):
        imported = {}
        for group in ("rules", "aircraft", "vehicle_claims", "performance", "respawn"):
            for k in config.get(group, {}):
                if k in TEST5_RULES:
                    imported[k] = normalized[group][k]
        for k in INFANTRY_BANS:
            if normalized["rules"][k]:
                imported["class_weight_" + k[4:]] = 0
        for _, group, k in WEAPON_INI_PARAMETERS:
            if k in TEST5_RULES and k in config.get("modules", {}).get(group, {}):
                imported[k] = normalized["modules"][group][k]
        timing = config.get("respawn", {})
        if "enabled" in timing:
            imported["RespawnEnabled"] = timing["enabled"] and timing.get("apply_to_bots", True)
        if "seconds" in timing:
            imported["RespawnSeconds"] = timing["seconds"]
        result["legacy_rules"] = imported
    return result


def _user_presets():
    return USER_DATA / "gui/presets/user" if PACKAGED else PRESETS / "user"


def list_presets():
    with WRITE_LOCK:
        entries = [_preset(PRESETS / f"{key}.json", key, True) for key in BUILTINS]
        users = _user_presets()
        if _safe_entry(users, directory=True):
            entries.extend(_preset(path, path.stem, False) for path in sorted(users.glob("user-*.json"))
                           if ID.fullmatch(path.stem) and _safe_entry(path))
    return entries


def _diagnostic_preset_id(preset_id):
    # User IDs contain a slug derived from the user-supplied display name.
    if preset_id in BUILTINS:
        return preset_id
    match = re.fullmatch(r"user-[a-z0-9-]+-([0-9a-f]{10})", preset_id)
    return f"user-<PRESET>-{match[1]}" if match else "<PRESET>"


def save_preset(name, description, config, *, upstream=V03):
    with diagnostics.Operation("preset_save", "validate") as op:
        if not isinstance(name, str) or not 1 <= len(name.strip()) <= 100:
            raise ConfigError("preset name must contain 1..100 characters")
        if not isinstance(description, str) or len(description) > 1000:
            raise ConfigError("preset description must contain at most 1000 characters")
        preview = _checked_preview(config, upstream=upstream)
        with WRITE_LOCK:
            op.stage = "commit"
            users = _user_presets()
            if not _safe_entry(users, directory=True):
                users.mkdir(parents=True, exist_ok=True)
            stem = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:40] or "preset"
            preset_id = f"user-{stem}-{uuid.uuid4().hex[:10]}"
            op.fields["preset_id"] = _diagnostic_preset_id(preset_id)
            item = dict(name=name.strip(), description=description, config=preview["config"])
            _atomic_write(users / f"{preset_id}.json", json_text(item).encode("utf-8"))
        op.emit("User preset saved", row_count=preview["row_count"])
        return dict(id=preset_id, builtin=False, **item)


def delete_preset(preset_id):
    with diagnostics.Operation("preset_delete", "validate") as op:
        if isinstance(preset_id, str):
            op.fields.update(preset_id=_diagnostic_preset_id(preset_id), builtin=preset_id in BUILTINS)
        if not isinstance(preset_id, str) or not ID.fullmatch(preset_id) or not preset_id.startswith("user-"):
            category = "security_guard" if isinstance(preset_id, str) and preset_id in BUILTINS else "validation_error"
            raise ConfigError("only user preset IDs can be deleted", category=category)
        with WRITE_LOCK:
            users = _user_presets()
            path = users / f"{preset_id}.json"
            if not _safe_entry(users, directory=True) or not _safe_entry(path):
                raise FileNotFoundError("user preset not found")
            op.stage = "commit"
            path.unlink()
        op.emit("User preset deleted")


def proxy_status():
    with diagnostics.Operation("proxy_status", "inspect") as op:
        result = _proxy_status()
        op.emit("Proxy status checked", exists=result["dll"]["exists"], needs_recompile=result["needs_recompile"],
                gcc_available=result["gcc_available"])
        return result


PROXY_OVERRIDE = None


def _proxy_dll_path():
    return PROXY_OVERRIDE or PROXY / PROXY_FILE


def _proxy_status():
    dll = _proxy_dll_path()
    candidate = _proxy_source()
    source = PROXY / "proxy.c"
    source_info, dll_info = _file_info(source), _file_info(dll)
    gcc = shutil.which("gcc") or next(
        (str(path) for location in (r"C:\msys64\ucrt64\bin", r"C:\msys64\mingw64\bin", r"C:\msys64\clang64\bin")
         if (path := Path(location) / "gcc.exe").is_file()), None,
    )
    return dict(dll=dict(path=str(dll), **dll_info), source=dict(path=str(source), **source_info),
                gcc_available=gcc is not None, gcc_path=gcc, needs_recompile=bool(candidate["problem"]),
                version=candidate["version"], problem=candidate["problem"])
