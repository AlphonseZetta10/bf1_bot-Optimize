"use strict";

const PARAM_LABELS = {
  RespawnEnabled: "自定义全员重生", GlobalDriver: "人机接替空驾驶位", FixedYield: "按 E 请求固定设施让位",
  OpsCrowding: "行动模式分散出生点", aa_acquisition_m: "飞机机组优先关注防空炮（米）", enable_bl9_howitzer: "凡尔登特殊固定炮位", SampleMovement: "记录人机移动", observe_combat: "记录受击次数", vehicle_spawn_grace_ms: "载具部署宽限（毫秒）",
  upstream_only: "仅运行原版模组",
  faction_weapons: "阵营武器池", team1_faction: "队伍 1 阵营",
  class_weight_assault: "突击兵权重", class_weight_medic: "医疗兵权重",
  class_weight_support: "支援兵权重", class_weight_scout: "侦察兵权重",
  prefer_antitank_gadgets: "突击兵优先反坦克装备", prefer_smoke_grenade: "优先烟雾手雷（%）",
  player_damage_dealt_percent: "玩家造成伤害（%）", player_damage_taken_percent: "玩家承受伤害（%）",
  ai_damage_percent: "人机互伤（%）", high_precision_timer: "1 毫秒计时精度",
  shotgun_reaction_ms: "霰弹枪首枪反应窗（毫秒）",
  smoke_sight: "烟雾遮挡人机视线",
  random_bot_names: "随机人机名",
  ban_assault: "禁用 AI 突击兵",
  ban_medic: "禁用 AI 医疗兵",
  ban_support: "禁用 AI 支援兵",
  ban_scout: "禁用 AI 侦察兵",
  respawn_cooldown_s: "重生冷却（秒）",
  classes: "可部署职业",
  player_enabled: "玩家精英兵",
  max_per_team: "每队上限",
  prefer_vcache_or_pcores: "CPU 亲和度模式",
  spread_infantry_path_work: "分摊步兵寻路",
  boost_priority: "进程优先级",
  disable_power_throttling: "关闭 Windows 进程节能节流",
  fixed_aa_pause_ticks: "定点防空炮每 32 tick 的停火时长",
  banned_weapons: "禁用 AI 武器",
  banned_gadgets: "自定义道具 ID（禁用 AI 道具）",
  soldier_damage_percent: "全局士兵伤害（%）",
  prefer_ammo_crate: "支援兵优先携带并自动投放弹药箱",
  max_distance_m: "距离上限",
  ai_targets: "向敌军 AI 集群投弹",
  tactical_smoke: "主动投掷战术烟雾",
  repair_bots_per_team: "每队维修兵人数",
  contact_mode: "接触时长模式",
  min_targets: "最少敌方目标数",
  cooldown_ticks: "冷却时间",
  heal_health_threshold: "医疗触发血量上限",
  search_radius_m: "支援搜索半径",
  max_vertical_diff_m: "允许高度差",
  ammo_reserve_threshold: "弹药触发备弹上限",
  remove_heal_score_bias: "移除医疗 -40 评分偏置",
  max_seat_limit: "最大席位扫描上限",
  max_horizontal_m: "自动上车水平距离",
  max_altitude_m: "自动上车高度差",
  team_vehicle_cap: "队伍载具人数阈值",
  team_limit: "每队迫击炮上限",
  disable_auto_refill: "禁止自动补弹（空弹自动离座）",
  dismount_cooldown_ticks: "离座后再部署冷却",
  failed_deploy_cooldown_ticks: "部署失败重试冷却",
  poll_interval_ticks: "迫击炮状态轮询间隔",
  post_shot_ticks: "AI 迫击炮射后间隔（值越大开火越慢，60–127）",
  aim_accuracy_pct: "人机迫击炮瞄准精度（%）",
  no_discharge_retry_ticks: "未出弹重试间隔",
  aa_acquisition_range_m: "防空炮索敌距离",
  aa_priority_bonus: "防空炮优先加分",
  near_best_ratio: "近优据点轮询比例",
  crowding_weight: "局部拥挤惩罚权重",
  crowding_cap: "局部拥挤惩罚上限",
  allow_heavy_mg: "允许使用定点重机枪（Heavy MG）",
  use_frequency_pct: "人机使用定点武器的频率（%）",
  no_target_approach_m: "无目标主动接近半径",
  standby_hold_m: "待机维持半径",
  max_height_diff_m: "定点武器高度差上限",
  sample_seconds: "停滞采样窗口",
  min_progress_m: "最小有效位移",
  total_stall_seconds: "累计停滞触发时间",
  obstruction_retry_ticks: "障碍后重算延迟",
  vault_fail_repath_ticks: "翻越失败重寻路延迟",
  prefer_lateral_detour: "优先 ±90° / ±135° 侧向绕行",
  low_motion_trigger_seconds: "低位移触发低探测时长",
  low_probe_height_m: "动态低探测线高度",
  low_motion_step_m: "低位移采样阈值",
  candidate_min_height_m: "候选障碍高度下限",
  candidate_max_height_m: "候选障碍高度上限",
  success_cooldown_ticks: "成功翻越冷却",
  probe_retry_ticks: "探测重试冷却基数",
  enable_auto_spot: "自动标记",
  spot_infantry_range_m: "步兵标记距离上限",
  spot_vehicle_range_m: "载具标记距离上限",
  spot_aa_range_m: "占用中防空炮标记距离上限",
  spot_bot_cooldown_ms: "单个人机标记冷却",
  spot_target_cooldown_ms: "同一目标重复标记冷却",
  spot_max_per_sec: "每秒原生标记调用上限",
  spot_min_interval_ms: "两次标记最小间隔（毫秒）",
  spot_fail_cooldown_ms: "引擎拒绝后的标记冷却（毫秒）",
  spot_mounted_interval_ms: "乘员射线标记最小间隔（毫秒）",
};

const MOD_SWITCH_LABELS = {
  EngineProcessors: "引擎处理器数量（实验）",
  SimulationCores: "按负载优先调度模拟线程",
  AimErrorBoost: "增强步兵瞄准误差",
  CavalryFocusLimit: "同时集火上限（人）",
  HorseAimPercent: "瞄向马身的概率（%）",
  CavalryLagMs: "跟枪延迟（毫秒）",
  ArmorResponse: "反装甲响应", Squad: "人机小队编号", TeamPriority: "满员换边", DriverDelay: "接替驾驶等待（毫秒）", PreferFastCores: "优先使用高性能核心", SeatPriority: "人机让座与补位", RandomBotNames: "随机人机名", AutoBoard: "自动登车",
  Navigate: "寻路（Navigate）",
  Combat: "射击战斗（Combat）",
  Support: "支援模块（Support）",
  Grenades: "手雷投掷（Grenades）",
  Vehicles: "地面载具（Vehicles）",
  VehicleDeploy: "载具部署（VehicleDeploy）",
  VehicleDrive: "载具驾驶（VehicleDrive）",
  Aircraft: "飞机空战（Aircraft）",
  AircraftCombat: "飞机交战（AircraftCombat）",
  Cavalry: "骑兵（Cavalry）",
  WaterTransport: "水上载具（WaterTransport）",
  Mortars: "迫击炮（Mortars）",
  Behemoths: "战争巨兽（Behemoths）",
  Traverse: "跨越障碍", SwimAssault: "泅渡进攻", MajorRoutes: "主路线导航",
  BayonetCharge: "刺刀冲锋",
  DefenderCounterattack: "防守方主动反击（关掉后防守交回原生 AI）",
};

const MODE_LABELS = {
  Conquest0: "征服", Breakthrough0: "行动 / 突破", Rush0: "突袭", Domination0: "抢攻",
  TeamDeathMatch0: "团队死斗", Frontlines0: "前线", AirAssault0: "空中突击",
};
const TICKETS = {
  InitialTickets: "第一营初始兵力", Battalion2Tickets: "第二营兵力", Battalion3Tickets: "第三营兵力",
  Battalion4Tickets: "第四营兵力", SectorMinimumTickets: "进入新区最低兵力", RetreatKillTickets: "撤退击杀返票",
};
const ELITES = {
  Sentry: "哨兵", SentrySMG: "冲锋枪哨兵", Flamethrower: "喷火兵",
  AntiTank: "坦克猎手", Raider: "战壕奇兵", Runner: "入侵者",
};
const choiceText = {
  ...MODE_LABELS, true: "开启", false: "关闭", auto: "自动", soft: "软优选", force: "强制优选",
  all: "全部核心", off: "关闭", loose: "宽松", strict: "严格", entente: "协约国", central: "同盟国",
  fast: "快速", stock: "原版",
};
Object.assign(PARAM_LABELS, MOD_SWITCH_LABELS, TICKETS, {
  match_mode: "游戏模式", mode: "地图轮换模式", bots: "人机数量", target_score: "征服目标分数",
  GrenadeTiming: "投掷节奏与密集接敌", TeamSupport: "普通医疗与补弹", MortarLimits: "迫击炮限额与间隔",
  FixedMG: "固定机枪使用", VaultTiming: "翻越判定与重试",
  UseDedicatedServer: "使用独立服务器进入对局", Enable60Hz: "服务器刷新率", AimErrorPercent: "瞄准误差（%）", UnlockAll: "玩家装备解锁", MaxVehicleCrewPerTeam: "每队载具乘员上限",
  defender_reinforcements: "防守方增援", bot_names: "人机名单", mortar_enabled: "允许部署迫击炮",
});

const weaponGroups = {
  "突击兵": {
    MP18: "MP 18", BerettaM1918: "Automatico M1918", Hellriegel1915: "地狱猛士 1915",
    Ribeyrolles: "利贝罗勒 1918", MaximSMG: "SMG 08/18", ChauchatSMG: "RSC 冲锋枪",
    Mauser1917Trench: "M1917 战壕卡宾枪", M1919Thompson: "歼灭者",
    RemingtonM10: "Model 10-A", BrowningA5: "12g 自动霰弹枪", Winchester1897: "M97 战壕枪",
    RemingtonModel1900: "Model 1900", SjogrenShotgun: "舍格伦惯性霰弹枪"
  },
  "医疗兵": {
    CeiRigottiM1895: "塞伊-里戈蒂", MauserSL1916: "Selbstlader M1916", Mondragon: "蒙德拉贡",
    WinchesterM1907: "M1907 SL", RemingtonModel8: "自动装填 8", Luger1906: "Selbstlader 1906",
    RSC1917: "RSC 1917", FedorovAvtomat: "费德洛夫自动步枪", GeneralLiuRifle: "刘将军步枪",
    FarquharHill: "法夸尔-希尔", BSAHowellM1916: "豪厄尔自动步枪", FedorovDegtyarev: "费德洛夫-捷格加廖夫"
  },
  "支援兵": {
    LewisMG: "刘易斯机枪", MadsenMG: "麦德森机枪", HotchkissM1909: "贝内特-梅西耶 M1909",
    Bergmann1915MG: "MG15 n.A.", BARM1918: "BAR M1918", HuotAutoRifle: "休奥特自动步枪",
    Chauchat: "绍沙轻机枪", ParabellumLMG: "Parabellum MG14/17", PerinoM1908: "佩里诺 1908",
    BrowningM1917: "M1917 机枪", MG0818: "轻型 MG 08/18", WinchesterBurtonLMG: "伯顿 LMR",
    BARM1918A2A2: "BAR M1918A2"
  },
  "侦察兵": {
    LeeEnfieldSMLE: "SMLE Mk III", Gewehr98: "Gewehr 98", SteyrManM1895: "Gewehr M.95",
    WinchesterM1895: "俄国 1895", SpringfieldM1903: "M1903", MartiniHenry: "马提尼-亨利",
    Lebel1886: "勒贝尔 1886", MosinNagant1891: "莫辛-纳甘 M91", VetterliVitaliM1870: "维特利-维塔利",
    CarcanoCarbineM1891: "卡尔卡诺 M91", Type38Arisaka: "三八式步枪", Enfield1917: "M1917 恩菲尔德",
    RossMkIII: "罗斯 Mk III", MosinNagantM38: "莫辛-纳甘 M38"
  },
  "副武器": {
    ColtM1911: "M1911", LugerP08: "鲁格 P08", MauserC96: "毛瑟 C96", Kolibri: "蜂鸟手枪",
    FN1903: "Mle 1903", Beretta1915: "Modello 1915", Bodeo1889: "博代奥 1889", BorchardtC93: "博查特 C93",
    Bulldog: "斗牛犬左轮", ColtPocket1903: "无击锤袖珍手枪", FrommerStop: "弗罗默 Stop",
    GasserM1870: "加塞尔 M1870", LancasterHowdah: "豪达手枪", MarsAutoPistol: "火星自动手枪",
    Mauser1914: "毛瑟 1914", SmithWesson: "三号左轮", SteyrM1912: "雷佩蒂尔 M1912",
    WebFosAutoRev: "自动左轮", Webley_MK6: "韦伯利 Mk VI", NagantM1895: "纳甘左轮",
    Obrez: "奥布雷兹", SingleActionArmyRevolver: "维和者"
  }
};

const EQUIPMENT_CLASS_LABELS = { assault: "突击兵", medic: "医疗兵", support: "支援兵", scout: "侦察兵" };

function equipmentItems(catalog, field, sharedField) {
  const out = [];
  const classes = (catalog && catalog.classes) || {};
  for (const [key, label] of Object.entries(EQUIPMENT_CLASS_LABELS)) {
    const cls = classes[key] || {};
    for (const item of Array.isArray(cls[field]) ? cls[field] : []) {
      if (item && item.id) out.push([label, item]);
    }
    if (sharedField==="sidearms") for (const item of cls.sidearms || []) out.push([label, item]);
  }
  const shared = (catalog && catalog.shared) || {};
  if (sharedField && Array.isArray(shared[sharedField])) {
    for (const item of shared[sharedField]) if (item && item.id) out.push([sharedField === "sidearms" ? "通用手枪" : "手雷", item]);
  }
  return out;
}

function equipmentName(item, prefix) {
  const faction={entente:"协约国",central:"同盟国",shared:"共用"}[item.faction];
  return prefix+" "+(item.name_cn || item.short || item.id)+(faction ? " · "+faction : "");
}

function weaponGroupPalette() {
  const palette = Object.assign({}, weaponGroups);
  const variants = {};
  for (const [group, item] of equipmentItems(app.equipment, "primary", "sidearms")) {
    variants[item.id] = equipmentName(item, group);
  }
  if (Object.keys(variants).length) palette["变体（精确）"] = variants;
  return palette;
}
const gadgetFolderGroups = {
  "医疗兵": {
    Syringe: "注射器 Syringe",
    MedicBag: "医疗箱 MedicBag",
    Bandages: "绷带 Bandages",
  },
  "支援兵": {
    AmmoBag: "弹药包 AmmoBag",
    AmmoPouch: "弹药袋 AmmoPouch",
    AmmoCrate: "弹药箱 AmmoCrate",
    Mortar: "迫击炮 Mortar",
  },
  "侦察兵": {
    FlareGun: "信号枪 FlareGun",
    TripWire: "绊索 TripWire",
  },
};

function gadgetGroupPalette() {
  const verified = {};
  for (const key of Object.keys(gadgetFolderGroups)) Object.assign(verified, gadgetFolderGroups[key]);
  const palette = { "常用（整类）": verified };
  for (const [label, item] of equipmentItems(app.equipment, "gadgets", "grenades")) {
    const bucket = palette[label] || (palette[label] = {});
    bucket[item.id] = item.id === "U_Wrench" ? "维修工具（扳手）" : item.name_cn || item.short || item.id;
  }
  return palette;
}
const damageKeys = ["soldier_damage_percent", "player_damage_dealt_percent", "player_damage_taken_percent", "ai_damage_percent"];
function classWeight(rules, cls) {
  return rules["ban_" + cls] ? 0 : rules["class_weight_" + cls];
}
function setClassWeight(rules, cls, weight) {
  if (!weight && !Object.keys(EQUIPMENT_CLASS_LABELS).some(k => k !== cls && classWeight(rules, k))) return false;
  rules["class_weight_" + cls] = weight;
  rules["ban_" + cls] = weight === 0;
  return true;
}
const mortarVariants = ["u_mortar", "u_mortar_he"];
function weaponPolicy(config, sw) {
  const m = config.modules, rules = config.rules || {}, stock = Boolean(rules.upstream_only);
  const bans = new Set((rules.banned_gadgets || "").toLowerCase().split(",").map(s => s.trim()));
  const mortar = m.mortar_nerf, fixed = m.fixed_weapons;
  const mortarBlocks = [];
  if (sw.Mortars === false) mortarBlocks.push("原模组「迫击炮」已关");
  if (!stock) {
    if (bans.has("mortar") || mortarVariants.every(k => bans.has(k))) mortarBlocks.push("道具清单禁用迫击炮");
    if (mortar.enabled && config.mortar_enabled === false) mortarBlocks.push("迫击炮部署已关");
    if (mortar.enabled && mortar.team_limit === 0) mortarBlocks.push("每队名额为 0");
  }
  const fixedBlock = !fixed.enabled ? "定点武器总开关已关" : fixed.use_frequency_pct === 0 ? "使用频率为 0%" : "";
  const seat = (key, name) => fixedBlock || (config.vehicle_claims?.[key] === 0 ? name + "占用比例为 0%" : "");
  return {stock, sw, bans, mortarBlocks, fixedBlock,
    mg: seat("stationary_mg", "机枪") || (!fixed.allow_heavy_mg ? "重机枪开关已关" : ""),
    aa: seat("stationary_aa", "防空炮"), gun: seat("stationary_gun", "野战炮")};
}
const moduleSwitches = {grenades:["Grenades"], dense_contact:["Grenades"], support:["Support"],
  vehicle_crew:["Vehicles"], driver_retry:["Vehicles"], autoboard:["Vehicles","AutoBoard"], aircraft_anti_aa:["Aircraft","AircraftCombat"]};
function gateNote(id, policy) {
  const off = (moduleSwitches[id] || []).filter(k => policy.sw[k] === false);
  return off.length ? `原模组已关闭${off.map(k => "「" + MOD_SWITCH_LABELS[k].split("（")[0] + "」").join("、")}；这里的参数不会重新开启该行为。` : "";
}
const airClaims = ["fighter","attack_plane","bomber","heavy_bomber","coastal_airship"];
const vehicleSwitches = ["Vehicles","VehicleDeploy","VehicleDrive","Aircraft","AircraftCombat","Cavalry","Behemoths","WaterTransport","AutoBoard"];
const quickRules = {
  trip: {label:"禁绊雷", ids:["U_TripWireBomb","U_TripWireGas","U_TripWireBurn"]},
  mortar: {label:"禁迫击炮", ids:["Mortar"], switches:["Mortars"],
           set:{"mortar_enabled":false,"modules.mortar_nerf.enabled":true,"modules.mortar_nerf.team_limit":0}},
  aa: {label:"禁防空炮", claims:["stationary_aa"]},
  air: {label:"禁飞机", switches:["Aircraft","AircraftCombat"], claims:airClaims},
  foot: {label:"纯步兵", switches:vehicleSwitches, allClaims:true},
};
let quickOwner, quickPrevious;
function quickFields(config, rule) {
  const fields = {...rule.set};
  for (const key of rule.switches || []) fields["mod_config.bots_switches."+key]=false;
  for (const key of rule.allClaims ? Object.keys(config.vehicle_claims) : rule.claims || [])
    fields["vehicle_claims."+key]=0;
  return fields;
}
function quickTarget(config, path) {
  const parts=path.split("."), key=parts.pop();
  return [parts.reduce((obj,part)=>obj[part], config),key];
}
function quickActive(config, rule) {
  const ids=config.rules.banned_gadgets.toLowerCase().split(",").map(x=>x.trim());
  return (rule.ids || []).every(id=>ids.includes(id.toLowerCase())) &&
    Object.entries(quickFields(config,rule)).every(([path,value])=>{
      const [obj,key]=quickTarget(config,path); return obj[key]===value;
    });
}
function setQuickRule(config, id, on, base) {
  if (quickOwner !== config) { quickOwner = config; quickPrevious = {}; }
  const rule = quickRules[id], previous = quickPrevious[id];
  const saved = {};
  for (const [path, value] of Object.entries(quickFields(config, rule))) {
    const [obj, key] = quickTarget(config, path);
    if (on) { saved[path] = obj[key]; obj[key] = value; }
    else if (obj[key] === value || (path.startsWith("mod_config.") && obj[key] == null)) {
      const [defaults, k] = quickTarget(base, path);
      obj[key] = previous?.[path] ?? defaults[k] ?? true;
    }
  }
  let ids = config.rules.banned_gadgets.split(",").map(s => s.trim()).filter(Boolean);
  for (const item of rule.ids || []) {
    const has = ids.some(s => s.toLowerCase() === item.toLowerCase());
    if (on) { saved[item] = has; if (!has) ids.push(item); }
    else if (!previous?.[item]) ids = ids.filter(s => s.toLowerCase() !== item.toLowerCase());
  }
  if (!on && id === "mortar" && mortarVariants.every(k => ids.some(s => s.toLowerCase() === k))) {
    ids = ids.filter(s => !mortarVariants.includes(s.toLowerCase()));
  }
  config.rules.banned_gadgets = ids.join(",");
  if (on) quickPrevious[id] = saved; else delete quickPrevious[id];
}

const $ = id => document.getElementById(id);
const app = {
  tab: "quick", playMode: "solo", serverOptimized:true, serverRoster:null, config: null, base: null, schema: null, presets: [], equipment: null, busy: false,
  gameDir: "", inspect: null, compatibility: null, capabilities: {}, options: null, restoreGameplay: false,
  online: false, initialized: false, preview: null, revision: 0, logRequest: 0, timer: null,
  controls: [], labels: new Map(), scene: "", invalid: new Set(),
};
function deepClone(obj) {
  return JSON.parse(JSON.stringify(obj));
}

function fmtBytes(n) {
  if (n == null) return "—";
  if (n < 1024) return `${n} B`;
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
  return `${(n / (1024 * 1024)).toFixed(2)} MB`;
}

function signatureOf(value) {
  return JSON.stringify(value, (_, v) => v && typeof v === "object" && !Array.isArray(v)
    ? Object.fromEntries(Object.keys(v).sort().map(k => [k, v[k]])) : v);
}

function make(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
function button(label, action, className) {
  const node = make("button", className, label);
  node.onclick = action;
  return node;
}
function message(id, text) {
  $(id).textContent = text;
  $(id).hidden = !text;
}
function toast(text, error = false) {
  clearTimeout(app.toastTimer);
  $("toast").classList.toggle("error", error);
  message("toast", text);
  app.toastTimer = setTimeout(() => { $("toast").hidden = true; }, error ? 7500 : 4500);
}
function options(select, entries, value) {
  select.replaceChildren(...entries.map(([key, label]) => {
    const item = make("option", "", label);
    item.value = key;
    return item;
  }));
  select.value = value;
}
function fold(title, className) {
  const node = make("details", className);
  node.append(make("summary", "", title));
  return node;
}
function card(title) {
  const node = make("div", "card");
  node.append(make("h2", "", title));
  return node;
}
function fieldGroup(...items) {
  const node = make("div", "fields");
  node.append(...items);
  return node;
}
function get(path, config = app.config) {
  return path.split(".").reduce((obj, key) => obj[key], config);
}
function set(path, value, config = app.config) {
  const [obj, key] = quickTarget(config, path);
  obj[key] = value;
}
function available(...keys) {
  return Boolean(app.compatibility && app.compatibility.mode !== "blocked" &&
    keys.every(k => app.capabilities[k]?.available === true && (!app.capabilities[k].isolated || app.playMode === "solo" || alphaServer())));
}
function reason(...keys) {
  return keys.map(key => app.capabilities[key]?.reason).find(Boolean) ||
    app.compatibility?.reason || "请在「高级与日志」检查游戏目录和版本配对。";
}
function legacy(...keys) {
  return app.compatibility?.mode === "legacy_v03" && available("legacy_v03", "patch_table", ...keys);
}
function nativeMode() {
  return app.compatibility?.mode === "native";
}
function stock() {
  return legacy("rules") && app.config.rules.upstream_only;
}
function supported(path) {
  const [group, key, subkey] = path.split(".");
  if (group === "mod_config") {
    if (!available("mod_config")) return false;
    if (key === "bots") return available("bots", "Count");
    if (key === "UseDedicatedServer") return playMode() === "host" && available(key);
    if (key === "match_mode") return available(key);
    if (subkey === "BayonetCharge") return available(subkey);
    return subkey ? available("bot_switches", subkey) : available(key);
  }
  if (group === "operations") return available("operations", key);
  if (group === "bot_names" && available("test5_priority")) return true;
  if (group === "map_list") return available("map_list");
  return legacy(group);
}
function versionName(version) {
  return ({"v0.5-alpha":"v0.5 Alpha", "v0.4-alpha":"v0.4 Alpha", "v0.4-test5":"v0.4 测试5", "v0.4-test4":"v0.4 测试4", "v0.3":"v0.3", proxy:"项目代理", unknown:"无法认证", unsafe:"文件异常", missing:"缺失"})[version] || "未检测";
}
function dirty() {
  return app.invalid.size > 0 || app.restoreGameplay || signatureOf(app.config) !== signatureOf(app.base);
}
function source(name, detail) {
  $("configSourceBadge").textContent = "配置来源 · " + name;
  $("configSourceBadge").title = detail;
}

// Reads may retry after a transport failure. A write, including a directory scan,
// must never be replayed when only its acknowledgement was lost.
const LAUNCHER_HELP = "请保持配置台启动窗口打开。窗口已关闭时，请双击补丁包内的「参数控制台.bat」，源码目录可运行 gui\\launch_gui.bat。";
const CONFIG_READS = new Set(["/api/preview", "/api/schema", "/api/state", "/api/presets", "/api/proxy/status", "/api/equipment", "/api/launch-options"]);

class LocalConnectionError extends Error {}

async function fetchResponse(url, opts, readOnly) {
  // Bound startup and preview waits. Log analysis, exports and writes can take longer.
  const attempts = readOnly ? 2 : 1;
  for (let attempt = 1; attempt <= attempts; attempt++) {
    const controller = readOnly && CONFIG_READS.has(url) ? new AbortController() : null;
    const timer = controller && setTimeout(() => controller.abort(), 20000);
    try {
      const response = await fetch(url, { ...opts, signal: controller?.signal });
      return { response, text: await response.text() };
    } catch {
      if (controller?.signal.aborted) throw new LocalConnectionError("读取本机配置服务超时，请重试。");
      if (attempt === attempts) {
        throw new LocalConnectionError(readOnly ? "无法读取本机配置服务的数据。"
          : "未收到本次操作的结果，请恢复连接并核对结果后再操作。");
      }
    } finally {
      clearTimeout(timer);
    }
    await new Promise(resolve => setTimeout(resolve, 350));
  }
}

async function api(method, url, body) {
  const opts = {method};
  if (body !== undefined) {
    opts.body = JSON.stringify(body);
    opts.headers = {"Content-Type": "application/json"};
  }
  const read = method === "GET" || ["/api/preview", "/api/proxy/status", "/api/logs/verify"].includes(url);
  const {response, text} = await fetchResponse(url, opts, read);
  let data;
  try {
    data = JSON.parse(text);
  } catch (error) {
    throw new LocalConnectionError(read ? "服务响应无法解析。" + error.message : "未收到有效回执，请核对结果后再操作。");
  }
  const trace = data?.request_id || response.headers.get("X-Request-Id");
  if (!response.ok || !data || typeof data !== "object" || Array.isArray(data)) {
    const msg = data?.error || "请求失败（HTTP " + response.status + "）";
    throw new Error(trace ? msg + " [追踪号 " + trace + "]" : msg);
  }
  return data;
}
function banner(text, retry = false) {
  $("bannerMessages").textContent = text;
  $("btnRetryConnection").hidden = !retry;
  $("globalBanner").hidden = !text;
}
function disconnected(error) {
  app.online = false;
  invalidate();
  banner(error.message + " " + LAUNCHER_HELP + " 在此页重试会保留编辑。", true);
}
async function single(action, label, requirePreview = false) {
  if (app.busy || !app.online || (requirePreview && !validDraft())) return;
  app.busy = true;
  app.task = label;
  updateActions();
  try {
    await action();
  } catch (error) {
    if (error instanceof LocalConnectionError) disconnected(error);
    toast(error.message, true);
  } finally {
    app.busy = false;
    updateActions();
  }
}
function clearSearch() {
  $("settingsSearch").value = "";
  $("searchResults").hidden = true;
}
function switchTab(tab, target) {
  app.tab = tab;
  clearSearch();
  for (const item of document.querySelectorAll("[data-tab]")) {
    const active = item.dataset.tab === tab;
    $("tab-" + item.dataset.tab).hidden = !active;
    if (active) {
      item.setAttribute("aria-current", "page");
      $("pageTitle").textContent = item.textContent.trim();
    } else item.removeAttribute("aria-current");
  }
  $("mainContent").scrollTop = 0;
  if (target) {
    for (let item = target; item; item = item.parentElement) {
      if (item.tagName === "DETAILS") item.open = true;
    }
    target.scrollIntoView({block:"center"});
    target.tabIndex = -1;
    target.focus({preventScroll:true});
  }
  if (tab === "advanced" && !app.logsLoaded) refreshLogs();
}
function search() {
  const query = $("settingsSearch").value.trim().toLowerCase();
  const results = $("searchResults");
  results.hidden = !query;
  results.replaceChildren();
  if (!query) return;
  for (const item of document.querySelectorAll("[data-tab]")) {
    const section = $("tab-" + item.dataset.tab);
    const hits = new Set();
    for (const node of section.querySelectorAll("[data-search], h2, summary")) {
      if (node.closest("[hidden]") && node.closest("[hidden]") !== section) continue;
      const name = node.dataset.search || node.textContent.trim();
      if (!name.toLowerCase().includes(query) || hits.has(name)) continue;
      if (!hits.size) results.append(make("small", "", item.textContent.trim()));
      hits.add(name);
      results.append(button(name.split(" | ")[0], () => switchTab(item.dataset.tab, node)));
    }
  }
  if (!results.childElementCount) results.append(make("small", "", "当前版本无匹配设置"));
}

function labelFor(path, spec) {
  if (alphaServer() && path === "mod_config.FixedYield") return "控制台请求固定设施让位";
  const key = path.split(".").at(-1);
  const suffix = key.endsWith("_ticks") ? "tick" : key.endsWith("_seconds") ? "秒" :
    key.endsWith("_m") ? "米" : key.endsWith("_ms") ? "毫秒" : "";
  const name = spec.label || PARAM_LABELS[key] || key;
  return suffix && !name.includes(suffix) ? name + "（" + suffix + "）" : name;
}

// Bind each control to a single leaf in the loaded document. Never reconstruct
// a configuration from the visible inputs. Some fields have two views.
function field(path, spec = get(path, app.schema), title = labelFor(path, spec)) {
  const key = path.split(".").at(-1);
  if (available("test5_diy") && path.startsWith("mod_config.") && spec.type === "bool") return nativeChoice(path, title);
  const nullable = spec.default === null;
  const rule = available("test5_rules") && path.startsWith("mod_config.") && (spec.rule || cavalryKeys.includes(key));
  const toggle = spec.type === "bool" && !nullable;
  const choose = Boolean(spec.choices) || (nullable && spec.type === "bool");
  const row = make("label", toggle ? "toggle" : "field");
  const input = make(choose ? "select" : "input");
  const name = make("span", "", title);
  row.dataset.search = title + " | " + path;
  row.title = spec.description || title;
  app.labels.set(path, title);
  input.dataset.path = path;
  input.setAttribute("aria-label", title);
  row.append(name, input);
  if (choose) {
    const choices = new Set(spec.choices || [true, false]);
    if (spec.type === "string" && get(path)) choices.add(get(path));
    const entries = Array.from(choices, v => [String(v), displayValue(path, v)]);
    if (nullable && (!nativeMode() || get(path) == null)) entries.unshift(["", rule ? "默认 · " + displayValue(path, spec.initial) : nativeMode() ? "由 MSK 决定" : "保留原值"]);
    options(input, entries, String(get(path) ?? ""));
  } else if (toggle) {
    input.type = "checkbox";
    input.setAttribute("role", "switch");
  } else if (["int", "float"].includes(spec.type)) {
    input.type = "number";
    input.min = spec.min;
    input.max = spec.max;
    input.step = String(spec.step ?? (spec.type === "int" ? "1" : "any"));
    input.required = !nullable;
    input.placeholder = rule ? "默认 " + spec.initial : nullable ? (nativeMode() ? "由 MSK 决定" : "保留原值") : spec.min + "–" + spec.max;
  } else input.type = "text";

  if (nativeMode() && nullable && !choose) {
    const hint = make("small");
    const actions = make("div", "choice-head");
    actions.append(hint, undoSetting(path));
    row.append(actions);
    app.controls.push(() => {
      const base = get(path, app.base);
      hint.textContent = (base == null ? rule ? "默认 " + spec.initial : "未指定" : "已配置 " + base) + " · 范围 " + spec.min + "–" + spec.max;
    });
    input.onblur = () => {
      if (input.value === "" && !app.invalid.has(input) && get(path, app.base) != null) {
        set(path, get(path, app.base));
        edit();
      }
    };
  }
  const weight = path.startsWith("rules.") && key.startsWith("class_weight_") && key.slice("class_weight_".length);
  const refresh = origin => {
    if (path === "modules.fixed_weapons.allow_heavy_mg") {
      const fixed = app.config.modules.fixed_weapons;
      input.disabled = !fixed.enabled || !fixed.use_frequency_pct || !app.config.vehicle_claims.stationary_mg;
    }
    if (origin === input || app.invalid.has(input)) return;
    const value = weight ? classWeight(app.config.rules, weight) : get(path);
    if (toggle) input.checked = Boolean(value);
    else if (input.value !== String(value ?? "")) input.value = value ?? "";
  };
  app.controls.push(refresh);
  input[choose || toggle ? "onchange" : "oninput"] = () => {
    app.invalid.delete(input);
    if (input.type === "number" && !input.validity.valid) {
      app.invalid.add(input);
    } else {
      clearInvalid(path);
      const value = toggle ? input.checked : nullable && input.value === "" ? null :
        choose ? (spec.choices || [true, false]).find(v => String(v) === input.value) :
        input.type === "number" ? input.valueAsNumber : input.value;
      if (rule && key.startsWith("class_weight_") && value === 0 &&
          Object.keys(EQUIPMENT_CLASS_LABELS).every(k => key === "class_weight_"+k || settingValue("mod_config.class_weight_"+k) === 0)) {
        refresh();
        toast("请至少保留一个权重大于 0 的步兵兵种。", true);
      } else if (weight) {
        if (!setClassWeight(app.config.rules, weight, value)) {
          refresh();
          toast("请至少保留一个可出场的步兵兵种。", true);
        }
      } else if (path.startsWith("weapon_extensions.") && !value) {
        delete app.config.weapon_extensions[key];
      } else set(path, value);
      if (path === "rules.upstream_only") app.restoreGameplay = false;
    }
    edit(input);
  };
  return row;
}
function groupFields(group, keys = Object.keys(app.schema[group])) {
  return fieldGroup(...keys.map(key => field(group + "." + key)));
}
function addModule(parent, key, top) {
  const {title, parameters} = app.schema.modules[key];
  const root = "modules." + key;
  const label = key === "support" ? "支援与维修" : key === "fixed_weapons" ? "固定武器" :
    key === "dense_contact" ? "密集接敌" : title;
  const enable = field(root + ".enabled", {type:"bool"}, label);
  const container = top ? parent : fold(label);
  if (!top) parent.append(container);
  container.append(enable);
  const fields = Object.entries(parameters);
  if (fields.length) {
    const panel = top ? fold(label + "参数 · " + fields.length + " 项") : container;
    if (top) container.append(panel);
    const grid = fieldGroup(...fields.map(([k, spec]) => field(root + "." + k, spec)));
    if (key === "mortar_nerf" && legacy("mortar_enabled")) {
      container.insertBefore(field("mortar_enabled", {type:"bool"}), panel);
    }
    panel.append(grid);
    for (const [keyName] of fields) app.labels.set(root + "." + keyName, label + " · " + app.labels.get(root + "." + keyName));
  }
  const note = make("p", "warning");
  container.append(note);
  app.controls.push(() => {
    const policy = currentPolicy();
    let hint = gateNote(key, policy);
    if (key === "mortar_nerf") hint = policy.mortarBlocks.join("、");
    if (key === "fixed_weapons") hint = policy.fixedBlock || [policy.aa, policy.mg, policy.gun].filter(Boolean).join("、");
    if (key === "aircraft_anti_aa" && get(root + ".aa_acquisition_range_m") === 1250 && get(root + ".aa_priority_bonus") === 500) {
      hint = "默认组合实际读取游戏配置中的索敌距离（" + app.inspect?.aa_acquisition_m + " 米）。";
    }
    note.textContent = hint;
    note.hidden = !hint;
  });
}
function currentPolicy() {
  const saved = app.inspect?.native_switches;
  const sw = Object.fromEntries(Object.entries(app.config.mod_config.bots_switches).map(([key, val]) => [key, val ?? saved?.[key]]));
  return weaponPolicy(app.config, sw);
}
const tuningInfo = {
  HealBelow:["开始治疗的血量","点","队友血量低于这个值就可接受治疗。数值越高，医疗兵越早出手。"],
  SupportRadius:["寻找队友的半径","米","范围越大，越愿意跑远一点给队友补给。"],
  AmmoBelow:["开始补弹的备弹量","发","队友剩余备弹不超过这个数就可以补给。"],
  SupportCooldown:["两次支援的间隔","tick","越短越频繁。无线电请求仍由 MSK 单独处理。"],
  SupportHeight:["允许的上下高差","米","调大后能考虑楼梯或不同楼层的队友。"],
  ThrowRange:["最远投掷距离","米","同时限制发现机会和准备投掷时的距离。"],
  ThrowTargets:["最少目标数","人","设为 1 时单个目标也会触发。调高后更偏向人群。"],
  ThrowSingle:["单目标等待时间","秒","遇到一个目标后至少等待多久再考虑投掷。"],
  ThrowDense:["密集目标等待时间","秒","遇到两个或更多目标时的等待。数值越小反应越快。"],
  ThrowPrepare:["准备与取消间隔","tick","同时控制准备、重置和取消之后的等待。"],
  ThrowRecovery:["投掷后冷却","tick","基础等待时间。人机各自还会有少量随机延迟。"],
  MortarCap:["每队同时部署上限","门","0 禁止这条部署路径。设为 1 可减少同队集中部署。"],
  MortarDismount:["离座后冷却","tick","离开后，至少等多久才能再次尝试部署。"],
  MortarFail:["部署失败后等待","tick","调大可减少在不合适的位置反复尝试。"],
  MortarPoll:["寻找位置间隔","tick","越短，检查部署机会越频繁。"],
  MortarPost:["发射后等待","tick","两次发射间的基础等待时间。"],
  MortarRetry:["未发射时重试间隔","tick","没有成功发射时，等多久再试一次。"],
  VaultMin:["最低障碍","米","低于此值的台阶不列入翻越候选。"],
  VaultMax:["最高障碍","米","高于此值就放弃翻越，仍需通过原生碰撞检查。"],
  VaultSuccess:["成功后冷却","tick","调大可减少连续翻越。"],
  VaultFail:["失败后重新寻路","tick","调小能更快尝试其他路线。"],
  VaultProbe:["探测重试间隔","tick","每次还会额外随机等待 0 到 5 tick。"],
  VaultStep:["低速移动阈值","米","单次水平位移低于此值时累积停滞时间。"],
};
const tuningGroups = {
  TeamSupport:["医疗与补弹","更早发现需要支援的队友","Support"],
  GrenadeTiming:["手雷投掷","调整投掷条件与频率","Grenades"],
  MortarLimits:["迫击炮限制","限制同一队同时部署的数量","Mortars"],
  VaultTiming:["障碍翻越","调整障碍高度与翻越间隔","Traverse"],
  FixedMG:["固定机枪","与野战炮共用名额，保留原生目标和空位检查",null],
};
function settingValue(path, config = app.config) {
  const value = get(path, config);
  if (value != null) return value;
  const key = path.split(".").at(-1);
  if (key in tuningGroups) return true;
  if (key === "Enable60Hz") return false;
  return get(path, app.schema).initial ?? null;
}
function putSetting(path, value) {
  clearInvalid(path);
  set(path, value === settingValue(path, app.base) ? get(path, app.base) : value);
}
function undoSetting(path) {
  const undo = button("撤销", () => {
    clearInvalid(path);
    set(path, get(path, app.base));
    edit();
  }, "link undo");
  undo.setAttribute("aria-label", "撤销" + app.labels.get(path));
  app.controls.push(() => {
    undo.hidden = get(path) === get(path, app.base) && ![...app.invalid].some(n => n.dataset.path === path);
  });
  return undo;
}
function nativeChoice(path, label) {
  const key = path.split(".").at(-1);
  const group = tuningGroups[key];
  const title = group ? group[0] : label.split("（")[0];
  const captions = key === "Enable60Hz" ? ["30 Hz","60 Hz"] : key === "UnlockAll" ? ["按等级","全解"] :
    group ? ["MSK 原版","使用优化"] : ["关闭","开启"];
  const box = make("div", "native-choice");
  const head = make("div", "choice-head");
  const status = make("small");
  const choices = make("div", "segments");
  app.labels.set(path, title);
  box.dataset.search = title + " | " + path;
  choices.setAttribute("role", "group");
  choices.setAttribute("aria-label", title);
  head.append(make("b", "", group ? "本组行为" : title), undoSetting(path));
  const buttons = captions.map((name, i) => {
    const option = button(name, () => {
      putSetting(path, Boolean(i));
      edit();
    });
    option.setAttribute("aria-label", title + " · " + name);
    return option;
  });
  choices.append(...buttons);
  box.append(head, choices, status);
  app.controls.push(() => {
    const now = settingValue(path), base = settingValue(path, app.base);
    const changed = get(path) !== get(path, app.base);
    buttons.forEach((b, i) => b.setAttribute("aria-pressed", String(now === Boolean(i))));
    const saved = base == null ? "由 MSK 决定" : captions[+base];
    status.textContent = changed ? "原来 " + saved + " → " + captions[+now] :
      base == null ? "未指定，由 MSK 决定" : get(path, app.base) == null ? "默认 · " + saved : "已配置 · " + saved;
    box.classList.toggle("edited", changed);
  });
  return box;
}
function tuneNumber(key, info = tuningInfo[key]) {
  const path = "mod_config." + key;
  const spec = get(path, app.schema);
  const [label, unit, help] = info;
  app.labels.set(path, label);
  const row = make("div", "tune-number");
  const head = make("div", "tune-head");
  const line = make("div", "tune-input");
  const note = make("small", "tune-note");
  const range = make("input"), number = make("input");
  row.dataset.search = label + " | " + help + " " + key;
  range.type = "range";
  number.type = "number";
  number.required = true;
  number.dataset.path = path;
  for (const control of [range, number]) {
    control.min = spec.min;
    control.max = spec.max;
    control.step = String(spec.step);
    control.setAttribute("aria-label", label + "（" + unit + "）" + (control === range ? "滑块" : ""));
    control.oninput = () => {
      if (!control.validity.valid) app.invalid.add(number);
      else putSetting(path, control.valueAsNumber);
      edit(control);
    };
  }
  const reset = button("默认 " + spec.initial, () => {putSetting(path, spec.initial); edit();}, "link mini-reset");
  reset.setAttribute("aria-label", "恢复" + label + "默认值 " + spec.initial);
  head.append(make("b","",label), undoSetting(path), reset);
  line.append(range, number, make("span", "", unit));
  row.append(head, make("p","",help), line, note);
  app.controls.push(origin => {
    const current = settingValue(path), saved = settingValue(path, app.base);
    const invalid = app.invalid.has(number);
    if (!invalid && origin !== number) number.value = String(current);
    if (origin !== range) range.value = String(current);
    const rate = settingValue("mod_config.Enable60Hz") ? 60 : 30;
    const seconds = unit === "tick" ? "  ·  约 " + +(current / rate).toFixed(2) + " 秒（" + rate + " Hz）" : "";
    const old = current !== saved ? "  ·  原来 " + saved + " " + unit : "";
    note.textContent = invalid ? "请填写 " + spec.min + " 至 " + spec.max + "，步长 " + spec.step :
      spec.min + " – " + spec.max + " " + unit + seconds + old;
    reset.disabled = current === spec.initial && !invalid;
    reset.textContent = (reset.disabled ? "默认 " : "恢复默认 ") + spec.initial;
    row.classList.toggle("edited", current !== saved);
    row.classList.toggle("invalid", invalid);
  });
  return row;
}
function buildTuning(root) {
  const nav = make("div","card tuning-guide");
  const title = make("div","split");
  const stats = make("small","tune-count");
  const links = make("div","row");
  links.append(stats, button("预设管理", () => switchTab("advanced", $("presetSelect")), "link"));
  title.append(make("h2","","人机调校"), links);
  const jumps = make("div","tune-jumps");
  nav.append(title, make("p","","选择想改的行为，拖动滑块或输入数字。点「部署配置」后，下次启动游戏生效。"), jumps);
  root.append(nav);
  app.controls.push(() => {
    const n = Object.keys(tuningGroups).filter(k => settingValue("mod_config." + k)).length;
    const pending = changes().filter(c => c.path.startsWith("mod_config.") && c.path.split(".")[1] in OFFLINE_KEYS).length;
    stats.textContent = pending ? pending + " 项待部署" : n + " / 5 组使用优化";
  });
  for (const [group, [label, intro, gate]] of Object.entries(tuningGroups)) {
    const path = "mod_config." + group;
    const keys = Object.keys(tuningInfo).filter(k => app.schema.mod_config[k].group === group);
    const panel = fold(label, "card tune-group");
    panel.open = group === "TeamSupport";
    const status = make("small","group-state");
    const summary = panel.children[0];
    summary.append(status);
    const jump = button(label, () => {
      panel.open = true;
      panel.scrollIntoView({block:"start",behavior:"smooth"});
    });
    jumps.append(jump);
    const info = make("div","tune-intro");
    const note = make("div","tune-explain");
    const blocked = make("div","tune-block");
    const enable = button("开启人机功能", () => {
      putSetting("mod_config.bots_switches." + gate, true);
      edit();
    },"link");
    const warning = make("span");
    blocked.append(warning, enable);
    note.append(make("p","",intro + (keys.length ? "。切回 MSK 原版后，本组数值保留但不生效。" : "。本组只切换行为。")),blocked);
    info.append(note, nativeChoice(path,label));
    panel.append(info);
    const body = make("div","tune-body");
    const main = make("div","tune-grid");
    for (const key of keys.slice(0,2)) main.append(tuneNumber(key));
    body.append(main);
    if (keys.length > 2) {
      const extra = fold("更多参数 · " + (keys.length-2+(group === "MortarLimits" ? 1 : 0)) + " 项","more-tuning");
      const grid = make("div","tune-grid");
      for (const key of keys.slice(2)) grid.append(tuneNumber(key));
      if (group === "MortarLimits") grid.append(nativeChoice("mod_config.ExitEmpty","弹尽后离座"));
      extra.append(grid);
      body.append(extra);
    }
    if (keys.length) {
      const actions = make("div","tune-actions");
      const allKeys = [...keys,...(group === "MortarLimits" ? ["ExitEmpty"] : [])];
      const reset = button("恢复本组默认值", () => {
        for (const k of allKeys) putSetting("mod_config." + k, app.schema.mod_config[k].initial);
        edit();
      },"link");
      const undo = button("撤销本组修改", () => {
        for (const k of [group,...allKeys]) {
          clearInvalid("mod_config." + k);
          app.config.mod_config[k] = app.base.mod_config[k];
        }
        edit();
      },"link");
      actions.append(undo, reset);
      body.append(actions);
      app.controls.push(() => {
        undo.disabled = ![group,...allKeys].some(k => app.config.mod_config[k] !== app.base.mod_config[k]) &&
          ![...app.invalid].some(n => allKeys.includes(n.dataset.path.split(".").at(-1)));
      });
      panel.append(body);
    }
    app.controls.push(() => {
      const on = settingValue(path);
      const paused = gate && app.config.mod_config.bots_switches[gate] === false;
      const summaryValues = keys.slice(0,2).map(k => {
        const [name,unit] = tuningInfo[k];
        const value = settingValue("mod_config."+k);
        if (unit === "tick") {
          const hz = settingValue("mod_config.Enable60Hz") ? 60 : 30;
          return name + "约 " + +(value / hz).toFixed(2) + " 秒";
        }
        return name + " " + value + " " + unit;
      });
      const bad = [...app.invalid].some(n => keys.includes(n.dataset.path.split(".").at(-1)));
      status.textContent = bad ? "数值待修正" : !on ? "MSK 原版" : paused ? "对应人机功能已关" : summaryValues.join("  ·  ") || "已使用优化";
      panel.classList.toggle("paused", !on || Boolean(paused));
      blocked.hidden = !on || !paused;
      if (paused) warning.textContent = "人机的「" + MOD_SWITCH_LABELS[gate].split("（")[0] + "」已关闭，以下设置暂不生效。";
      const disabled = !on && !bad;
      for (const el of body.querySelectorAll("input, .segments button")) el.disabled = disabled;
      for (const el of body.querySelectorAll(".mini-reset")) el.hidden = disabled;
    });
    root.append(panel);
  }
}
const OFFLINE_KEYS = {...tuningGroups,...tuningInfo,ExitEmpty:true};
const priorityKeys = ["TeamPriority","SeatPriority","RandomBotNames","DriverDelay","PreferFastCores"];
const cavalryKeys = ["CavalryFocusLimit","HorseAimPercent","CavalryLagMs"];
const loadoutKeys = ["EliteBots","ElitePerTeam","EliteCooldown","EliteMask","banned_weapons","banned_gadgets"];
const ruleKeys = () => Object.keys(app.schema.mod_config).filter(k => app.schema.mod_config[k]?.rule && supported("mod_config."+k));
const oldTuningKeys = () => Object.keys(OFFLINE_KEYS).filter(k => supported("mod_config."+k));
const loadoutPath = path => path.startsWith("mod_config.") && (loadoutKeys.includes(path.slice(11)) ||
  available("test5_rules") && app.schema.mod_config[path.slice(11)]?.live === true);
function applyTime() {
  const items = changes();
  if (alphaAI()) {
    const combat = ["AimErrorPercent","AimErrorBoost",...cavalryKeys,...damageKeys];
    if (alpha5Host()) combat.push("TeamPriority","SeatPriority","DriverDelay","GlobalDriver","FixedYield",
      "vehicle_spawn_grace_ms","bot_extra_seconds","smoke_sight","shotgun_reaction_ms",
      "SampleMovement","observe_combat",...Object.keys(app.schema.vehicle_claims));
    const live = items.filter(item => item.path.startsWith("mod_config.") && combat.includes(item.path.slice(11))).length;
    if (live) return live === items.length ? "部署后当前对局自动更新，重新扫描可看记录" :
      "部署后战斗规则自动更新，配装随重生更新，启动参数下次开局生效";
  }
  const count = items.filter(item => loadoutPath(item.path)).length;
  if (!count) return "部署后下次启动生效";
  return count === items.length ? "部署后人机下次配装生效" : "部署后配装随重生更新，其他设置下次启动生效";
}


function buildCombat() {
  app.priorityResult = null;
  app.cavalryResult = null;
  const host = alpha5Host();
  const root = $("combatSettings");
  root.replaceChildren();
  $("combatUnavailable").hidden = available("friends") || available("test5_ai") || legacy("modules", "rules");
  if (available("test5_diy","GrenadeTiming")) buildTuning(root);
  else if (available("test5_ai","GrenadeTiming")) {
    const ai = card("测试5 · 离线人机优化");
    ai.append(make("p", "", "五组默认开启。选择关闭可单独恢复原生行为，部署后下次启动生效。冷却按服务器 tick 计算。"),
      groupFields("mod_config", ["GrenadeTiming","TeamSupport","MortarLimits","FixedMG","VaultTiming"]));
    root.append(ai);
  }
  $("combatReason").textContent = reason("modules", "rules");
  if (legacy("rules") || legacy("modules") || supported("mod_config.AimErrorPercent")) {
    const core = card(host ? "步兵瞄准与烟雾" : "战斗行为与难度");
    app.sightSettings = core;
    root.append(core);
    const main = fieldGroup();
    if (supported("mod_config.AimErrorPercent")) main.append(field("mod_config.AimErrorPercent"));
    if (available("test5_rules")) {
      main.append(field("mod_config.shotgun_reaction_ms"),field("mod_config.smoke_sight"));
      main.append(make("p","",host ?
        "霰弹枪首枪延迟只影响 8 米内的真人目标。烟雾弹起爆后，步兵人机视线穿过烟区就会暂停跟枪和开火。" :
        "首枪反应窗只影响 8 米内刚发现你的霰弹枪人机。烟雾遮挡按投掷记录估算，远处暂停开火，近处间歇盲射。"));
    }
    if (legacy("rules")) main.append(field("rules.shotgun_reaction_ms"), field("rules.smoke_sight"));
    core.append(main);
    if (alphaAI() && supported("mod_config.AimErrorBoost")) {
      const note = make("p","");
      core.append(field("mod_config.AimErrorBoost"),note,
        battleReading("aim_log","等待步兵开火记录。"), button(host ? "刷新开火与烟雾记录" : "刷新瞄准记录", refreshBattleReport, "link"));
      app.controls.push(() => {
        const pct = get("mod_config.AimErrorPercent") ?? 100;
        const boost = settingValue("mod_config.AimErrorBoost") && pct > 100;
        const extra = pct - 100;
        note.textContent = "基础误差为原版的 " + Number((pct/100).toFixed(2)) + " 倍。" +
          (boost && host ? "发现新目标后等待约 " + Math.floor(extra*140/100) + "–" + Math.floor(extra*220/100) +
            " 毫秒再开火，跟枪放慢，每轮连射间隔约 " + Math.floor(extra*1.5) + " 毫秒。" : "") +
          (boost ? "步兵发出开火指令时，每人另有独立偏移，每 0.35 秒更新。数值越高，偏移范围越大。" :
            "开启增强并将误差调到 100% 以上，可让人机更容易打偏。") +
          "部署后当前对局自动更新。";
      });
    } else if (nativeMode()) core.append(make("p", "", "瞄准误差越大，人机通常越容易打偏。100% 是旧版基准，当前版本的实际倍率还需进图验证。"));
    if (available("test5_diy")) {
      const strengths = make("div","tune-jumps");
      for (const [value, caption] of [[175,"轻松 · 175%"],[100,"标准 · 100%"],[70,"挑战 · 70%"]]) {
        const choice = button(caption, () => { putSetting("mod_config.AimErrorPercent", value); edit(); });
        app.controls.push(() => choice.setAttribute("aria-pressed", String(app.config.mod_config.AimErrorPercent === value)));
        strengths.append(choice);
      }
      main.append(strengths);
    }
    if (legacy("rules") || available("test5_rules")) {
      core.append(button("推荐反应窗与烟雾遮挡", () => {
        if (available("test5_rules")) {
          putSetting("mod_config.shotgun_reaction_ms",400);
          putSetting("mod_config.smoke_sight",true);
        } else Object.assign(app.config.rules, {shotgun_reaction_ms:400, smoke_sight:true});
        edit();
      }, "link"));
    }
    if (legacy("modules")) {
      for (const key of ["mortar_nerf", "grenades", "support"]) addModule(core, key, true);
      const movement = fold("移动与战术", "card");
      for (const key of ["dynamic_deploy", "frontline_fix", "dense_contact", "stuck_recovery", "vault_optimization"]) addModule(movement, key);
      root.append(movement);
    }
  }
  if (alphaAI() && supported("mod_config.CavalryFocusLimit")) {
    const cavalry = card("人机对骑兵的瞄准与集火");
    app.cavalrySettings = cavalry;
    const summary = make("p", "");
    const reset = enabled => {
      for (const key of cavalryKeys) putSetting("mod_config." + key, enabled ? app.schema.mod_config[key].initial : 0);
      edit();
    };
    app.cavalryResult = make("small", "", battleReport()?.cavalry_log || "进图后可刷新记录，查看步兵人机对真人骑兵的追踪情况。");
    app.controls.push(() => {
      const [limit, horse, lag] = cavalryKeys.map(key => settingValue("mod_config." + key));
      summary.textContent = (limit ? "每名骑兵最多被 " + limit + " 名步兵人机同时集火。" : "不限制集火人数。") +
        (horse ? "约 " + horse + "% 的射击轮次瞄向马身。" : "不额外压低瞄点。") +
        (lag ? "骑兵横向移动时，跟枪落后约 " + lag + " 毫秒。" : "不额外延迟跟枪。");
    });
    cavalry.append(summary,groupFields("mod_config",cavalryKeys),
      make("p","","每项填 0 可单独关闭。只影响步兵人机，骑手下马后恢复普通瞄准。部署配置后对局自动更新。"),
      button("恢复推荐值", () => reset(true), "link"),button("关闭骑兵调整", () => reset(false), "link"),
      app.cavalryResult,button("刷新骑兵记录", refreshBattleReport, "link"));
    root.append(cavalry);
  }
  if (nativeMode() && available("bot_switches")) {
    if (supported("mod_config.Squad") && app.schema.mod_config.Squad) {
      const squads = card(host ? "换边与小队分配" : "小队分配");
      app.teamSettings = squads;
      squads.append(make("p", "", "推荐填 0，让人机自动分到多个小队。填 1 会集中申请苹果小队，满员后其他人机可能没有小队。单独指定过编号的人机优先遵循各自设置。"),
        field("mod_config.Squad"), button("恢复自动分队", () => { putSetting("mod_config.Squad", 0); edit(); }));
      if (available("test5_priority")) {
        const result = make("small", "", battleReport()?.priority_log || "首次开局后可在此查看识别结果。");
        app.priorityResult = result;
        squads.append(field("mod_config.TeamPriority",undefined,host ? "自由换边（F10）" : "满员换边"),
          make("p", "", host ? "按 F10 或在游戏中申请换队。步行和乘车时也能换边，当前角色会退出并重新部署。优先与对面普通人机互换。" +
            (alphaServer() ? "本机请从控制台加入。多人时先在「快速开局」刷新真人名单并绑定自己的槽位。开服者可直接为选中玩家提交换边请求。" : "") :
            "部署前点「更换队伍」，或在未出生时按 F10。对方满员时与一名未上车的人机互换。"),
          result, button("刷新换边记录", refreshBattleReport, "link"));
        squads.append(field("mod_config.RandomBotNames"));
      }
      root.append(squads);
    }
    if (available("test5_rules")) {
      const jobs = card("兵种分配与装备偏好");
      const summary = make("p", "");
      const weights = Object.keys(EQUIPMENT_CLASS_LABELS).map(k => "class_weight_" + k);
      jobs.append(make("p", "", "填 0 禁用该兵种。四项相等时沿用 MSK 的分配，其他情况按相对权重抽取。部署后在人机下次配装时生效。"),
        groupFields("mod_config", weights), summary, groupFields("mod_config", ["faction_weapons","team1_faction"]),
        make("p", "", "队伍 2 自动使用另一阵营。宽松模式找不到匹配装备时保留可用候选。严格模式会排除敌方和未知装备，可能导致无法部署。禁用清单始终优先。"),
        fieldGroup(field("mod_config.prefer_antitank_gadgets"),field("mod_config.prefer_ammo_crate", undefined, "支援兵优先带弹药箱"),
          field("mod_config.prefer_smoke_grenade")));
      app.controls.push(() => {
        const values = weights.map(k => settingValue("mod_config." + k)), total = values.reduce((a,b) => a+b, 0);
        summary.textContent = total === 0 ? "请至少保留一个兵种" : values.every(n => n === values[0]) ? "普通步兵 · MSK 自主分配" :
          "普通步兵预计占比 · " + Object.values(EQUIPMENT_CLASS_LABELS).map((name,i) => name + " " + Math.round(100*values[i]/total) + "%").join("　");
      });
      root.append(jobs);
    }
    const panel = card("人机行为");
    panel.append(make("p", "", "这些开关决定人机能做什么。未指定的项目由 MSK 决定，只有改过的项才会写入配置。"));
    for (const [title, keys] of [
      ["战斗与支援", ["Combat","Grenades","Mortars","Support","ArmorResponse","DefenderCounterattack"]],
      ["寻路与移动", ["Navigate","Traverse","SwimAssault","MajorRoutes"]],
    ]) {
      panel.append(make("h3", "", title), groupFields("mod_config.bots_switches",
        keys.filter(k => supported("mod_config.bots_switches." + k))));
    }
    root.append(panel);
  }
  if (legacy("rules")) {
    const infantry = fold("兵种权重与装备偏好", "card");
    infantry.append(make("p", "", "按相对权重分配，0 为禁用。至少保留一个兵种。"),
      groupFields("rules", Object.keys(EQUIPMENT_CLASS_LABELS).map(k => "class_weight_" + k)),
      groupFields("rules", ["faction_weapons","team1_faction","prefer_antitank_gadgets","prefer_smoke_grenade","prefer_ammo_crate"]));
    root.append(infantry);
  }
  if (legacy("weapon_extensions")) {
    const extra = fold("附加规则包", "card");
    for (const item of app.schema.weapon_extensions.filter(e => e.status === "available")) {
      extra.append(field("weapon_extensions." + item.id, {type:"bool", description:item.description}, item.title));
    }
    root.append(extra);
  }
  $("equipment").hidden = !legacy("rules") && !available("test5_loadout");
  $("equipIntro").hidden = !available("test5_loadout");
  $("names").hidden = !legacy("rules", "bot_names") && !available("test5_priority");
  if (!$("equipment").hidden) {
    $("banFields").replaceChildren(...["banned_weapons","banned_gadgets"].map(key =>
      field(banPath(key), app.schema.rules[key], key === "banned_weapons" ? "禁用武器" : "禁用道具")));
    renderEquipment();
  }
  if (!$("names").hidden) {
    $("nameSwitch").replaceChildren(available("test5_priority")
      ? make("p", "", "使用上方「小队分配」里的随机人机名。导入名单会自动开启。名单用完后用随机呼号补齐。")
      : field("rules.random_bot_names"));
    $("botNames").value = app.config.bot_names?.join("\n") ?? "";
  }
}
function editNames(text) {
  const seen = new Map();
  for (const line of text.split(/\r\n?|\n/)) {
    const value = line.trim();
    if (value && !seen.has(value.toLowerCase())) seen.set(value.toLowerCase(), value);
  }
  app.config.bot_names = Array.from(seen.values());
  edit();
}
async function useNames(file) {
  let text;
  if (!file) text = (await api("GET","/api/names")).names.join("\n");
  else {
    if (/^config\.txt(?:\.|$)/i.test(file.name)) throw new Error("请勿将账号配置或备份用作名单。");
    const bytes = await file.arrayBuffer();
    try { text = new TextDecoder("utf-8",{fatal:true}).decode(bytes); }
    catch { text = new TextDecoder("gbk",{fatal:true}).decode(bytes); }
  }
  $("botNames").value = text;
  if (available("test5_priority")) putSetting("mod_config.RandomBotNames", true);
  else app.config.rules.random_bot_names = true;
  editNames(text);
}
function banPath(key) {
  return (available("test5_loadout") ? "mod_config." : "rules.") + key;
}
function setBans(key, ids) {
  const path = banPath(key);
  if (available("test5_loadout")) putSetting(path, ids.join(","));
  else set(path, ids.join(","));
  edit();
}
function banned(key) {
  return (get(banPath(key)) ?? "").split(",").map(v => v.trim()).filter(Boolean);
}
function renderEquipment() {
  const root = $("equipmentList");
  root.replaceChildren();
  const query = $("equipmentSearch").value.trim().toLowerCase();
  for (const [key, label, groups] of [
    ["banned_weapons","武器",weaponGroupPalette()], ["banned_gadgets","道具",gadgetGroupPalette()],
  ]) {
    for (const [group, items] of Object.entries(groups)) {
      const section = fold(label + " · " + group);
      const list = make("div", "catalog");
      for (const [id, name] of Object.entries(items)) {
        if (!(group + " " + name + " " + id).toLowerCase().includes(query)) continue;
        const row = make("label");
        const check = make("input");
        check.type = "checkbox";
        check.value = id;
        check.dataset.ban = key;
        check.onchange = () => {
          const current = banned(key).filter(v => v.toLowerCase() !== id.toLowerCase());
          if (check.checked) current.push(id);
          setBans(key, current);
        };
        row.title = id;
        row.append(check, name);
        list.append(row);
      }
      if (!list.childElementCount) continue;
      section.open = Boolean(query);
      section.append(list);
      root.append(section);
    }
  }
  if (!root.childElementCount) root.append(make("p", "", "无匹配装备"));
  app.banSignature = null;
  syncBans();
}
function syncBans() {
  const weapons = banned("banned_weapons"), gadgets = banned("banned_gadgets");
  const signature = [weapons.join(","), gadgets.join(",")].join("|");
  if (app.banSignature === signature) return;
  app.banSignature = signature;
  if (available("test5_loadout")) {
    const chips = $("banChips");
    const names = new Map();
    for (const groups of [weaponGroupPalette(), gadgetGroupPalette()]) {
      for (const items of Object.values(groups)) for (const [id,name] of Object.entries(items)) names.set(id.toLowerCase(),name);
    }
    chips.replaceChildren();
    for (const key of ["banned_weapons","banned_gadgets"]) {
      for (const id of banned(key)) {
        const name = names.get(id.toLowerCase()) ?? id;
        const clear = button(name + " ×", () => setBans(key, banned(key).filter(item => item !== id)));
        clear.title = "取消禁用 " + name;
        chips.append(clear);
      }
    }
  }
  $("banCount").textContent = "武器 " + weapons.length + " · 道具 " + gadgets.length;
  const ids = {banned_weapons:new Set(weapons.map(k => k.toLowerCase())), banned_gadgets:new Set(gadgets.map(k => k.toLowerCase()))};
  for (const check of $("equipmentList").querySelectorAll("[data-ban]")) check.checked = ids[check.dataset.ban].has(check.value.toLowerCase());
}

function buildTickets() {
  const root = $("ticketFields");
  root.replaceChildren();
  for (const [key, title] of Object.entries(TICKETS)) {
    const path = "operations." + key;
    if (!supported(path)) continue;
    const spec = app.schema.operations[key];
    const item = make("div", "ticket");
    const row = field(path);
    const input = row.querySelector("input");
    const mode = make("select");
    mode.setAttribute("aria-label", title + "取值方式");
    mode.dataset.ticket = key;
    options(mode, [["stock","原版值 (-1)"], ["custom","自定义"]], "stock");
    let previous = spec.min;
    mode.onchange = () => {
      app.invalid.delete(input);
      const custom = mode.value === "custom";
      set(path, custom ? previous : spec.stock);
      edit();
      if (custom) { input.focus(); input.select(); }
    };
    app.controls.push(() => {
      const original = get(path) === spec.stock;
      if (!original) previous = get(path);
      mode.value = original ? "stock" : "custom";
      input.hidden = input.disabled = original;
      if (original) input.value = "";
    });
    item.append(row, mode);
    root.append(item);
  }
  $("tickets").hidden = !root.childElementCount;
}
function resetTickets() {
  for (const input of $("ticketFields").querySelectorAll("input")) {
    app.invalid.delete(input);
    set(input.dataset.path, -1);
  }
  edit();
}
function buildVehicles(parent, groupKey = "vehicle_claims") {
  const panel = card("人机载具限制");
  panel.append(make("p", "", "按新占用机会计算。允许为 100%，禁止为 0%，不影响玩家和乘客位。"));
  const groups = new Map();
  for (const [key, spec] of Object.entries(app.schema.vehicle_claims)) {
    if (!groups.has(spec.group)) groups.set(spec.group, []);
    groups.get(spec.group).push(key);
  }
  const titles = {"地面载具与战马":"地面载具及骑兵", "飞机与飞艇":"飞行载具", "舰艇与战争巨兽":"船艇及大型载具", "固定武器":"固定设施"};
  for (const [group, keys] of groups) {
    const block = make("div", "vehicle");
    const details = fold(titles[group] + " · " + keys.length);
    const select = make("select");
    select.dataset.group = group;
    select.setAttribute("aria-label", titles[group] + "占用规则");
    options(select, [["100","允许"], ["0","禁止"], ["custom","自定义"]], "custom");
    const grid = fieldGroup(...keys.map(key => field(groupKey + "." + key, app.schema[groupKey][key],
      app.schema.vehicle_claims[key].label + "（%）")));
    select.onchange = () => {
      if (select.value === "custom") {
        details.open = true;
        grid.querySelector("input").focus();
        return;
      }
      for (const input of grid.querySelectorAll("input")) {
        app.invalid.delete(input);
        set(input.dataset.path, Number(select.value));
      }
      edit();
    };
    app.controls.push(() => {
      const values = keys.map(k => settingValue(groupKey + "." + k));
      select.value = values.every(v => v === 100) ? "100" : values.every(v => v === 0) ? "0" : "custom";
    });
    details.append(grid);
    block.append(details, select);
    panel.append(block);
  }
  parent.append(panel);
}
function buildRules() {
  buildTickets();
  const root = $("ruleSettings");
  root.replaceChildren();
  $("rulesUnavailable").hidden = available("test5_rules") || legacy("rules", "vehicle_claims", "modules", "spot");
  $("rulesReason").textContent = reason("rules", "vehicle_claims", "modules", "spot");
  if (available("test5_rules")) {
    const previous = Object.entries(app.inspect?.legacy_rules || {}).filter(([k,v]) =>
      supported("mod_config."+k) && get("mod_config."+k) == null && v !== settingValue("mod_config."+k));
    if (previous.length) {
      const old = card("找到了旧版玩法设置");
      old.append(make("p","","仅填补当前模式尚未设置的项目。点导入后先看变更，部署才会写入游戏。"),
        make("small","",previous.map(([k,v]) => labelFor("mod_config."+k,get("mod_config."+k,app.schema))+" "+displayValue("mod_config."+k,v)).join(" · ")),
        button("导入旧版设置（"+previous.length+" 项）", () => {
          const pending=previous.filter(([k]) => get("mod_config."+k) == null);
          const values=Object.fromEntries(pending);
          if (Object.keys(EQUIPMENT_CLASS_LABELS).every(k => (values["class_weight_"+k] ?? settingValue("mod_config.class_weight_"+k)) === 0)) {
            toast("导入后四兵种都会被禁用。请先给一个兵种设置正权重。");
            return;
          }
          for (const [k,v] of pending) putSetting("mod_config."+k,v);
          edit();
          buildControls();
          toast("已填入 "+pending.length+" 项旧设置，部署后生效。");
        },"secondary"));
      root.append(old);
    }
    const timing = card("重生时间");
    timing.append(groupFields("mod_config", ["RespawnEnabled","RespawnSeconds","bot_extra_seconds"]),
      make("p", "", "按 15 秒为基准换算。玩家和人机一同调整，实际时间还受模式和部署条件影响。部署后从控制台重新启动游戏。"));
    root.append(timing);
  }
  if (legacy("conquest") || legacy("respawn")) {
    const panel = card(legacy("conquest") ? "征服与重生规则" : "重生规则");
    if (legacy("conquest")) panel.append(groupFields("conquest"), make("p", "", "0 沿用地图胜分，服务器倍率仍生效。"));
    if (legacy("respawn")) {
      panel.append(groupFields("respawn"), make("p", "", "整局重生按 15 秒基准换算。取消同时修改人机时沿用原版计时，人机额外等待仍可单独设置。"));
    }
    root.append(panel);
  }
  if (legacy("rules") || available("test5_rules")) {
    const panel = card("士兵伤害倍率");
    app.damageSettings = panel;
    const preview = make("div", "damage");
    preview.setAttribute("aria-label", "预计伤害倍率");
    preview.setAttribute("role", "status");
    panel.append(groupFields(available("test5_rules") ? "mod_config" : "rules", damageKeys), preview);
    if (alphaAI()) panel.append(make("p","",alphaServer() ? "倍率作用于两队的真人与人机交战及人机互伤。真人之间保留原始伤害。部署后对局自动更新。" : "上方预览为全局与分项相乘。只让自己输出双倍时，玩家造成伤害填 200%，其余三项填 100%。部署后在本版单人对局自动更新。"),
      battleReading("damage_log","等待士兵受击记录。"), button("刷新伤害记录", refreshBattleReport, "link"));
    app.controls.push(() => {
      const r = available("test5_rules") ? Object.fromEntries(damageKeys.map(k => [k, settingValue("mod_config."+k)])) : app.config.rules;
      preview.replaceChildren(...damageKeys.slice(1).map((k, i) => {
        const item = make("span", "", ["玩家输出","玩家承伤","人机互伤"][i]);
        item.append(make("b", "", (stock() ? 100 : r.soldier_damage_percent * r[k] / 100) + "%"));
        return item;
      }));
    });
    root.append(panel);
  }
  if (nativeMode() && available("bot_switches")) {
    const panel = card("人机载具与乘员");
    if (available("test5_rules")) {
      panel.append(field("mod_config.GlobalDriver"),make("p", "", "开启后，其他地面载具缺少驾驶员时也会由同车人机接替。沿用下方等待时间，受驾驶开关和车型比例限制。"));
    }
    if (available("test5_priority")) {
      panel.append(field("mod_config.SeatPriority"), field("mod_config.DriverDelay"),
        make("p", "", alpha5Host() ? "F1–F8 换座，F9 上下己方巨兽。只有同队人机会让座。从驾驶位换到空座后，同车人机按上方等待时间接替。" +
          (alphaServer() ? "通过本机加入后可用快捷键，开服者也能从真人名单请求操作。" : "") :
          "按 F1–F8 选择座位。若同队人机占座，它会尝试让座，再坐到你原来的位置。满载时人机会先下车。"));
    }
    panel.append(make("p", "", "每队分别限制载具乘员人数。未指定的行为由 MSK 决定，关闭自动登车不会关闭载具驾驶。"));
    if (supported("mod_config.MaxVehicleCrewPerTeam")) panel.append(field("mod_config.MaxVehicleCrewPerTeam"));
    panel.append(groupFields("mod_config.bots_switches",
      vehicleSwitches.filter(k => supported("mod_config.bots_switches." + k))));
    root.append(panel);
  }
  if (available("test5_priority")) {
    const cpu = card("处理器调度");
    if (alphaAI() && supported("mod_config.SimulationCores")) {
      const tune = large => {
        const tuning = {Enable60Hz:false, EngineProcessors:0, PreferFastCores:false, SimulationCores:true};
        if (available("VaultTiming")) Object.assign(tuning,{VaultTiming:true,VaultFail:24,VaultProbe:12});
        if (large) tuning.bots = Math.max(128, get("mod_config.bots") ?? 0);
        for (const [key,value] of Object.entries(tuning)) putSetting("mod_config." + key, value);
        edit();
      };
      cpu.append(button("按当前人数优化", () => tune(false)),
        button("应用 128+ 人机设置", () => tune(true)),
        make("p", "", "128+ 会把不足 128 的人数补到 128。两项均使用 30 Hz、自动线程数和模拟线程优选，关闭全进程优选。" +
          (available("VaultTiming") ? "翻越失败后等 24 步再寻路，探测间隔 12 步。" : "") + "部署后重启当前模式生效。"),
        field("mod_config.SimulationCores"), make("p", "", "模拟线程持续繁忙时，优先使用性能核或缓存更大的核心。负载下降后自动撤回。核心无明显差异时由 Windows 调度。下方全进程优选开启时优先于此项。"));
    }
    if (alphaAI() && supported("mod_config.EngineProcessors")) {
      cpu.append(field("mod_config.EngineProcessors"), make("p", "", "0 让引擎自动检测。按 4 递增，最高 24。仅影响当前模式下次启动，实际并行度取决于引擎。若卡顿加重，改回 0 并重启。"));
    }
    cpu.append(field("mod_config.PreferFastCores"), make("p", "", "默认关闭。开启后，Windows 会尝试优先使用大缓存或高性能核心。同构处理器保持原有调度，重启离线游戏生效。"));
    if (available("test5_rules")) cpu.append(groupFields("mod_config", ["high_precision_timer","boost_priority","disable_power_throttling"]),
      make("p","","进程优先级填 0 沿用系统设置，1 高于正常，2 高。提升优先级可能影响后台应用。1 毫秒计时会增加耗电，游戏刷新率不变。"));
    root.append(cpu);
  }
  if (available("test5_rules")) {
    const old = available("aim_accuracy_pct");
    const fixed = card(old ? "固定设施与迫击炮" : "固定设施与驾驶位");
    fixed.append(groupFields("mod_config", ["aim_accuracy_pct","use_frequency_pct","FixedYield","aa_acquisition_m","fixed_aa_pause_ticks","enable_bl9_howitzer"].filter(k => available(k))),
      make("p", "", "步行到同队设施 3 米内按住 E，可请求一名人机离座。" + (alphaServer() ? "开服者也可在真人名单中请求。" : "")));
    if (old) fixed.append(make("p","","迫击炮精度和固定设施频率 100 沿用 MSK。防空炮每 32 个模拟 tick 中停火 0–31 个。"));
    const grace = old ? card("部署与出生点") : fixed;
    grace.append(field("mod_config.vehicle_spawn_grace_ms",undefined,old ? undefined : "空驾驶位预留（毫秒）"),
      make("p","",old ? "同队人机发现新的空闲部署点后开始计时。" : "同队人机首次尝试接手空驾驶位时开始计时。5000 毫秒保留 5 秒，0 关闭。"));
    if (available("OpsCrowding")) grace.append(field("mod_config.OpsCrowding"),make("p","","行动模式下优先考虑友军较少的出生点。"));
    root.append(fixed);
    if (old) root.append(grace);
    buildVehicles(root,"mod_config");
    const monitor = card("对局采样");
    monitor.append(field("mod_config.SampleMovement"),battleReading("movement_log","记录人机数量、移动和角色变化，不记录姓名或位置。开启后重启游戏。"),
      field("mod_config.observe_combat"),battleReading("combat_log","每 5 秒分别统计玩家打出、受到、人机互伤与其他受击。次数不代表击杀数。"),
      battleReading("rules_log","开局后刷新，查看对应模式上次加载结果。"),button("刷新对局记录",refreshBattleReport,"link"));
    root.append(monitor);
  }
  if (legacy("vehicle_claims")) buildVehicles(root);
  if (legacy("modules")) {
    const weapons = card("固定武器");
    addModule(weapons, "fixed_weapons", true);
    const vehicles = fold("乘员、自动上车与飞行载具", "card");
    for (const key of ["vehicle_crew", "autoboard", "driver_retry", "aircraft_anti_aa"]) addModule(vehicles, key);
    if (legacy("aircraft")) vehicles.append(groupFields("aircraft"));
    root.append(weapons, vehicles);
  }
  if (legacy("spot")) {
    const panel = make("div", "card");
    const extra = fold("标记范围与冷却 · 9 项");
    extra.append(groupFields("spot", Object.keys(app.schema.spot).filter(k => k !== "enable_auto_spot")));
    panel.append(field("spot.enable_auto_spot"), extra);
    root.append(panel);
  }
  if (legacy("tweak_operations")) {
    const panel = fold("防守方增援", "card");
    panel.querySelector("summary").append(make("small", "tag", "实验"));
    panel.append(field("tweak_operations.defender_reinforcements"), make("p", "", "允许守军增援受压据点。若驻守点缺人，可关闭后重新部署。"));
    root.append(panel);
  }
}
function buildAdvanced() {
  const root = $("advancedSettings");
  root.replaceChildren();
  if (legacy("rules")) {
    const mode = fold("补丁运行模式", "card");
    mode.append(field("rules.upstream_only"), make("p", "", "仅运行原版时仍可设置上游玩法和地图轮换。"));
    root.append(mode);
  }
  if (legacy("performance")) {
    const panel = fold("性能与 CPU 亲和度", "card");
    panel.append(groupFields("performance"));
    const t = app.inspect.patch_log?.topology;
    if (t) panel.append(make("p", "", "上次记录 · " + t.cores + " 核 / " + t.threads + " 线程 · L3 " + t.l3_top + "/" + t.l3_next + " MB · " + t.mode));
    root.append(panel);
  }
  if (legacy("bot_switches")) {
    const keys = Object.keys(app.schema.mod_config.bots_switches)
      .filter(k => k !== "BayonetCharge" && supported("mod_config.bots_switches." + k));
    const panel = fold("v0.3 上游兼容设置 · " + keys.length + " 个开关", "card");
    const extra = ["Squad","MaxVehicleCrewPerTeam","UnlockAll"].filter(k => supported("mod_config." + k));
    panel.append(make("p", "", "保留原值会跳过该键。刺刀冲锋在「快速开局」，瞄准误差在「战斗与人机」。"),
      groupFields("mod_config", extra), fieldGroup(...keys.map(key => field("mod_config.bots_switches." + key))));
    root.append(panel);
  }
}

// The schema assigns a stable bit per class. Display order is unrelated to bit order.
function eliteMask(classes) {
  return classes.split(",").filter(Boolean).reduce((mask, key) => mask | app.schema.elite_masks[key], 0);
}
function eliteNames(mask) {
  const bits = app.schema.elite_masks;
  return Object.keys(ELITES).filter(key => (mask & bits[key]) !== 0).sort((a,b) => bits[a] - bits[b]);
}
function battleReading(key, empty) {
  const node = make("small","battle-reading");
  node.setAttribute("role","status");
  const refresh = () => { node.textContent = battleReport()?.[key] || empty; };
  app.readings.push(refresh);
  refresh();
  return node;
}
function refreshBattleReport() {
  return single(async () => {
    app.inspect = await api("POST","/api/game-dir/inspect",{game_dir:app.gameDir});
    const info = battleReport() ?? {};
    for (const refresh of app.readings) refresh();
    renderStatus();
    renderInspection();
    if (app.cavalryResult) app.cavalryResult.textContent = info.cavalry_log || "等待当前对局采样。";
    $("loadoutStatus").textContent = battleReport()?.loadout_log || battleReport()?.test5_last_run || "暂无游戏读取记录。";
    const priority = app.priorityResult;
    if (priority) priority.textContent = info.priority_log || "暂无换边记录。";
  }, "读取对局记录…");
}
function buildElites() {
  const limits = $("eliteLimits"), classes = $("eliteClasses");
  limits.replaceChildren();
  classes.replaceChildren();
  const players = available("ElitePlayers");
  $("playerEliteHint").hidden = !players;
  $("loadoutReport").hidden = !available("test5_loadout");
  if (available("test5_loadout")) {
    const status = $("loadoutStatus");
    status.textContent = battleReport()?.loadout_log || "暂无游戏读取记录。开局后可刷新核对。";
    $("loadoutRefresh").onclick = refreshBattleReport;
    const maskPath = "mod_config.EliteMask";
    app.labels.set(maskPath,"允许出场的精英兵");
    const enabled = nativeChoice("mod_config.EliteBots", "人机精英兵");
    if (players) {
      $("eliteSides").replaceChildren(nativeChoice("mod_config.ElitePlayers", "玩家精英兵"), enabled);
      $("playerEliteHint").textContent = "重启后，在部署界面选精英职业和步兵出生点。下方名额、冷却和职业限制只管人机。" +
        (alphaServer() ? "本机加入自动同步。好友加入时需勾选「房主已开启玩家精英兵」。" : "");
    } else {
      $("eliteSides").replaceChildren(enabled,make("p","","人机使用地图内置精英职业。部署配置后，下次出生生效。"));
    }
    limits.append(tuneNumber("ElitePerTeam",["每队名额","人","首次建议每队 1 人。"]),
                  tuneNumber("EliteCooldown",["名额冷却","秒","已确认的精英兵离场后开始计时。未能出场不扣冷却。"]));
    for (const [key,title] of Object.entries(ELITES)) {
      const bit = app.schema.elite_masks[key];
      const row = make("label","kit");
      const box = make("input");
      box.type = "checkbox";
      box.value = key;
      box.onchange = () => {
        const mask = settingValue(maskPath);
        putSetting(maskPath,box.checked ? mask | bit : mask & ~bit);
        edit();
      };
      row.dataset.search = title + " | " + key;
      row.append(box,make("strong","",title));
      classes.append(row);
      app.controls.push(() => {box.checked = Boolean(settingValue(maskPath) & bit);});
    }
    app.controls.push(() => {
      const active = settingValue("mod_config.EliteBots");
      const count = eliteNames(settingValue(maskPath)).length;
      const brief = !active ? "关闭" : !count ? "未选职业" : "每队最多 " + settingValue("mod_config.ElitePerTeam") + " 人";
      $("eliteProfile").textContent = "人机" + brief + (active ? " · 已选 " + count + " 种" : "");
      const player = players ? "玩家" + (settingValue("mod_config.ElitePlayers") ? "开启" : "关闭") + " · " : "";
      $("eliteBrief").textContent = "精英兵 · " + player + "人机" + brief + " →";
      const empty = settingValue("mod_config.bots") === 0;
      $("eliteWarning").hidden = !active || (count > 0 && !empty);
      $("eliteWarning").textContent = empty ? "人机数量是 0。请先到「快速开局」增加人机数量，再部署。" : "至少选一个职业才能部署精英兵。";
      limits.hidden = classes.hidden = !active;
    });
    return;
  }
  const editable = legacy("elite_kits");
  if (editable) limits.append(field("elite_kits.max_per_team"), field("elite_kits.respawn_cooldown_s"));
  const kit = app.config.elite_kits;
  for (const [key, title] of Object.entries(ELITES)) {
    const tile = make(editable ? "label" : "div", "kit");
    tile.dataset.search = title + " | " + key;
    if (editable) {
      const box = make("input");
      box.type = "checkbox";
      box.value = key;
      box.onchange = () => {
        const mask = eliteMask(kit.classes);
        const bit = app.schema.elite_masks[key];
        kit.classes = eliteNames(box.checked ? mask | bit : mask & ~bit).join(",");
        edit();
      };
      tile.append(box);
      app.controls.push(() => {
        box.checked = Boolean(eliteMask(kit.classes) & app.schema.elite_masks[key]);
        box.disabled = stock();
      });
    }
    tile.append(make("strong", "", title), make("small", "", key));
    classes.append(tile);
  }
}
function requestedElites() {
  const kit = app.config.elite_kits;
  const active = legacy("elite_kits") && !stock();
  return {ai:active && kit.enabled && kit.max_per_team > 0 && Boolean(kit.classes), player:active && kit.player_enabled};
}
function selectedProfile() {
  const opts = app.options;
  if (!opts) return null;
  if (opts.profile?.custom && !available("external_profiles")) {
    return {...opts.profile, ready:false, reason:reason("external_profiles")};
  }
  if (opts.profile_key !== "auto" || !legacy("elite_kits")) return opts.profile;
  const {ai, player} = requestedElites();
  if (!ai && !player) return opts.profiles.none;
  const combo = opts.elite_combinations[ai && player ? "both" : ai ? "ai" : "player"];
  if (!combo.ready) return {ready:false, reason:combo.error, mod_details:[]};
  const profile = Object.keys(opts.profiles).map(k => opts.profiles[k]).find(p => p.ready && p.profile === combo.profile);
  return profile || {profile:combo.profile, ready:true, data_path:"ModData/" + combo.profile, mod_details:[],
    ai_elite_ready:ai, player_elite_ready:player};
}
function eliteConflict(profile) {
  const {ai, player} = requestedElites();
  if (ai && !profile?.ai_elite_ready) return "人机精英资源不匹配，请关闭人机精英兵或更换方案。";
  if (player && !profile?.player_elite_ready) return "当前方案不含玩家精英菜单，请关闭玩家精英兵或更换方案。";
  return "";
}
function renderElites(profile) {
  const loadout = available("test5_loadout");
  $("eliteTitle").textContent = loadout && !available("ElitePlayers") ? "人机精英兵" : "精英兵";
  $("eliteCard").hidden = $("eliteBrief").hidden = available("test5_diy") && !loadout;
  if (available("test5_diy")) return;
  const kit = app.config.elite_kits;
  const editable = legacy("elite_kits") && !stock();
  const auto = app.options?.profile_key === "auto";
  const combos = app.options?.elite_combinations;
  const root = $("eliteSides");
  root.replaceChildren();
  for (const [side, key, title] of [["ai","enabled","AI 精英兵"],["player","player_enabled","玩家精英兵"]]) {
    const ready = auto && editable && !profile?.external_six_class ? combos[side].ready || combos.both.ready :
      profile?.ready && profile[side + "_elite_ready"];
    const text = !profile ? "尚未扫描资源" : ready ? "资源已识别" : side === "player" && profile.external_six_class ? "此方案不含玩家精英菜单" :
      profile?.reason || (auto && editable ? combos[side].error : "当前方案不含对应资源");
    const row = make("div", "side");
    row.dataset.search = title;
    const head = make("div", "split");
    head.append(make("strong", "", title));
    if (editable && (ready || kit[key])) {
      const input = make("input");
      input.type = "checkbox";
      input.setAttribute("role", "switch");
      input.setAttribute("aria-label", title);
      input.checked = kit[key];
      input.onchange = () => { kit[key] = input.checked; edit(); };
      head.append(input);
    }
    row.append(head, make("small", ready ? "" : "warning", text));
    root.append(row);
    if (side === "ai") {
      const summary = !editable ? ready ? "资源已识别 · 未启用" : "未启用" :
        !ready ? "资源未就绪" : requestedElites().ai ? "每队 " + kit.max_per_team + " 名" : "未启用";
      $("eliteBrief").textContent = "AI 精英兵 · " + summary + " →";
    }
  }
  $("eliteProfile").textContent = profile?.profile || (profile?.ready ? "原游戏资源" : "方案未就绪");
  const warning = stock() ? "仅原版模式已暂停精英兵。" : !editable ? reason("elite_kits") :
    auto && !profile.ready && combos.both.ready ? "单侧资源不可用，请同时开启人机和玩家，或准备单侧方案。" :
    eliteConflict(profile) || (kit.enabled && !requestedElites().ai ? "每队上限为 0 或未选职业，人机不会部署精英兵。" : "");
  message("eliteWarning", warning);
}

// Resource selection persists independently from the draft. "auto" resolves
// against the requested combination, which may differ from the last deployment.
function renderOptions() {
  const select = $("selLaunchProfile"), opts = app.options;
  select.disabled = !opts || !available("external_profiles");
  if (!opts) {
    options(select, [["", "请先扫描游戏目录"]], "");
    return;
  }
  const choices = [];
  for (const key of ["none", ...(opts.custom_profiles || []), "auto", "frontline", "elite", "elite-frontline"]) {
    const profile = opts.profiles[key];
    if (!profile) continue;
    if (key !== opts.profile_key && (key === "auto" || key.startsWith("elite")) && !legacy("elite_kits")) continue;
    const label = profile.external_six_class ? "六职业扩展 · " + profile.profile :
      key === "auto" ? (nativeMode() ? "自动 · 原游戏资源" : "自动匹配精英资源") : opts.labels[key];
    choices.push([key, label + (profile.ready || key === "auto" ? "" : "（不可用）")]);
  }
  options(select, choices, opts.profile_key);
}
function friendEndpoint() {
  const match = /^([0-9.]{7,15})(?:[ \t]*[:：][ \t]*([0-9]{1,5}))?$/.exec($("friendAddress").value.trim());
  if (!match) return null;
  const parts = match[1].split(".");
  const port = Number(match[2] ?? "25200");
  if (parts.length !== 4 || parts.some(s => !/^(0|[1-9]\d{0,2})$/.test(s) || Number(s) > 255) ||
      ["0","127"].includes(parts[0]) || Number(parts[0]) >= 224 || port < 1 || port > 65535) return null;
  return match[1] + ":" + port;
}
function alphaServer(mode = app.playMode, enabled = app.serverOptimized) {
  return mode === "server" && enabled && app.capabilities?.server_ai?.available === true;
}
function alphaAI() {
  return app.capabilities?.test5_ai?.isolated === true && available("test5_ai");
}
function alpha5Host() {
  return alphaAI() && app.compatibility.upstream === "v0.5-alpha";
}
function draftKey(mode = app.playMode, enabled = app.serverOptimized) {
  return mode === "solo" ? "solo" : alphaServer(mode, enabled) ? "server" : "online";
}
function draftName() {
  return {solo:"单人配置", server:"独立服配置", online:"联机配置"}[draftKey()];
}
function isolatedOptions() {
  return alphaServer() ? {alpha_server:true} : alphaAI() ? {alpha_solo:true} : {};
}
function battleReport() {
  return alphaServer() ? app.inspect?.server_report : app.inspect;
}
function soloProblem() {
  return playMode() === "solo" && app.compatibility?.solo_problem;
}
function playMode() {
  return available("friends") ? app.playMode : "solo";
}
function renderFriends() {
  $("friendCard").hidden = !available("friends");
  const mode = playMode();
  const dedicated = available("UseDedicatedServer");
  $("playServer").hidden = !dedicated;
  $("serverGuide").hidden = !dedicated || mode !== "server";
  $("serverTuned").disabled = !available("server_ai");
  $("serverTuned").setAttribute("aria-pressed", String(alphaServer()));
  $("serverNative").setAttribute("aria-pressed", String(!alphaServer()));
  $("serverTools").hidden = !alphaServer();
  $("serverHint").textContent = alphaServer() ?
    "独立服首次继承单人调校，之后单独保存设置和进度。下方按钮只开服。服务端就绪后可加入本机，好友通过房主地址连接。" :
    (available("server_ai") ? "原生开服使用根目录的联机配置。人机优化仅在选择「开启人机优化」时生效。" : reason("server_ai"));
  $("dedicatedHint").hidden = !dedicated;
  $("friendCard").classList.toggle("with-server", dedicated);
  for (const [key, id] of [["solo","playSolo"],["host","playHost"],["server","playServer"],["join","playJoin"]]) {
    $(id).setAttribute("aria-pressed", String(mode === key));
  }
  $("soloGuide").hidden = mode !== "solo";
  $("soloGuide").textContent = soloProblem() ? "请完整解压到新目录并重新运行「一键安装.bat」。" : dedicated && alphaAI() ?
    "单人由本机模拟，设置和进度独立保存。切换到独立服后可单独调参。" : alphaAI() ?
    "单人使用独立配置。原游戏资源即可启用人机调校、医疗与补弹、精英兵、换边、换座和装备禁用。" :
    "按本机设置开局，不连接好友。每次打开控制台默认选中此项。";
  if (available("horse_report") && mode === "solo") $("soloGuide").textContent += " 已启用马匹受击修正。";
  $("hostGuide").hidden = mode !== "host";
  $("joinGuide").hidden = mode !== "join";
  $("joinEliteOption").hidden = mode !== "join" || app.capabilities?.ElitePlayers?.available !== true;
  if ($("joinEliteOption").hidden) $("joinElitePlayers").checked = false;
  if (mode === "join") {
    const address = friendEndpoint();
    const invalid = Boolean($("friendAddress").value.trim()) && !address;
    $("friendAddress").setAttribute("aria-invalid", String(invalid));
    $("friendHint").classList.toggle("warning", invalid);
    $("friendHint").textContent = invalid ? "请检查 IPv4 的四段数字和端口（1–65535）。" :
      address ? "本次加入 " + address + "。不写入本机对局设置，也不保存房主地址。" :
      "也可以只填 IPv4，默认端口 25200。加入时不部署本机对局设置。";
  }
}
function choosePlayMode(mode, optimized = app.serverOptimized) {
  const before = draftKey(), next = draftKey(mode, optimized);
  if (app.drafts && next !== before) {
    app.drafts[before] = {config:app.config, base:app.base, restoreGameplay:app.restoreGameplay, scene:app.scene};
    app.playMode = mode;
    app.serverOptimized = optimized;
    Object.assign(app, app.drafts[next]);
    source(draftName(), app.gameDir);
    renderInspection();
    buildControls();
    runPreview().catch(disconnected);
  }
  app.playMode = mode;
  app.serverOptimized = optimized;
  renderStatus();
  updateActions();
  if (mode === "join") $("friendAddress").focus();
}
async function listAddresses() {
  const select = $("localAddress");
  select.hidden = $("copyAddress").hidden = true;
  select.replaceChildren();
  message("addressNote", "正在读取本机网卡…");
  try {
    const result = await api("POST", "/api/game/local-addresses", {game_dir:app.gameDir});
    if (!result.addresses.length) {
      message("addressNote", "未找到可用地址。请在系统网络设置中查看双方能互通的 IPv4 地址。");
      return;
    }
    options(select, result.addresses.map(a => [a, a]), result.addresses[0]);
    select.hidden = $("copyAddress").hidden = false;
    message("addressNote", "请选择和好友在同一网络上的地址。25200 来自原包示例，未检测连通性。");
    $("listAddresses").textContent = "刷新地址";
  } catch (error) {
    message("addressNote", "读取失败。可手动把本机局域网或组网 IPv4 地址发给好友。");
    throw error;
  }
}
function serverActions() {
  const player = app.serverRoster.players.find(p => p.slot === Number($("serverPlayer").value));
  const labels = {1:player.deployed || player.mounted ? "换边并重新部署" : "请求换边", 2:"固定设施让位", 11:"登上己方巨兽", 12:"离开战争巨兽", 13:"绑定本机快捷键"};
  const entries = player.actions.map(n => [String(n), labels[n] || "请求座位 " + (n - 2)]);
  if (!entries.length) entries.push(["", "当前状态无可用操作"]);
  options($("serverAction"), entries, entries[0][0]);
  $("submitServerRequest").disabled = !player.actions.length;
}
async function refreshServerPlayers(submit = false) {
  const body = {game_dir:app.gameDir};
  if (submit) {
    const player = app.serverRoster.players.find(p => p.slot === Number($("serverPlayer").value));
    Object.assign(body, {pid:app.serverRoster.pid, slot:player.slot, ticket:player.ticket, action:Number($("serverAction").value)});
  }
  $("serverRequests").hidden = true;
  const result = await api("POST", "/api/game/server-controls", body);
  app.serverRoster = result;
  const entries = result.players.map(p => [String(p.slot), "玩家槽位 " + p.slot + " · " + (p.team ? "队伍 " + p.team : "未分队") +
    " · " + (p.giant ? "巨兽" : p.mounted ? "乘车" : p.deployed ? "步行" : "未部署") + (p.shortcuts ? " · 本机快捷键" : "")]);
  $("serverPlayerHint").textContent = (result.submitted ? "请求已提交，请刷新核对游戏内结果。" : "") +
    (entries.length ? "仅显示真人。多人时选中自己的槽位并绑定本机快捷键。F10 换边会重新部署。离场、重生或换位后请刷新名单。" : "当前服务器没有真人玩家。");
  if (entries.length) {
    const key = String(body.slot);
    options($("serverPlayer"), entries, entries.some(e => e[0] === key) ? key : entries[0][0]);
    serverActions();
    $("serverRequests").hidden = false;
  }
}
async function joinLocalServer() {
  const result = await api("POST", "/api/game/join-local", {game_dir:app.gameDir, profile:app.options.profile_key});
  if (!result.launched) throw new LocalConnectionError("未收到本机加入回执。");
  toast("已提交加入本机独立服请求。");
}
async function joinFriend() {
  const address = friendEndpoint();
  if (!scanned() || !address || playMode() !== "join") throw new Error("请先确认 Alpha 目录与房主地址。");
  const request = {game_dir:app.gameDir, profile:app.options.profile_key, address};
  if (!$("joinEliteOption").hidden && $("joinElitePlayers").checked) request.player_elites = true;
  const result = await api("POST", "/api/game/join", request);
  if (!result.launched) throw new LocalConnectionError("未收到启动回执，请检查游戏窗口。");
  toast("已向游戏提交加入请求，连接结果请在游戏内查看。");
}
function alphaClient() {
  return available("horse_report") && ["host", "join"].includes(playMode());
}
function previewCommand(profile) {
  const folder = alphaServer() ? "BF1BOT_Alpha_Server/" : alphaClient() ? "BF1BOT_Alpha_Client/" :
    alphaAI() ? "BF1BOT_Alpha_Solo/" : "";
  const parts = [folder + app.compatibility.host];
  if (playMode() === "server") parts.push("-server");
  if (profile.data_path) parts.push('-dataPath "' + profile.data_path + '"');
  const jobs = app.config && alphaAI() && settingValue("mod_config.EngineProcessors");
  if (jobs) parts.push("-Thread.ProcessorCount", jobs, "-Thread.MaxProcessorCount", jobs, "-Thread.MinFreeProcessorCount", 0);
  const respawn = available("test5_rules") ? {enabled:settingValue("mod_config.RespawnEnabled"),
    seconds:settingValue("mod_config.RespawnSeconds"), apply_to_bots:true} : app.config.respawn;
  if ((legacy("respawn") || available("test5_rules")) && !stock() && respawn.enabled && respawn.apply_to_bots) {
    const format = n => String(Number(n.toPrecision(12)));
    parts.push("-Server.SoldierRespawnTimeScale", format(respawn.seconds / 15),
      "-SyncedGame.ManDownTimeModifier", format(Math.min(1, respawn.seconds / 29)));
  }
  if (playMode() === "join" && friendEndpoint()) parts.push("-Client.ServerIp", friendEndpoint());
  return parts.join(" ");
}
function renderStatus() {
  renderFriends();
  const c = app.compatibility, profile = selectedProfile();
  const mixed = c?.state === "mixed_upstream";
  const paired = available("launch") && c.host;
  const conflict = c?.mode === "blocked" || (c && !paired);
  const sourceError = soloProblem() || app.inspect?.proxy_source_error;
  const blocked = conflict || sourceError;
  const tuned = available("test5_ai");
  const pending = (!tuned && nativeMode()) || (c?.mode === "legacy_v03" && !legacy("hooks"));
  const nativeBots = nativeMode() && available("bot_switches");
  const alpha = nativeMode() && available("friends");
  const patch = legacy("hooks") && !stock() && c.dinput8.kind === "proxy";
  $("upstream").textContent = mixed ? "混装" : versionName(c?.upstream);
  $("upstreamInfo").textContent = mixed ? versionName(c.upstream) + " 入口" :
    !c ? "等待扫描" : conflict ? "需检查配对" : nativeMode() ? "原生模式" : "兼容模式";
  $("host").textContent = c?.host || "未检测";
  $("hostInfo").textContent = c?.host ? "宿主已配对" : "等待配套宿主";
  if (alpha) {
    const build = /^[0-9]+$/.test(c.game_build) ? c.game_build : null;
    const label = build ? "游戏版本 " + build : "未读到游戏版本";
    $("hostInfo").textContent = !build && paired ? "Alpha 宿主已配对" : label + (build === "5161504" ? " · 宿主已配对" : " · 请核对");
    $("platformBuild").textContent = label + "。MSK Alpha 适配 5161504。版本来自游戏目录的 version.json，仅供排查。";
  }
  $("patchLight").dataset.tone = blocked ? "bad" : pending ? "warn" : patch ? "good" : "off";
  $("patchState").textContent = sourceError ? "代理需更新" : conflict ? "冲突或错配" : nativeBots ? "原生人机配置" : pending ? "补丁待适配" : patch ? "已验证兼容" : "未启用";
  $("patchInfo").textContent = blocked ? "已暂停部署" : nativeBots ? "v0.3 热补丁未启用" : nativeMode() && available("mod_config") ? "原生配置可用" :
    stock() ? "仅运行原版模组" : patch ? "v0.3 项目代理" : pending ? reason("hooks") : c ? "未安装项目代理" : "等待扫描";
  if (alpha && !blocked) {
    $("patchLight").dataset.tone = "good";
    $("patchState").textContent = "原生配置可用";
    $("patchInfo").textContent = playMode() === "solo" ? "未加载单人优化" : "联机仅使用 MSK 原版";
  }
  if (soloProblem()) {
    $("patchState").textContent = "单人组件检查失败";
    $("patchInfo").textContent = "请重新安装完整补丁";
  }
  if (tuned && !blocked) {
    const last = battleReport()?.test5_last_run;
    $("upstreamInfo").textContent = alphaServer() ? "Alpha 独立服优化" : alpha ? "Alpha 单人优化" : "测试5 专用入口";
    $("patchLight").dataset.tone = /未通过|拒绝写入|校验失败|启动失败/.test(last) ? "bad" : last?.includes("未启用") ? "warn" : last?.startsWith("上次加载 ") ? "good" : "warn";
    $("patchState").textContent = alphaServer() ? "独立服人机优化" : "离线人机优化";
    $("patchInfo").textContent = last || (alphaServer() ? "等待独立服启动验证" : alpha ? "单人组件已校验，等待进图" : "已安装，等待启动验证");
  }
  $("patchInfo").title = pending ? reason("patch_table", "hooks") : $("patchInfo").textContent;
  const note = !c ? "首次使用请在「高级与日志」填写游戏目录，扫描后即可配置对局。" :
    conflict ? (c.reason || reason("launch")) :
    sourceError || app.loadError || (alphaServer() ? "独立服配置保存在 BF1BOT_Alpha_Server。每位玩家都需通过修正版控制台加入，才能应用马匹受击修正。" : alphaAI() ? (available("server_ai") ? "" : "单人设置和进度单独保存。联机时不加载单人优化。") :
    alphaClient() ? "联机客户端已启用马匹受击修正。启动时同步联机设置，进度单独保存在 BF1BOT_Alpha_Client。" :
    alpha && playMode() !== "solo" ? "联机使用原版 Alpha。房主可以调整原生参数，加入好友时不部署配置。" :
    alpha ? "Alpha 可调整对局、人机数量、瞄准误差、载具和刷新率。旧版精英兵、装备限制、自由换边与换座设置已保留，当前不生效。" : mixed && nativeMode() ? "当前以 v0.4 运行。两份上游原件均已安全保留，部署只更新原生配置，不会互相覆盖。" :
    app.inspect?.proxy_install_hint || "");
  $("compatNotice").hidden = !note;
  $("compatNotice").classList.toggle("error", Boolean(blocked));
  $("goDirectory").hidden = Boolean((alpha || mixed) && nativeMode() && !conflict && !app.loadError);
  $("compatMessage").textContent = note;
  $("stockBanner").hidden = !stock();
  $("resource").textContent = !profile ? "未检测" : profile.external_six_class ? "六职业扩展 · " + profile.profile : profile.profile ||
    (profile.ready ? "原游戏资源" : "方案不可用");
  $("resource").classList.toggle("highlight", Boolean(profile?.external_six_class && profile.ready));
  $("resource").title = profile?.profile || $("resource").textContent;
  const mods = profile?.mod_details ?? [];
  const complete = profile?.external_six_class && profile.ready && mods.length === 6;
  $("resourceInfo").textContent = !profile ? "等待扫描" : !profile.ready ? "检查未通过" :
    complete ? "6 / 6 项完整" : mods.length ? mods.length + " 项模组" : profile.profile ? "已识别目录" : "不加载 ModData";
  $("profileStatus").textContent = app.profileError || (alphaAI() && !profile?.profile ? "无需 Frosty，使用内置精英兵" : profile ? "仅在本机记忆" : "");
  const problem = profile?.reason || eliteConflict(profile);
  $("launchCommand").textContent = paired && profile?.ready ? previewCommand(profile) : "等待宿主与资源方案通过检查";
  message("profileWarning", problem || (profile?.custom && !profile.mods_json_present ? "未检测到 mods.json，仅校验目录结构。" : ""));
  $("mods").hidden = !mods.length;
  $("modSummary").textContent = "查看 " + mods.length + " 项模组顺序与版本";
  $("modDetails").replaceChildren(...mods.map(m => make("li", "", m.name + " · " + (m.version || "版本未记录"))));
  renderElites(profile);
}
function buildQuick() {
  const shortcut = $("tuningShortcut");
  shortcut.hidden = !available("test5_diy");
  const host = alpha5Host();
  $("tab-quick").classList.toggle("host-settings", host);
  $("goSight").hidden = $("goTeams").hidden = $("goLoadout").hidden = $("goDamage").hidden = !host;
  if (!shortcut.hidden) {
    $("goTuning").textContent = host ? "骑兵专项" : "调整人机 →";
    $("goSight").onclick = () => switchTab("combat", app.sightSettings);
    $("goTeams").onclick = () => switchTab("combat", app.teamSettings);
    $("goTuning").onclick = () => switchTab("combat", host ? app.cavalrySettings : null);
    $("goLoadout").onclick = () => switchTab("combat", $("eliteCard"));
    $("goDamage").onclick = () => switchTab("rules", app.damageSettings);
    $("tuningHelp").textContent = host ? "伤害、瞄准、烟雾和 F10 换边部署后自动更新。精英与禁用清单下次配装生效。" :
      "在「医疗与补弹」调大搜索半径可让医疗兵更主动。部署后下次启动生效。";
    app.controls.push(() => {
      if (host) {
        const elite = settingValue("mod_config.EliteBots") && settingValue("mod_config.EliteMask");
        const count = banned("banned_weapons").length + banned("banned_gadgets").length;
        const enabled = key => settingValue("mod_config." + key) ? "开" : "关";
        $("tuningBrief").textContent = draftName() + " · F10 换边" + enabled("TeamPriority") + " · 烟雾遮挡" + enabled("smoke_sight") +
          " · 玩家精英" + enabled("ElitePlayers") +
          (elite ? " · 人机精英每队 " + settingValue("mod_config.ElitePerTeam") + " 人" : " · 人机精英关") + " · 禁用 " + count + " 项";
        return;
      }
      const count = Object.keys(tuningGroups).filter(key => settingValue("mod_config."+key)).length;
      $("tuningBrief").textContent = count + " 组使用优化 · 可调 " + Object.keys(tuningInfo).length + " 个数值";
    });
  }
  $("noBots").hidden = true;
  if (available("test5_loadout")) {
    $("addBots").onclick = () => { putSetting("mod_config.bots",63); edit(); };
    app.controls.push(() => { $("noBots").hidden = get("mod_config.bots") !== 0; });
  }
  $("dedicatedChoice").replaceChildren();
  if (available("UseDedicatedServer") && !alphaAI()) {
    $("dedicatedChoice").append(nativeChoice("mod_config.UseDedicatedServer", "使用独立服务器进入对局"));
  }
  const root = $("matchFields");
  root.replaceChildren();
  for (const path of ["mod_config.match_mode","mod_config.bots","mod_config.bots_switches.BayonetCharge"]) {
    if (supported(path)) root.append(field(path));
  }
  $("networkHint").hidden = !supported("mod_config.Enable60Hz");
  if (!$("networkHint").hidden) {
    root.append(field("mod_config.Enable60Hz"));
    if (supported("mod_config.UnlockAll")) root.append(field("mod_config.UnlockAll"));
  }
  if (legacy("conquest")) {
    const score = field("conquest.target_score");
    root.append(score);
    app.controls.push(() => {
      score.hidden = stock() || !/^conquest/i.test(app.config.mod_config.match_mode);
    });
  }
  $("rotation").hidden = !supported("map_list.mode");
  $("mapFields").replaceChildren();
  if (!$("rotation").hidden) $("mapFields").append(field("map_list.mode"));
  $("matchCard").hidden = !root.childElementCount && $("rotation").hidden;
  $("scenarios").replaceChildren();
  if (nativeMode() && supported("mod_config.bots") && supported("mod_config.match_mode")) {
    const withBots = available("bot_switches", "AimErrorPercent");
    $("sceneHint").textContent = withBots ? "上方选模式与人数，下方选人机行为" : "只调整游戏模式和人数";
    for (const [mode, bots] of [["Rush0", 16], ["Conquest0", 63], ["Breakthrough0", 95]]) {
      const label = host && mode === "Breakthrough0" ? "行动" : MODE_LABELS[mode];
      const node = button(label + " · " + bots + " 人机", () => {
        Object.assign(app.config.mod_config, {match_mode:mode, bots});
        clearInvalid("mod_config.bots");
        edit();
      });
      app.controls.push(() => node.setAttribute("aria-pressed", String(
        app.config.mod_config.match_mode === mode && app.config.mod_config.bots === bots)));
      $("scenarios").append(node);
    }
    if (withBots) {
      const row = make("div", "scenes");
      for (const preset of app.presets.filter(p => p.builtin && nativeScene(p.id))) {
        const title = presetTitle(preset);
        const node = button(title.name, () => applyPreset(preset));
        node.title = title.description;
        node.setAttribute("aria-pressed", String(app.scene === preset.id));
        row.append(node);
      }
      $("scenarios").append(row);
    }
  } else if (legacy("rules")) {
    $("sceneHint").textContent = "套用后可继续微调";
    for (const p of app.presets.filter(item => item.builtin && ["v34_default","vanilla_conservative","no_mortar_infantry","intense_battlefield"].includes(item.id))) {
      const node = button(p.name, () => applyPreset(p));
      node.title = p.description;
      node.setAttribute("aria-pressed", String(app.scene === p.id));
      $("scenarios").append(node);
    }
  }
  $("quickRules").replaceChildren();
  if (available("test5_priority")) {
    if (available("test5_rules")) {
      const path="mod_config.stationary_aa";
      let previous;
      const aa=button("禁防空炮", () => {
        if (settingValue(path) === 0) putSetting(path, previous ?? 100);
        else { previous=settingValue(path); putSetting(path,0); }
        edit();
      });
      aa.dataset.rule="aa";
      app.controls.push(() => aa.setAttribute("aria-pressed",String(settingValue(path) === 0)));
      $("quickRules").append(aa);
    }
    for (const id of ["trip","mortar","air","foot"]) {
      const rule = quickRules[id], previous = new Map();
      const paths = (rule.switches || []).map(k => "mod_config.bots_switches." + k);
      const wanted = new Set((rule.ids || []).map(k => k.toLowerCase()));
      const node = button(rule.label, () => {
        const enable = node.getAttribute("aria-pressed") !== "true";
        for (const path of paths) {
          if (enable) previous.set(path,get(path));
          set(path, enable ? false : previous.has(path) && previous.get(path) !== false ? previous.get(path) : true);
          clearInvalid(path);
        }
        if (wanted.size) {
          const existing = banned("banned_gadgets");
          const included = new Set(existing.map(s => s.toLowerCase()));
          if (enable) previous.set("ids", included);
          const selected = enable ? existing.concat(rule.ids.filter(s => !included.has(s.toLowerCase()))) :
            existing.filter(s => !(wanted.has(s.toLowerCase()) || (id === "trip" && s.toLowerCase() === "tripwire")) ||
              previous.get("ids")?.has(s.toLowerCase()));
          putSetting("mod_config.banned_gadgets", selected.join(","));
        }
        if (!enable) previous.clear();
        edit();
      });
      node.dataset.rule = id;
      node.dataset.search = rule.label;
      app.controls.push(() => {
        const ids = new Set(banned("banned_gadgets").map(s => s.toLowerCase()));
        const checks = [...paths.map(path => get(path) === false), ...Array.from(wanted, k => ids.has(k) || (id === "trip" && ids.has("tripwire")))];
        const all = checks.every(Boolean);
        node.setAttribute("aria-pressed", String(all));
        node.textContent = rule.label + (!all && checks.some(Boolean) ? " · 部分" : "");
        node.disabled = id === "air" && vehicleSwitches.every(k => app.config.mod_config.bots_switches[k] === false);
      });
      $("quickRules").append(node);
    }
  }
  for (const [id, rule] of Object.entries(quickRules)) {
    if (!legacy("rules") || !Object.keys(quickFields(app.config, rule)).every(supported)) continue;
    const node = button(rule.label, () => {
      setQuickRule(app.config, id, node.getAttribute("aria-pressed") !== "true", app.schema.default_config);
      for (const path of Object.keys(quickFields(app.config, rule))) clearInvalid(path);
      edit();
    });
    node.dataset.rule = id;
    node.dataset.search = rule.label;
    $("quickRules").append(node);
  }
  $("sceneCard").hidden = !$("scenarios").childElementCount && !$("quickRules").childElementCount;
}
function clearInvalid(path) {
  for (const input of app.invalid) if (input.dataset.path === path) app.invalid.delete(input);
}
function refreshQuick() {
  const c = app.config;
  $("goTickets").hidden = $("tickets").hidden || !/^(breakthrough|operations)/i.test(c.mod_config.match_mode);
  $("shortcuts").hidden = stock() || !$("quickRules").childElementCount;
  if ($("shortcuts").hidden) return;
  if (available("test5_priority")) {
    message("ruleHint", "纯步兵关闭人机使用各类载具，地图上的固定设施仍由 MSK 管理。");
    return;
  }
  const policy = currentPolicy(), sw = policy.sw;
  const foot = Object.keys(c.vehicle_claims).every(k => c.vehicle_claims[k] === 0) && vehicleSwitches.every(k => sw[k] === false);
  for (const node of $("quickRules").children) {
    const id = node.dataset.rule;
    const inherited = id === "aa" && (foot || policy.fixedBlock) || id === "air" && foot || id === "trip" && policy.bans.has("tripwire");
    const on = id === "foot" ? foot : id === "mortar" ? policy.mortarBlocks.length > 0 :
      id === "aa" ? Boolean(policy.aa) : id === "air" ? sw.Aircraft === false || airClaims.every(k => c.vehicle_claims[k] === 0) :
      inherited || quickActive(c, quickRules[id]);
    const partial = id === "trip" && quickRules.trip.ids.some(k => policy.bans.has(k.toLowerCase())) ||
      id === "air" && airClaims.some(k => c.vehicle_claims[k] === 0) || id === "mortar" && mortarVariants.some(k => policy.bans.has(k));
    node.disabled = Boolean(inherited);
    node.setAttribute("aria-pressed", String(on));
    node.textContent = quickRules[id].label + (partial && !on ? " · 部分" : "");
    node.title = inherited ? "由其他规则限制" : id === "mortar" ? policy.mortarBlocks.join("、") : node.textContent;
  }
  message("ruleHint", foot ? "纯步兵已同时限制飞行载具与固定设施。" : "");
}
function buildControls() {
  app.readings = [];
  app.controls = [];
  app.invalid.clear();
  app.labels.clear();
  buildQuick();
  buildElites();
  buildCombat();
  buildRules();
  buildAdvanced();
  renderOptions();
  renderPresets();
  sync();
}
function sync(origin) {
  for (const refresh of app.controls) refresh(origin);
  if (!$("equipment").hidden) syncBans();
  $("nameCount").textContent = app.config.bot_names?.length ? app.config.bot_names.length + " 个名字" : "自动呼号";
  refreshQuick();
  renderStatus();
  renderChanges();
}

function changes() {
  const items = [];
  function visit(path, a, b) {
    if (b && typeof b === "object" && !Array.isArray(b)) {
      for (const k of new Set([...Object.keys(a), ...Object.keys(b)])) {
        visit(path ? path + "." + k : k, a[k], b[k]);
      }
    } else if (signatureOf(a) !== signatureOf(b)) {
      items.push({path, a, b});
    }
  }
  visit("", app.base, app.config);
  return items;
}
function displayValue(path, value) {
  const key = path.split(".").at(-1);
  const custom = available("test5_diy") && path.startsWith("mod_config.");
  if (loadoutPath(path) && value == null) value = get(path, app.schema).initial;
  if (path === "mod_config.EliteMask") return eliteNames(value).map(k => ELITES[k]).join("、") || "不部署";
  if (value == null && custom) {
    const initial = settingValue(path, app.base);
    return initial == null ? "由 MSK 决定" : displayValue(path, initial) + "（默认）";
  }
  if (value == null) return nativeMode() ? "由 MSK 决定" : "保留原值";
  if (custom && key in tuningInfo) return value + " " + tuningInfo[key][1];
  if (custom && key in tuningGroups) return value ? "使用优化" : "MSK 原版";
  if (path === "mod_config.Squad") return value === 0 ? "自动分队" : "第 " + value + " 小队";
  if (path === "mod_config.UseDedicatedServer") return value ? "独立服务器" : "房主模拟";
  if (path === "mod_config.Enable60Hz") return value ? "60 Hz" : "30 Hz";
  if (path === "mod_config.UnlockAll") return value ? "全解" : "按等级解锁";
  if (path === "bot_names") return value.length + " 个名字";
  if (value === -1 && path.startsWith("operations.")) return "原版值";
  if (path.startsWith("weapon_extensions.")) return value ? "启用" : "未启用";
  if (path === "elite_kits.classes") return eliteNames(eliteMask(value)).map(key => ELITES[key]).join("、") || "不部署";
  if (value === "") return "无";
  return choiceText[value] ?? String(value);
}
function deploymentConfig() {
  if (!nativeMode()) return app.config;
  // Native operations are sparse. Omitting an untouched key keeps the installed
  // value, while an explicit -1 restores the original ticket policy.
  const draft = {mod_config:{bots_switches:{}}, operations:{}, map_list:{}};
  for (const {path, b} of changes()) {
    if (b !== null && supported(path)) set(path, b, draft);
  }
  return draft;
}
function previewConfig() {
  if (!alpha5Host()) return app.config;
  const mod = Object.fromEntries(Object.entries(app.config.mod_config)
    .filter(([k]) => k === "bots_switches" || supported("mod_config."+k)));
  return {...app.config,mod_config:mod};
}
function writesGameplay() {
  return app.restoreGameplay || changes().some(({path, b}) =>
    (path.startsWith("mod_config.") && b !== null || path.startsWith("operations.")) && supported(path));
}
function renderChanges() {
  const items = changes();
  const files = [];
  if (legacy()) {
    files.push("bf1bot_patches.txt", "bf1bot_spot.ini", "bf1bot_tweaks.ini");
    if (app.config.bot_names !== null) files.push("bf1bot_names.txt");
    if (app.inspect?.proxy_update_available && available("copy_proxy_dll")) files.push("dinput8.dll");
  }
  if (available("test5_priority") && items.some(item => item.path === "bot_names")) files.push("bf1bot_names.txt");
  if (writesGameplay() || legacy() && Object.keys(TICKETS).some(k => app.config.operations[k] !== -1)) files.push("config.txt");
  if (available("map_list") && app.config.map_list.mode && (!nativeMode() || app.config.map_list.mode !== app.base.map_list.mode)) files.push("MapList.txt");
  $("pendingFiles").textContent = files.length ? "部署时核对 " + files.join("、") : "暂无待写入文件";
  const list = $("changeList");
  list.replaceChildren();
  if (app.restoreGameplay) list.append(make("li", "", "从最早的同版本备份恢复玩法键，再应用明确填写的数值。"));
  for (const {path, a, b} of items) {
    const title = app.labels.get(path) || PARAM_LABELS[path.split(".").at(-1)] || path;
    const item = make("li", "", title + "　" + displayValue(path, a) + " → " + displayValue(path, b));
    item.title = path;
    list.append(item);
  }
  if (!list.childElementCount) list.append(make("li", "", "相对当前配置来源没有改动"));
  const review = $("reviewChanges");
  review.hidden = !available("test5_diy") || !items.length;
  review.textContent = "查看 " + items.length + " 项改动";
  review.onclick = () => switchTab("advanced", $("changeList"));
  $("dirtyIndicator").hidden = !dirty();
  $("dirtyIndicator").textContent = app.saved === signatureOf(app.config) ? "已保存 · 待部署" : "未保存 · 待部署";
}

const previewFiles = ["config.txt", "MapList.txt", "bf1bot_tweaks.ini", "bf1bot_spot.ini", "bf1bot_names.txt"];
function renderPreview() {
  const files = app.preview?.files;
  const names = files ? previewFiles.filter(k => typeof files[k] === "string") : [];
  const picker = $("previewFile");
  options(picker, names.map(k => [k,k]), names.includes(picker.value) ? picker.value : names[0]);
  picker.disabled = !names.length;
  $("codePreview").textContent = names.length ? files[picker.value] : "等待配置校验";
  $("btnCopyPreview").disabled = !names.length;
  $("patchCount").textContent = app.preview?.valid && legacy() ? app.preview.row_count + " 条补丁" : "";
}
function validDraft() {
  return app.online && app.preview?.valid === true && app.validated === signatureOf(app.config);
}
function scanned() {
  return Boolean(app.inspect && app.gameDir && app.gameDir === $("gameDirInput").value.trim());
}
function updateActions() {
  $("mainContent").inert = app.busy || !app.initialized;
  $("service").textContent = app.online ? "本机服务已连接" : app.busy ? "连接中" : "连接已断开";
  $("serviceLight").dataset.tone = app.online ? "good" : app.busy ? "off" : "bad";
  const valid = validDraft() && !app.busy;
  const profile = selectedProfile();
  const checked = scanned() && !app.loadError;
  const deploy = valid && checked && !soloProblem() && !app.inspect.proxy_source_error && (legacy() || nativeMode()) && available("mod_config");
  $("btnSaveRepo").disabled = !valid || Boolean(app.compatibility && !nativeMode() && !legacy());
  $("savePreset").disabled = !valid;
  $("btnDeployGame").disabled = !deploy || playMode() === "join";
  const mode = playMode(), joining = mode === "join";
  $("launchLabel").textContent = joining ? "启动并加入好友" : mode === "server" ? "部署并启动独立服务器" : mode === "host" ? "部署并启动房主端" : "一键部署并启动";
  $("listAddresses").disabled = !checked || !app.online || app.busy;
  const readyToStart = joining ? app.online && checked && !app.busy && friendEndpoint() : deploy;
  $("btnDeployLaunch").disabled = !readyToStart || !available("launch", "deploy_and_launch") || !app.compatibility.host || profile?.ready !== true ||
    Boolean(eliteConflict(profile)) || Boolean(app.profileError);
  $("btnLoadFromGame").disabled = !app.online || !scanned();
  $("selLaunchProfile").disabled = !app.online || !scanned() || !available("external_profiles");
  $("btnSaveRepo").textContent = nativeMode() ? "另存为预设" : "仅保存配置";
  $("btnSaveRepo").title = nativeMode() ? "保存为本地预设，保留游戏目录原状" : "仅保存补丁默认值，原生玩法请另存预设或部署";
  let hint = !app.online ? "请先恢复本机连接" : !scanned() ? "请先扫描游戏目录" :
    app.loadError ? "游戏配置读取失败，请重新读取" : !app.preview ? "正在校验…" : !app.preview.valid ? "请检查标出的设置" :
    soloProblem() ? "请先修复单人组件，再重新扫描" : app.inspect.proxy_source_error ? "请先更新代理并重新扫描" :
    !available("mod_config") ? "当前配对不可部署" : !available("deploy_and_launch","launch") ? reason("deploy_and_launch","launch") :
    !profile?.ready || eliteConflict(profile) || app.profileError ? "请检查启动方案" :
    nativeMode() ? (dirty() ? applyTime() : "当前设置已读取，修改后点「部署配置」") : "配置已校验";
  if (joining && checked && app.online && !app.profileError && profile?.ready) {
    hint = !friendEndpoint() ? "请在「快速开局」填写房主地址" : "加入好友，不部署本机设置";
  }
  if (app.busy) hint = app.task;
  $("actionHint").textContent = hint;
  $("actionHint").title = app.gameDir;
}
function invalidate() {
  clearTimeout(app.timer);
  app.preview = null;
  app.revision++;
  renderPreview();
  updateActions();
}
function edit(origin) {
  invalidate();
  if (app.scene) {
    app.scene = "";
    for (const item of $("scenarios").querySelectorAll("button")) item.setAttribute("aria-pressed", "false");
  }
  sync(origin);
  if (!app.online) return;
  banner("");
  app.timer = setTimeout(runPreview, 150);
}
async function runPreview() {
  invalidate();
  const revision = app.revision;
  const signature = signatureOf(app.config);
  try {
    const bad = app.invalid.values().next().value;
    const data = bad ? {valid:false, errors:[bad.getAttribute("aria-label") + " 需要填写 " + bad.min + "–" + bad.max +
      (bad.step === "1" ? " 的整数。" : " 范围内的数值。")]} :
      await api("POST", "/api/preview", {config:previewConfig(), game_dir:app.gameDir, ...isolatedOptions()});
    if (revision !== app.revision) return;
    if (typeof data.valid !== "boolean" || (!data.valid && !Array.isArray(data.errors)) ||
        (data.valid && (!Number.isInteger(data.row_count) || typeof data.files?.["config.txt"] !== "string" ||
          nativeMode() && data.row_count !== 0))) throw new Error("服务返回了无效的预览，请检查目录与版本。");
    app.online = true;
    app.preview = data;
    app.validated = signature;
    banner(data.valid ? "" : data.errors.join("　"));
    renderPreview();
    updateActions();
  } catch (error) {
    if (revision !== app.revision) return;
    disconnected(error);
  }
}
// Reuse only the gameplay portion of compatible presets. Never advertise proxy-only effects.
function nativeScene(id) {
  if (available("test5_priority")) {
    if (id === "intense_battlefield" && available("test5_rules")) return ["高氛围烟雾混战", "开放载具和支援，烟雾偏好 85%，开启烟雾遮挡，瞄准误差 120%。"];
    if (id === "intense_battlefield") return ["载具混战", "启用各类载具、投掷、支援与迫击炮，瞄准误差 120%。"];
    if (id === "stock_gameplay") return ["关闭附加优化", "关闭精英兵、随机名、让座和换边，清空禁用清单。保留人数、模式、小队和原生开关，附加规则恢复初始值。" +
      (available("GrenadeTiming") ? "五组优化关闭，保留微调数值。" : "")];
  }
  return nativeScenes[id];
}
const nativeScenes = {
  v34_default: ["步兵与载具", "开放载具、支援与投掷，瞄准误差 100%。"],
  vanilla_conservative: ["降低强度", "保留载具和支援，瞄准误差调至 175%。"],
  no_mortar_infantry: ["步兵为主", "关闭人机载具与迫击炮，瞄准误差调至 120%。"],
  training_range: ["训练局", "关闭人机载具与迫击炮，瞄准误差调至 400%。"],
};
function presetTitle(preset) {
  const scene = nativeMode() && nativeScene(preset.id);
  return scene ? {name:scene[0], description:scene[1]} : preset;
}
function renderPresets(selected) {
  const list = app.presets.filter(p => !p.builtin || legacy() || nativeMode() &&
    available("bot_switches", "AimErrorPercent") && nativeScene(p.id));
  const picker = $("presetSelect");
  const key = selected ?? picker.value;
  options(picker, list.map(p => [p.id, presetTitle(p).name + (p.builtin ? " · 内置" : "")]), list.some(p => p.id === key) ? key : list[0]?.id);
  picker.disabled = $("loadPreset").disabled = !list.length || !legacy() && !nativeMode();
  $("resetDefault").disabled = !legacy() && !nativeMode();
  presetInfo();
}
function presetInfo() {
  const preset = app.presets.find(p => p.id === $("presetSelect").value);
  $("deletePreset").disabled = !preset || preset.builtin;
  $("presetInfo").textContent = preset ? presetTitle(preset).description : "暂无可用预设。可在下方保存当前设置。";
}
function applyPreset(preset) {
  const next = deepClone(app.config);
  const p = preset.config;
  const restore = preset.id === "stock_gameplay";
  const scene = preset.builtin && !restore && preset.id !== "default";
  if (legacy()) {
    for (const key of Object.keys(p)) {
      if (!legacy(key) || ["mod_config","operations","map_list","diagnostics"].includes(key)) continue;
      if (scene && ["elite_kits","conquest"].includes(key)) continue;
      if (key === "bot_names" && p.bot_names === null) continue;
      if (key === "elite_kits" && preset.builtin) continue;
      next[key] = deepClone(p[key]);
    }
  }
  if (available("test5_priority") && !preset.builtin && p.bot_names != null) next.bot_names = deepClone(p.bot_names);
  if (available("test5_loadout") && !preset.builtin) {
    for (const key of ["banned_weapons","banned_gadgets"]) {
      if (p.mod_config[key] == null && p.rules[key]) next.mod_config[key] = p.rules[key];
    }
  }
  for (const key of Object.keys(p.mod_config)) {
    const paths = key === "bots_switches" ? Object.keys(p.mod_config[key]).map(k => "mod_config.bots_switches." + k) : ["mod_config." + key];
    for (const path of paths) {
      const value = get(path, p);
      if (!supported(path) || ((scene || nativeMode()) && value == null)) continue;
      const fromBase = available("test5_diy") && (key in OFFLINE_KEYS || loadoutPath(path)) && value === settingValue(path, app.base);
      set(path, fromBase ? get(path, app.base) : value, next);
    }
  }
  if (available("test5_rules")) {
    for (const key of ruleKeys()) {
      const spec = app.schema.mod_config[key];
      let value;
      if (restore || preset.id === "default") value = spec.initial;
      else if (preset.builtin && (spec.live || key==="smoke_sight" || key==="shotgun_reaction_ms")) value = p.rules[key];
      else if (!preset.builtin && p.mod_config[key] == null) value = preset.legacy_rules?.[key];
      if (value != null) next.mod_config[key] = settingValue("mod_config."+key,app.base) === value ? app.base.mod_config[key] : value;
    }
  }
  if (restore && available("test5_priority")) {
    if (alphaAI()) {
      Object.assign(next.mod_config, {EngineProcessors:0, SimulationCores:false, AimErrorBoost:false});
      for (const k of cavalryKeys) next.mod_config[k] = 0;
    }
    for (const k of [...Object.keys(tuningGroups), ...priorityKeys.filter(k => k !== "DriverDelay"), "EliteBots", "ElitePlayers"]) {
      if (supported("mod_config."+k)) next.mod_config[k] = false;
    }
    next.mod_config.banned_weapons = next.mod_config.banned_gadgets = "";
  }
  if (preset.id === "default" && available("test5_diy")) {
    const keys = oldTuningKeys();
    if (available("test5_loadout")) keys.push(...loadoutKeys);
    if (available("ElitePlayers")) keys.push("ElitePlayers");
    if (available("test5_priority")) keys.push(...priorityKeys, "Squad");
    if (alphaAI()) keys.push("EngineProcessors", "SimulationCores", "AimErrorBoost", ...cavalryKeys);
    for (const k of keys) {
      const presetValue = k === "EliteBots" && app.compatibility.upstream === "v0.5-alpha" ? true : app.schema.mod_config[k].initial ?? true;
      const path = "mod_config." + k;
      next.mod_config[k] = settingValue(path, app.base) === presetValue ? get(path, app.base) : presetValue;
    }
  }
  if (!scene && !(restore && nativeMode())) {
    for (const key of Object.keys(TICKETS)) if (supported("operations." + key)) next.operations[key] = p.operations[key];
    if (available("map_list")) next.map_list.mode = p.map_list.mode;
  }
  app.config = next;
  app.restoreGameplay = restore && legacy("rules");
  app.scene = scene ? preset.id : "";
  invalidate();
  buildControls();
  const title = presetTitle(preset);
  source(title.name, title.description);
  if (app.online) app.timer = setTimeout(runPreview, 150);
  toast("已加载「" + title.name + "」" + (nativeMode() ? "，已套用当前版本支持的设置。" : ""));
}
async function savePreset(name, description) {
  if (!name) throw new Error("请填写预设名称。");
  const config = deepClone(previewConfig());
  if (available("test5_diy")) {
    for (const k of oldTuningKeys()) config.mod_config[k] = settingValue("mod_config." + k);
    if (available("test5_rules")) for (const k of ruleKeys()) config.mod_config[k] = settingValue("mod_config." + k);
    if (available("test5_priority")) for (const k of [...priorityKeys,"Squad"]) config.mod_config[k] = settingValue("mod_config." + k);
    if (alphaAI()) for (const k of ["EngineProcessors","SimulationCores","AimErrorBoost",...cavalryKeys]) config.mod_config[k] = settingValue("mod_config." + k);
    if (available("test5_loadout")) for (const k of loadoutKeys) config.mod_config[k] = settingValue("mod_config." + k);
    if (available("ElitePlayers")) config.mod_config.ElitePlayers = settingValue("mod_config.ElitePlayers");
  }
  const preset = await api("POST", "/api/presets", {name, description, config});
  app.presets.push(preset);
  app.saved = signatureOf(app.config);
  renderChanges();
  renderPresets(preset.id);
  $("presetName").value = $("presetDesc").value = "";
  toast("已保存本地预设「" + name + "」。可在「高级与日志」加载。");
}
async function saveConfig() {
  if (nativeMode()) {
    const stamp = new Date().toLocaleString("zh-CN", {hour12:false});
    return savePreset((available("test5_diy") ? "人机调校 " : "原生配置 ") + stamp, "快速开局 · " + versionName(app.compatibility.upstream));
  }
  const result = await api("POST", "/api/save-repo", {config:app.config});
  source(app.configDir + "/", "补丁默认值");
  if (!writesGameplay() && app.config.map_list.mode === app.base.map_list.mode) app.saved = signatureOf(app.config);
  renderChanges();
  toast("已保存 " + result.row_count + " 条补丁的默认设置。原生玩法和轮换需另存预设或部署。");
}
async function deletePreset() {
  const id = $("presetSelect").value;
  const item = app.presets.find(p => p.id === id);
  if (!item || item.builtin || !window.confirm("删除预设「" + item.name + "」？")) return;
  await api("DELETE", "/api/presets/" + encodeURIComponent(id));
  app.presets = app.presets.filter(p => p.id !== id);
  renderPresets();
  toast("已删除预设。");
}

function adopt(state) {
  const draft = config => ({config, base:deepClone(config), restoreGameplay:false, scene:""});
  app.drafts = state.solo_config ? {solo:draft(state.solo_config), online:draft(state.config)} : null;
  if (state.server_config) app.drafts.server = draft(state.server_config);
  app.config = app.drafts ? app.drafts[draftKey()].config : state.config;
  app.loadError = state.load_error || "";
  const game = state.config_source === "game";
  if (!game && app.inspect?.native_config) {
    app.config.mod_config = deepClone(app.inspect.native_config);
    app.config.operations = deepClone(app.inspect.operations);
  }
  app.base = deepClone(app.config);
  app.saved = null;
  app.restoreGameplay = false;
  app.scene = "";
  let label = {game:"游戏目录", package_defaults:"补丁包默认", baseline:"内置默认", repo:app.configDir + "/"}[state.config_source];
  if (!game && app.inspect?.native_config) label += " + 游戏玩法";
  source(app.drafts ? draftName() : label, game ? app.gameDir : label);
}
async function readOptions() {
  const opts = await api("GET", "/api/launch-options");
  applyOptions(opts);
}
function applyOptions(opts) {
  if (signatureOf(opts.compatibility) !== signatureOf(app.compatibility)) {
    app.inspect = null;
    app.options = null;
    throw new Error("上游或游戏目录已经变化，请重新扫描。");
  }
  app.options = opts;
  app.profileError = "";
}
async function changeProfile() {
  const key = $("selLaunchProfile").value;
  try {
    const result = await api("POST", "/api/launch-options", {profile:key});
    if (result.profile_key !== key) throw new Error("服务未确认所选方案。");
    applyOptions(result);
    toast("已记住资源方案。");
  } catch (error) {
    app.profileError = "方案未确认，请重新选择或扫描";
    throw error;
  } finally {
    renderOptions();
    renderStatus();
  }
}
function patchSummary(log) {
  if (!log) return "暂无代理日志";
  const missing = log.elite_deployment?.companion_missing_mask;
  const stats = log.patch_summary;
  return ["上次代理记录 · PID " + log.pid, log.version, log.revision,
    stats && ("应用 " + stats.ok + " · 失败 " + stats.fail + " · 跳过 " + stats.skipped),
    log.watchdog && ("复核失败 " + log.watchdog.failed),
    log.spot_stats && ("标记 " + log.spot_stats.total + " 次"),
    missing ? "缺少精英资源 " + eliteNames(missing).map(k => ELITES[k]).join("、") : "",
  ].filter(Boolean).join("　");
}
function renderInspection() {
  const info = app.inspect;
  $("directoryInfo").textContent = !info ? "未扫描游戏目录" :
    [versionName(info.upstream), info.compatibility.host, info.compatibility.reason, info.proxy_install_hint, info.proxy_source_error,
      info.proxy_downgrade_blocked ? "已安装更新版本，禁止降级代理" : info.proxy_update_available ? "部署时将同步代理" : "",
      info.settings_warning, app.loadError].filter(Boolean).join(" · ");
  const proxy = app.proxy;
  $("proxyStatus").textContent = alpha5Host() ?
    draftName() + " · 战斗、换边、座位和载具限制部署后自动更新。配装在下次分配时生效，整局重生、随机名和进程设置需重启对应模式。" :
    available("test5_diy") ? (alphaAI() ? draftName() + " · 伤害、瞄准和骑兵部署后自动更新" : "测试5 专用人机优化") + " · 配装类下次配装时读取，其他项重启后生效。" : nativeMode() ? "使用 MSK 原生入口，已隔离 v0.3 代理和旧日志。" : [info?.proxy_version && "游戏目录代理 " + info.proxy_version,
    proxy.problem || (proxy.needs_recompile ? "本地代理缺失或需重新编译" : "本地代理 " + (proxy.version || "已生成")),
    proxy.gcc_available ? "编译器可用" : "未发现本地编译器"].filter(Boolean).join(" · ");
  $("patchLog").textContent = available("test5_ai") ? (battleReport()?.test5_last_run || "等待启动验证") : nativeMode() ? "" : patchSummary(info?.patch_log);
  const files = info ? Object.entries(info.files) : [];
  $("fileList").replaceChildren(...files.map(([name, f]) => make("small","", name + " · " + (f.exists ? fmtBytes(f.size) : "缺失"))));
  const vanilla = app.vanilla;
  const ids = vanilla?.identities?.map(i => i.filename + " " + versionName(i.kind));
  $("vanillaStatus").textContent = vanilla?.present ?
    ["纯净备份",vanilla.created,ids?.length ? ids.join("、") : "未记录上游身份"].filter(Boolean).join(" · ") :
    "尚无纯净备份。首次写入前将自动创建。";
  const backups = $("backupsList");
  backups.replaceChildren();
  for (const backup of (alphaServer() ? info?.server_backups : alphaAI() ? info?.solo_backups : info?.backups) ?? []) {
    const item = make("div","split backup");
    const names = [...backup.files, ...backup.absent];
    const description = make("div", "", backup.id + " · " + (backup.upstream ? versionName(backup.upstream) : "上游未记录"));
    description.append(make("small", "", names.join("、") || "无文件变化"));
    const restore = button("回退", () => single(() => rollback(backup), "正在回退配置…"));
    restore.disabled = !names.length || !available("mod_config") ||
      (backup.upstream || nativeMode()) && backup.upstream !== app.compatibility.upstream ||
      nativeMode() && names.some(n => !["config.txt","MapList.txt"].includes(n));
    if (restore.disabled) restore.title = names.length ? "备份与当前上游不匹配" : "没有可回退文件";
    item.append(description, restore);
    backups.append(item);
  }
  if (!backups.childElementCount) backups.append(make("p", "", "暂无历史备份"));
  const logs = info?.runtime_logs ?? [];
  options($("runtimeLog"), [["","最近一局"], ...logs.map(f => [f.path, f.name + " · " + fmtBytes(f.size)])], "");
}
async function inspect(dir) {
  app.inspect = null;
  app.options = null;
  app.vanilla = null;
  const result = await api("POST", "/api/game-dir/inspect", {game_dir:dir});
  if (app.initialized) app.proxy = await api("POST", "/api/proxy/status");
  if (app.gameDir !== result.game_dir || result.compatibility.upstream !== app.compatibility?.upstream) {
    app.playMode = "solo";
    app.serverOptimized = true;
    app.serverRoster = null;
    $("serverRequests").hidden = true;
    $("friendAddress").value = "";
    $("localAddress").replaceChildren();
    $("localAddress").hidden = $("copyAddress").hidden = true;
    $("listAddresses").textContent = "查看本机地址";
    message("addressNote", "端口沿用原包示例 25200。控制台不检测端口是否可达。");
  }
  app.gameDir = result.game_dir;
  $("gameDirInput").value = app.gameDir;
  app.compatibility = result.compatibility;
  app.capabilities = result.capabilities;
  await readOptions();
  app.vanilla = await api("GET", "/api/game-dir/vanilla?game_dir=" + encodeURIComponent(app.gameDir));
  app.inspect = result;
}
async function scan(dir, load = false, force = false) {
  if (!dir) throw new Error("请填写游戏根目录。");
  const changed = app.gameDir !== dir;
  if (!force && (load || changed) && dirty() && !window.confirm("读取目录配置会替换当前编辑，继续吗？")) return;
  const pending = changed ? [] : Object.entries(app.drafts ?? {}).filter(([key,d]) =>
    key !== draftKey() && (d.restoreGameplay || signatureOf(d.config) !== signatureOf(d.base)));
  invalidate();
  await inspect(dir);
  try {
    if (load) {
      const state = await api("POST","/api/game-dir/load",{game_dir:app.gameDir});
      adopt({...state, config_source:"game"});
    } else if (changed || force || !dirty()) {
      adopt(await api("GET","/api/state"));
    }
    for (const [key, d] of pending) if (app.drafts?.[key]) app.drafts[key] = d;
  } catch (error) {
    app.loadError = error.message;
    renderInspection();
    throw error;
  }
  renderInspection();
  buildControls();
  await runPreview();
}
async function importMod() {
  const game_dir = $("gameDirInput").value.trim(), zip_path = $("modZipInput").value.trim();
  if (!game_dir || !zip_path) throw new Error("请填写游戏目录与原包 ZIP 或 Alpha 目录路径。");
  if (!window.confirm("请先退出游戏。导入 v0.5 会备份并隔离不兼容的旧存档，保留个人配置。继续导入吗？")) return;
  invalidate();
  const result = await api("POST", "/api/game-dir/import-mod", {game_dir, zip_path});
  message("importStatus", "已导入 " + versionName(result.upstream) + "，写入 " + result.files.length +
    " 个文件。" + (result.renamed ? "请运行一键安装，再扫描目录。" : "") +
    (result.previous_build ? "原版本已备份到 " + result.previous_build : ""));
  await scan(result.game_dir, false, true);
}
async function rollback(backup) {
  if (!scanned()) throw new Error("目录已更改，请先扫描。");
  if (!window.confirm("请先退出游戏。将回退到 " + backup.id + " 并替换当前编辑，继续吗？")) return;
  invalidate();
  const result = await api("POST", "/api/game-dir/rollback", {game_dir:app.gameDir, backup_id:backup.id, ...isolatedOptions()});
  await scan(result.game_dir, false, true);
  toast("已回退到 " + result.backup_id);
}
async function deploy(launch) {
  if (!scanned()) throw new Error("请先扫描游戏目录。");
  const data = {game_dir:app.gameDir, config:deploymentConfig(), write_mod_config:writesGameplay(),
    restore_gameplay:app.restoreGameplay};
  if (playMode() === "server") Object.assign(data, {headless:true, alpha_server:alphaServer()});
  else if (alphaAI()) data.alpha_solo = true;
  if (!available("copy_proxy_dll")) data.copy_proxy_dll = false;
  if (launch) data.profile = app.options.profile_key;
  const result = await api("POST", launch ? "/api/deploy-and-launch" : "/api/game-dir/deploy", data);
  if (launch && (result.launched !== true || !result.host || typeof result.arguments !== "string")) {
    throw new LocalConnectionError("启动回执不完整，请核对结果后再操作。");
  }
  if (!result.backup_id || result.game_dir !== app.gameDir) throw new LocalConnectionError("部署回执不完整，请核对结果后再操作。");
  const text = launch ? "已部署，已提交启动请求 · " + result.host + " " + result.arguments :
    nativeMode() ? "配置已部署 · " + applyTime().replace(/^部署后/,"") : "配置已部署";
  toast(text + "　备份 " + result.backup_id);
  app.base = deepClone(app.config);
  app.restoreGameplay = false;
  source("游戏目录", result.game_dir);
  renderChanges();
  await scan(result.game_dir, false, true);
}

async function refreshLogs() {
  const request = ++app.logRequest;
  const params = new URLSearchParams({level:$("logLevel").value, limit:"150"});
  for (const [k,id] of [["error_category","logCategory"],["q","logQuery"],["request_id","logRequest"]]) {
    if ($(id).value.trim()) params.set(k,$(id).value.trim());
  }
  try {
    const data = await api("GET", "/api/app-logs?" + params);
    if (request !== app.logRequest) return;
    app.logsLoaded = true;
    $("logSession").textContent = [data.session_id, "共 " + data.counts.total + " 条", "错误 " + data.counts.ERROR, "警告 " + data.counts.WARNING].join(" · ");
    $("logFiles").replaceChildren(...data.files.map(f => make("p", "", f.name + " · " + fmtBytes(f.size))));
    const root = $("logEvents");
    root.replaceChildren();
    for (const event of data.events) {
      const node = fold([event.level, event.timestamp, event.message].join("　"));
      node.dataset.level = event.level;
      node.append(make("pre", "", JSON.stringify(event, null, 2)));
      root.append(node);
    }
    if (!root.childElementCount) root.append(make("p", "", "当前筛选无匹配事件"));
  } catch (error) {
    if (request === app.logRequest) $("logSession").textContent = "无法读取日志。" + error.message;
  }
}
async function verifyLog() {
  const log_path = $("manualLog").value.trim() || $("runtimeLog").value;
  if (!log_path && !scanned()) throw new Error("请指定日志或先扫描目录。");
  $("verifyReport").hidden = true;
  $("verifyInfo").textContent = "";
  const result = await api("POST","/api/logs/verify",{game_dir:scanned() ? app.gameDir : undefined, log_path});
  const metrics = result.metrics;
  $("verifyInfo").textContent = ["PID " + result.pid, metrics.active_minutes.toFixed(1) + " 分钟",
    "上车 " + metrics.autoboard_confirmed + " 次", "部署选择 " + metrics.deployment.choices + " 次",
    "卡顿 " + metrics.movement.stalls + " 次", patchSummary(result.patch_log)].join(" · ");
  message("verifyReport", result.report);
}
async function copyText(id) {
  await navigator.clipboard.writeText($(id).textContent);
  toast("已复制到剪贴板。");
}
async function report(download) {
  const result = await api("GET", "/api/app-logs/export");
  if (!result.text) throw new Error("未收到脱敏报告。");
  if (!download) {
    await navigator.clipboard.writeText(result.text);
    toast("已复制脱敏报告。");
    return;
  }
  const a = make("a");
  a.download = result.filename;
  a.href = URL.createObjectURL(new Blob([result.text], {type:"text/plain;charset=utf-8"}));
  a.click();
  URL.revokeObjectURL(a.href);
  toast("已生成脱敏报告。");
}
function bind() {
  $("playSolo").onclick = () => choosePlayMode("solo");
  $("playHost").onclick = () => choosePlayMode("host");
  $("playServer").onclick = () => choosePlayMode("server");
  $("serverTuned").onclick = () => choosePlayMode("server", true);
  $("serverNative").onclick = () => choosePlayMode("server", false);
  $("joinLocalServer").onclick = () => single(joinLocalServer, "加入本机独立服…", true);
  $("refreshServerPlayers").onclick = () => single(() => refreshServerPlayers(), "读取服务端名单…");
  $("serverPlayer").onchange = serverActions;
  $("submitServerRequest").onclick = () => single(() => refreshServerPlayers(true), "提交请求…");
  $("openServerPanel").onclick = () => window.open("http://127.0.0.1:10721/", "_blank", "noopener,noreferrer");
  $("playJoin").onclick = () => choosePlayMode("join");
  $("friendAddress").oninput = () => { $("joinElitePlayers").checked = false; renderStatus(); updateActions(); };
  $("listAddresses").onclick = () => single(listAddresses, "读取本机地址…");
  $("copyAddress").onclick = async () => {
    try {
      await navigator.clipboard.writeText($("localAddress").value);
      toast("已复制联机地址，可发给好友。");
    } catch {
      message("addressNote", "浏览器不允许复制。请手动复制此地址 " + $("localAddress").value);
    }
  };
  for (const item of document.querySelectorAll("[data-tab]")) item.onclick = () => switchTab(item.dataset.tab);
  $("settingsSearch").oninput = search;
  $("settingsSearch").onkeydown = e => {
    if (e.key === "Escape") clearSearch();
    if (e.key === "Enter") $("searchResults").querySelector("button")?.click();
  };
  document.addEventListener("click", event => {
    if (!event.target.closest(".search")) clearSearch();
  });
  $("goDirectory").onclick = () => switchTab("advanced", $("directory"));
  $("goTickets").onclick = () => switchTab("rules", $("tickets"));
  $("eliteBrief").onclick = () => switchTab("combat", $("eliteCard"));
  $("exitStock").onclick = () => {
    if (!app.busy) { app.config.rules.upstream_only = app.restoreGameplay = false; edit(); }
  };
  $("resetTickets").onclick = resetTickets;
  $("equipmentSearch").oninput = renderEquipment;
  $("botNames").oninput = e => editNames(e.target.value);
  $("useBuiltinNames").onclick = () => single(() => useNames(), "读取名单…");
  $("importNames").onchange = e => {
    const file = e.target.files[0];
    e.target.value = "";
    if (file) return single(() => useNames(file), "正在导入名单…");
  };
  $("selLaunchProfile").onchange = () => single(changeProfile, "正在记忆方案…");
  $("gameDirInput").oninput = () => {
    invalidate();
    $("directoryInfo").textContent = "目录已修改，请扫描后再部署。";
    if (scanned() && app.online) app.timer = setTimeout(runPreview, 150);
  };
  $("btnInspectDir").onclick = () => single(() => scan($("gameDirInput").value.trim()), "扫描目录…");
  $("btnLoadFromGame").onclick = () => single(() => scan(app.gameDir, true), "读取游戏配置…");
  $("btnImportMod").onclick = () => single(importMod, "正在导入模组，请保持窗口打开…");
  $("presetSelect").onchange = presetInfo;
  $("loadPreset").onclick = () => applyPreset(app.presets.find(p => p.id === $("presetSelect").value));
  $("resetDefault").onclick = () => applyPreset({config:app.schema.default_config, name:"内置默认", id:"default", builtin:true, description:"当前版本默认配置"});
  $("savePreset").onclick = () => single(() => savePreset($("presetName").value.trim(), $("presetDesc").value.trim()), "保存预设…", true);
  $("deletePreset").onclick = () => single(deletePreset, "删除预设…");
  $("previewFile").onchange = renderPreview;
  $("btnCopyPreview").onclick = () => single(() => copyText("codePreview"), "复制文本…", true);
  $("copyUpdate").onclick = () => single(() => copyText("checkCommand"), "复制命令…");
  $("btnSaveRepo").onclick = () => single(saveConfig, "保存配置…", true);
  $("btnDeployGame").onclick = () => single(() => deploy(false), "正在备份并部署…", true);
  $("btnDeployLaunch").onclick = () => playMode() === "join" ?
    single(joinFriend, "正在提交好友直连请求…") :
    single(() => deploy(true), "正在校验、部署并请求启动…", true);
  $("btnRetryConnection").onclick = connect;
  $("refreshLogs").onclick = refreshLogs;
  $("logLevel").onchange = $("logCategory").onchange = refreshLogs;
  $("logQuery").oninput = $("logRequest").oninput = () => {
    app.logRequest++;
    clearTimeout(app.logTimer);
    app.logTimer = setTimeout(refreshLogs, 250);
  };
  $("clearLogs").onclick = () => {
    $("logLevel").value = "ALL";
    $("logCategory").value = $("logQuery").value = $("logRequest").value = "";
    return refreshLogs();
  };
  $("verifyLog").onclick = () => single(verifyLog, "正在验证对局日志…");
  $("copyReport").onclick = () => single(() => report(false), "正在生成脱敏报告…");
  $("downloadReport").onclick = () => single(() => report(true), "正在生成脱敏报告…");
  for (const kind of ["error", "unhandledrejection"]) window.addEventListener(kind, event => {
    const err = event.error || event.reason;
    api("POST", "/api/logs/client-error", {kind, tab:app.tab, message:String(event.message || err),
      stack:err?.stack?.slice(0,2000)}).catch(error => console.error("无法记录前端错误", error));
  });
}
async function connect() {
  if (app.busy) return;
  app.busy = true;
  app.task = "正在连接本机服务…";
  $("btnRetryConnection").disabled = true;
  updateActions();
  try {
    if (!app.initialized) {
      const [schema, state, presets, proxy, equipment] = await Promise.all([
        api("GET","/api/schema"), api("GET","/api/state"), api("GET","/api/presets"), api("POST","/api/proxy/status"),
        api("GET","/api/equipment").catch(error => {
          message("catalogError", "完整装备目录暂不可用，仅显示常用型号。" + error.message);
          return null;
        }),
      ]);
      app.schema = schema;
      app.presets = presets.presets;
      app.proxy = proxy;
      app.equipment = equipment;
      app.configDir = state.config_dir;
      document.title = "BF1BOT AI 控制台 · " + schema.release;
      $("build").textContent = "纯净分享版 · " + schema.release;
      $("buildInfo").textContent = [schema.release, schema.build.revision, schema.build.git_commit,
        "补丁基线 " + schema.patch_baseline, "配置格式 " + schema.config_schema].filter(Boolean).join(" · ");
      if (schema.updates_in_tools) {
        $("updateFolder").textContent = "补丁目录的 tools 文件夹里";
        $("checkCommand").textContent = ".\\tools\\一键检查更新.bat -CheckOnly";
      }
      app.compatibility = state.compatibility;
      app.capabilities = state.capabilities;
      if (state.game_dir) await inspect(state.game_dir);
      adopt(state);
      renderInspection();
      buildControls();
      app.initialized = true;
    } else if (app.profileError && app.inspect) {
      await readOptions();
      renderOptions();
      renderStatus();
    }
    await runPreview();
  } catch (error) {
    disconnected(error);
  } finally {
    app.busy = false;
    $("btnRetryConnection").disabled = false;
    updateActions();
  }
}
document.addEventListener("DOMContentLoaded", () => {
  if (window.location.protocol === "file:") {
    banner("请通过本机服务打开配置台。" + LAUNCHER_HELP);
    return;
  }
  bind();
  return connect();
});
