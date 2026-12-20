const assert = require("node:assert/strict");
const fs = require("node:fs");
const test = require("node:test");
const vm = require("node:vm");
const {execFileSync} = require("node:child_process");

const source = fs.readFileSync("gui/static/app.js", "utf8");
const html = fs.readFileSync("gui/static/index.html", "utf8");
const css = fs.readFileSync("gui/static/styles.css", "utf8");
const writeButtons = ["btnSaveRepo", "btnDeployGame", "btnDeployLaunch", "savePreset"];

// Read the actual release schema and capability matrix, without scanning a
// user's installation, loading personal presets, or starting a server.
const fixture = JSON.parse(execFileSync(process.env.PYTHON || "python", ["-B", "-X", "utf8", "-c", String.raw`
from gui import engine as e, compatibility as c
from unittest.mock import patch
import json
def pair(upstream, entry, neighbor, mismatch=False, nav_error=None, rev=2):
    def identity(file, *, host):
        if file.name == c.LSX_FILE:
            return dict(filename=file.name, kind="lsx", sha256=None)
        kind = (c.required_host(upstream) if not mismatch and file.name == c.HOSTS[c.host_family(upstream)] else "missing") if host else (
            entry if file.name == "dinput8.dll" else neighbor)
        return dict(filename=file.name, kind=kind, sha256=None)
    with patch.object(c, "_identity", side_effect=identity), patch.object(c, "_test5_proxy", return_value=rev), patch.object(c, "navigation_error", return_value=nav_error):
        return e.resolve_compatibility("fixture")
with patch.object(e,"_alpha_source",return_value="fixture"):
    solo=pair(c.ALPHA,c.ALPHA,"missing")
    solo5=pair(c.ALPHA5,c.ALPHA5,"missing")
print(json.dumps(dict(alphaSolo=solo,alpha5=solo5,schema=e.get_schema(), equipment=e.load_equipment_catalog(),
    presets=[e._preset(e.PRESETS / (key + ".json"), key, True) for key in e.BUILTINS],
    external_pack=[e.SIX_CLASS_DEPLOY, "LocalMod1", "LocalMod2", "LocalMod3", "LocalMod4", "LocalMod5"],
    alpha=pair(c.ALPHA,c.ALPHA,"missing"), legacy=pair(c.V03,"proxy",c.V03), native=pair(c.V04,c.TEST4,"missing"),
    test5=pair(c.V04,c.TEST5,"missing"), diy=pair(c.V04,"proxy",c.TEST5), loadout=pair(c.V04,"proxy",c.TEST5,rev=3), priority=pair(c.V04,"proxy",c.TEST5,rev=4), rules5=pair(c.V04,"proxy",c.TEST5,rev=5),
    wrongPack=pair(c.V03,"proxy",c.V03,nav_error="请恢复 navigation.bf1pack（3598 项）"),
    mixed=pair(c.V04,c.TEST4,c.V03), mismatch=pair(c.V04,c.TEST4,"missing",True),
    reverse=pair(c.V03,c.V03,c.TEST4), unknown=pair(c.V03,"unknown","missing"))))
`], {encoding:"utf8"}));

const external = "custom:Touhou-UI";
const profile = {
  key:external, profile:"Touhou-UI", data_path:"ModData/Touhou-UI", custom:true, mods_json_present:true,
  external_six_class:true, ai_elite_ready:true, player_elite_ready:false, ready:true, reason:"",
  mod_details:fixture.external_pack.map((name, i) => ({name, version:"1." + i})),
};
function response(body, status = 200, trace = "") {
  const raw = JSON.stringify(body);
  return {ok:status >= 200 && status < 300, status, headers:{get:() => trace}, text:async () => raw};
}
function deferred() {
  let resolve, reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return {promise, resolve, reject};
}

// Parse the actual shell, including hidden and disabled state. Run all the real
// render functions and event handlers, and reject unknown IDs immediately.
class Element {
  constructor(tag) {
    this.tagName = tag.toUpperCase();
    this.attributes = {};
    this.dataset = {};
    this.children = [];
    this.value = "";
    this.text = "";
    this.className = "";
    this.disabled = this.hidden = this.checked = this.open = false;
    this.classList = {toggle:(name, on) => {
      const names = new Set(this.className.split(/\s+/));
      if (on) names.add(name); else names.delete(name);
      this.className = [...names].join(" ").trim();
    }};
  }
  get childElementCount() { return this.children.length; }
  get textContent() { return this.text + this.children.map(n => n.textContent).join(""); }
  set textContent(text) { this.replaceChildren(); this.text = String(text); }
  get valueAsNumber() { return this.value === "" ? NaN : Number(this.value); }
  get validity() {
    return {valid:this.value === "" ? !this.required :
      this.valueAsNumber >= this.min && this.valueAsNumber <= this.max && (this.step !== "1" || Number.isInteger(this.valueAsNumber))};
  }
  getAttribute(key) { return this.attributes[key]; }
  removeAttribute(key) { delete this.attributes[key]; }
  setAttribute(key, val) { this.attributes[key] = String(val); }
  append(...children) {
    for (const child of children) {
      if (typeof child === "string") { this.text += child; continue; }
      child.parentElement = this;
      this.children.push(child);
    }
  }
  replaceChildren(...children) { this.children = []; this.text = ""; this.append(...children); }
  insertBefore(child, node) {
    const i = this.children.indexOf(node);
    assert.notEqual(i, -1);
    child.parentElement = this;
    this.children.splice(i, 0, child);
  }
  matches(selector) {
    if (selector === "[hidden]") return this.hidden;
    if (selector.startsWith("[data-")) return selector.slice(6, -1) in this.dataset;
    if (selector.startsWith(".")) return this.className.split(" ").includes(selector.slice(1));
    return selector.toUpperCase() === this.tagName;
  }
  closest(selector) { return this.matches(selector) ? this : this.parentElement?.closest(selector); }
  querySelectorAll(selector) {
    const rules = selector.split(/,\s*/);
    const nodes = [];
    function walk(root) {
      for (const child of root.children) {
        if (rules.some(rule => child.matches(rule))) nodes.push(child);
        walk(child);
      }
    }
    walk(this);
    return nodes;
  }
  querySelector(selector) { return this.querySelectorAll(selector)[0]; }
  addEventListener(event, fn) {
    assert.ok(!this["on" + event], "duplicate binding " + event);
    this["on" + event] = fn;
  }
  async dispatch(type, args = {}) {
    if (!this.disabled) await this["on" + type]({target:this, ...args});
  }
  click() { return this.dispatch("click"); }
  focus() { this.focused = true; }
  select() { this.selected = true; }
  scrollIntoView() { this.scrolled = true; }
}
function shell() {
  const document = new Element("document"), ids = new Map();
  const stack = [document];
  for (const token of html.match(/<[^>]*>|[^<]+/g)) {
    if (token.startsWith("<!")) continue;
    if (!token.startsWith("<")) { stack.at(-1).text += token.trim(); continue; }
    if (token.startsWith("</")) {
      const node = stack.pop();
      assert.equal(node.tagName, token.slice(2, -1).toUpperCase());
      continue;
    }
    const tag = token.match(/^<(\w+)/)[1];
    const node = new Element(tag);
    for (const [,key, val] of token.matchAll(/\s+([\w-]+)(?:="([^"]*)")?/g)) {
      if (key === "id") {
        assert.ok(!ids.has(val), "duplicate ID " + val);
        ids.set(val, node);
      }
      if (key.startsWith("data-")) node.dataset[key.slice(5)] = val;
      else node[key === "class" ? "className" : key] = val ?? true;
    }
    const parent = stack.at(-1);
    if (tag === "option" && parent.childElementCount === 0) parent.value = node.value;
    parent.append(node);
    if (!token.endsWith("/>") && !["input","meta","link"].includes(tag)) stack.push(node);
  }
  assert.equal(stack.length, 1);
  document.getElementById = id => { assert.ok(ids.has(id), "unknown ID " + id); return ids.get(id); };
  document.createElement = tag => new Element(tag);
  return document;
}

function page(mode = "legacy", serve = () => undefined, protocol = "http:") {
  const document = shell(), el = document.getElementById;
  const calls = [], timers = [], clipboard = [], schema = structuredClone(fixture.schema);
  const config = structuredClone(schema.default_config);
  config.elite_kits.classes = "Sentry,Flamethrower,AntiTank,Raider,Runner,SentrySMG";
  config.diagnostics.observe_combat = true;
  config.mod_config.match_mode = "Conquest0";
  config.map_list.mode = "Rush0";
  config.mod_config.bots = 21;
  config.operations.InitialTickets = 420;
  const compatibility = mode ? structuredClone(fixture[mode]) : null;
  const context = {compatibility, capabilities:compatibility?.capabilities || {}};
  const state = {...context, config, config_dir:"patches", config_source:mode ? "game" : "repo", game_dir:mode ? "fixture" : null};
  const inspect = {...context, game_dir:state.game_dir, files:{}, upstream:compatibility?.upstream,
    aa_acquisition_m:800, runtime_logs:[], patch_log:{pid:9,elite_deployment:{companion_missing_mask:32}},
    backups:[{id:"b03",upstream:"v0.3",files:["config.txt"],absent:[]},
      {id:"b04",upstream:"v0.4-test4",files:["config.txt"],absent:[]}],
    native_config:config.mod_config, operations:config.operations, native_switches:config.mod_config.bots_switches};
  const profiles = {
    none:{key:"none", ready:true, data_path:"", profile:null, mod_details:[], ai_elite_ready:false, player_elite_ready:false},
    [external]:structuredClone(profile), auto:{key:"auto",ready:true,profile:null,mod_details:[]},
    elite:{key:"elite",ready:false,profile:"Missing",reason:"资源缺失",mod_details:[]},
  };
  const missing = {ready:false,error:"未安装对应组合"};
  const opts = {...context, profile_key:external, profiles, custom_profiles:[external],
    labels:{none:"原游戏资源", [external]:"东方方案",elite:"内置精英"},
    elite_combinations:{ai:missing, player:missing, both:missing}};
  const presets = structuredClone(fixture.presets);
  async function fetch(url, init) {
    const body = init.body && JSON.parse(init.body);
    const call = {url, method:init.method, body};
    calls.push(call);
    const result = await serve(url, body, init, {schema, state, inspect, opts, calls});
    if (result !== undefined) return result;
    switch (url.split("?")[0]) {
      case "/api/schema": return response(schema);
      case "/api/state": case "/api/game-dir/load": return response(state);
      case "/api/presets": return response(body ? {...body, id:"user-test", builtin:false} : {presets});
      case "/api/presets/user-test": return response({deleted:"user-test"});
      case "/api/equipment": return response(fixture.equipment);
      case "/api/names": return response({names:["第一","第二"]});
      case "/api/proxy/status": return response({needs_recompile:false, gcc_available:true});
      case "/api/game-dir/inspect": return response(inspect);
      case "/api/game-dir/vanilla": return response({present:true,identities:[{filename:"dinput8.dll",kind:"v0.4-test4"}]});
      case "/api/launch-options":
        if (body) opts.profile_key = body.profile;
        return response({...opts, profile:profiles[opts.profile_key]});
      case "/api/preview": return response({valid:true, row_count:compatibility?.mode === "native" ? 0 : 116,
        files:{"config.txt":"Count=" + body.config.mod_config.bots, "bf1bot_patches.txt":"DO_NOT_RENDER", "all.json":"DO_NOT_RENDER"}});
      case "/api/save-repo": return response({row_count:116});
      case "/api/deploy-and-launch": case "/api/game-dir/deploy": {
        const cfg = body.config;
        if (compatibility.mode === "native") {
          Object.assign(state.config.operations, cfg.operations);
          Object.assign(state.config.map_list, cfg.map_list);
          const {bots_switches, ...rest} = cfg.mod_config;
          Object.assign(state.config.mod_config.bots_switches, bots_switches);
          Object.assign(state.config.mod_config, rest);
        } else state.config = cfg;
        return response({...context, game_dir:"fixture", backup_id:"backup", written:["config.txt"],
          launched:true, host:compatibility.host, arguments:'-dataPath "ModData/Touhou-UI"'});
      }
      case "/api/app-logs": return response({session_id:"current", counts:{total:1,WARNING:0,ERROR:0}, files:[], events:[{level:"INFO",message:"ok"}]});
      case "/api/app-logs/export": return response({text:"sanitized report",filename:"report.txt"});
      case "/api/logs/verify": return response({pid:7, report:"PASS", metrics:{active_minutes:2,autoboard_confirmed:0,deployment:{choices:0},movement:{stalls:0}}});
      default: throw new Error("unexpected request " + url);
    }
  }
  const runtime = vm.createContext({
    document, fetch, console, AbortController, URLSearchParams, clearTimeout, TextDecoder, Blob, URL,
    setTimeout(fn, ms) {
      if (ms === 350) return setTimeout(fn, 0);
      const timer = setTimeout(fn, ms);
      timers.push(timer);
      timer.unref();
      return timer;
    },
    navigator:{clipboard:{writeText:async value => clipboard.push(value)}},
    window:{location:{protocol}, confirm:() => true, addEventListener() {}},
  });
  const run = code => vm.runInContext(code, runtime);
  run(source);
  const all = selector => document.querySelectorAll(selector);
  const field = (path, index = 0) => {
    const input = all("[data-path]").filter(n => n.dataset.path === path)[index];
    assert.ok(input, "missing field " + path);
    return input;
  };
  async function input(node, value) {
    if (node.type === "checkbox") node.checked = value;
    else node.value = String(value);
    await node.dispatch(node.onchange ? "change" : "input");
  }
  return {el, document, all, field, run, calls, clipboard, input, state, opts, inspect, schema, presets,
    start:async () => {
      await document.dispatch("DOMContentLoaded");
      if (!el("globalBanner").hidden) assert.fail(el("bannerMessages").textContent);
    },
    click:id => el(id).click(), preview:() => run("runPreview()"),
    count:url => calls.filter(c => c.url === url).length,
    body:url => calls.findLast(c => c.url === url).body,
    set:(key,value) => input(field(key),value),
    disabled:value => { for (const id of writeButtons) assert.equal(el(id).disabled, value, id); },
    close:() => timers.forEach(clearTimeout),
  };
}

test("Alpha solo large battle preset keeps higher counts and other profiles", async () => {
  const ui = page("alphaSolo");
  ui.state.solo_config = structuredClone(ui.state.config);
  Object.assign(ui.state.solo_config.mod_config, {bots:63, EngineProcessors:12, PreferFastCores:true});
  await ui.start();
  await ui.all("button").find(b => b.textContent === "按当前人数优化").click();
  assert.equal(ui.run("app.config.mod_config.bots"),63);
  assert.equal(ui.run("app.config.mod_config.EngineProcessors"),0);
  assert.equal(ui.run("app.config.mod_config.PreferFastCores"),false);
  assert.equal(ui.run("app.config.mod_config.SimulationCores"),true);
  const apply = () => ui.all("button").find(b => b.textContent === "应用 128+ 人机设置").click();
  await apply();
  for (const [key,value] of Object.entries({bots:128,EngineProcessors:0,SimulationCores:true,
    PreferFastCores:false,Enable60Hz:false,VaultFail:24,VaultProbe:12,VaultTiming:true})) {
    assert.equal(ui.run('settingValue("mod_config.' + key + '")'),value,key);
  }
  await ui.set("mod_config.bots",180);
  await apply();
  assert.equal(ui.run("app.config.mod_config.bots"),180);
  await ui.click("playHost");
  assert.equal(ui.run("app.config.mod_config.bots"),21);
  assert.equal(ui.run("app.config.mod_config.SimulationCores"),null);
  ui.close();
});

test("Alpha solo damage and aim are live only in the solo draft", async () => {
  const ui = page("alphaSolo");
  ui.state.solo_config = structuredClone(ui.state.config);
  await ui.start();
  await ui.set("mod_config.player_damage_dealt_percent",200);
  await ui.set("mod_config.AimErrorPercent",180);
  ui.run('putSetting("mod_config.AimErrorBoost",true); edit()');
  assert.match(ui.run("applyTime()"),/自动更新/);
  const cfg = ui.run("deploymentConfig().mod_config");
  assert.equal(cfg.player_damage_dealt_percent,200);
  assert.equal(cfg.AimErrorPercent,180);
  assert.equal(cfg.AimErrorBoost,true);
  await ui.click("playHost");
  assert.equal(ui.run("app.config.mod_config.AimErrorBoost"),null);
  assert.equal(ui.run("app.config.mod_config.player_damage_dealt_percent"),null);
  ui.close();
});

test("Alpha with original resources exposes the full solo controls without any Frosty profiles", async () => {
  const ui = page("alphaSolo");
  ui.state.solo_config = structuredClone(ui.state.config);
  Object.assign(ui.state.solo_config.mod_config, {bots:63, EliteBots:true});
  Object.assign(ui.opts, {profile_key:"none", custom_profiles:[], profiles:{none:ui.opts.profiles.none}, elite_combinations:{}});
  await ui.start();
  assert.equal(ui.el("resource").textContent,"原游戏资源");
  assert.equal(ui.el("patchState").textContent,"离线人机优化");
  assert.equal(ui.el("tuningShortcut").hidden,false);
  assert.equal(ui.el("equipment").hidden,false);
  assert.match(ui.el("eliteBrief").textContent,/每队最多 1 人/);
  assert.match(ui.el("profileStatus").textContent,/无需 Frosty/);
  assert.equal(ui.run('settingValue("mod_config.SupportRadius")'),18);
  assert.equal(ui.el("btnDeployLaunch").disabled,false);
  assert.doesNotMatch(ui.el("launchCommand").textContent,/ModData|dataPath/);
  await ui.set("mod_config.bots",0);
  assert.equal(ui.el("eliteWarning").hidden,false);
  ui.close();
});

test("Alpha refuses an incomplete solo package while keeping native hosting available", async () => {
  const ui = page("alpha");
  ui.state.compatibility.solo_problem = "缺少单人组件";
  await ui.start();
  assert.equal(ui.el("patchState").textContent,"单人组件检查失败");
  assert.equal(ui.el("btnDeployLaunch").disabled,true);
  await ui.click("playHost");
  await ui.preview();
  assert.equal(ui.el("btnDeployLaunch").disabled,false);
  ui.close();
});

test("Alpha v0.5 exposes executable controls and submits both simulation drafts independently", async () => {
  const ui = page("alpha5");
  ui.state.solo_config = structuredClone(ui.state.config);
  ui.state.server_config = structuredClone(ui.state.config);
  ui.inspect.server_report = {damage_log:"服务端输出 150%", loadout_log:"服务端拦截绊雷", cavalry_log:"骑兵记录 2"};
  Object.assign(ui.inspect,{damage_log:"单人输出 125%", loadout_log:"单人拦截绊雷", cavalry_log:"骑兵记录 1"});
  await ui.start();
  for (const server of [false,true]) {
    if (server) await ui.click("playServer");
    const mode = server ? "独立服" : "单人";
    assert.match(ui.el("tuningBrief").textContent,new RegExp(mode));
    assert.match(ui.el("tuningBrief").textContent,/F10 换边开/);
    await ui.click("goTeams");
    assert.match(ui.run("app.teamSettings.textContent"),/自由换边.*按 F10/);
    await ui.click("goSight");
    assert.match(ui.run("app.sightSettings.textContent"),/暂停跟枪和开火/);
    ui.run("putSetting('mod_config.smoke_sight',true); putSetting('mod_config.AimErrorBoost',true); putSetting('mod_config.AimErrorPercent',250); edit()");
    assert.match(ui.run("applyTime()"),/当前对局自动更新/);
    assert.match(ui.run("app.sightSettings.textContent"),/210–330 毫秒/);
    assert.match(ui.el("tuningBrief").textContent,/烟雾遮挡开/);
    assert.equal(ui.run("ruleKeys().filter(k => !app.labels.has('mod_config.'+k)).join(',')"),"");
    assert.equal(ui.run("oldTuningKeys().length"),0);
    assert.equal(ui.run("Object.keys(app.schema.mod_config).filter(k => !['bots_switches'].includes(k) && supported('mod_config.'+k) && !app.labels.has('mod_config.'+k)).join(',')"),"");
    for (const key of ["HealBelow","VaultTiming","OpsCrowding","aa_acquisition_m","use_frequency_pct","fixed_aa_pause_ticks"]) {
      assert.equal(ui.run("app.labels.has('mod_config."+key+"')"),false,key);
    }
    await ui.click("goTuning");
    assert.equal(ui.run("app.tab"),"combat");
    await ui.click("goDamage");
    assert.equal(ui.run("app.tab"),"rules");
    await ui.click("goLoadout");
    const trip = ui.el("quickRules").children.find(n=>n.dataset.rule==="trip");
    assert.equal(trip.getAttribute("aria-pressed"),"false");
    await trip.click();
    await ui.set("mod_config.player_damage_dealt_percent",server ? 150 : 125);
    await ui.set("mod_config.ElitePerTeam",server ? 4 : 2);
    await ui.set("mod_config.CavalryFocusLimit",server ? 2 : 1);
    await ui.set("mod_config.RespawnSeconds",7.5);
    await ui.all("button").find(b => b.textContent==="按当前人数优化").click();
    await ui.preview();
    const body = ui.body("/api/preview");
    assert.equal(body[server ? "alpha_server" : "alpha_solo"],true);
    const mod = body.config.mod_config;
    assert.equal(mod.banned_gadgets,"U_TripWireBomb,U_TripWireGas,U_TripWireBurn");
    assert.equal(mod.smoke_sight,true);
    assert.equal(mod.AimErrorBoost,true);
    assert.equal(mod.AimErrorPercent,250);
    assert.equal(mod.player_damage_dealt_percent,server ? 150 : 125);
    assert.equal(mod.ElitePerTeam,server ? 4 : 2);
    assert.equal(mod.CavalryFocusLimit,server ? 2 : 1);
    assert.equal(mod.RespawnSeconds,7.5);
    assert.equal(mod.VaultTiming,undefined);
    assert.equal(mod.VaultProbe,undefined);
    await ui.click("loadoutRefresh");
    const report = server ? ui.inspect.server_report : ui.inspect;
    assert.equal(ui.el("loadoutStatus").textContent,report.loadout_log);
    assert.equal(ui.run("app.cavalryResult.textContent"),report.cavalry_log);
    assert.ok(ui.el("ruleSettings").textContent.includes(report.damage_log));
    assert.equal(ui.run("writesGameplay()"),true);
  }
  await ui.click("playSolo");
  assert.equal(ui.run("get('mod_config.player_damage_dealt_percent')"),125);
  ui.run("applyPreset(app.presets.find(p=>p.id==='stock_gameplay'))");
  assert.equal(ui.run("get('mod_config.VaultTiming')"),null);
  ui.close();
});

test("Alpha v0.5 player deployment stays independent from bots and remote servers", async () => {
  const ui = page("alpha5", url => {
    if (url === "/api/game/join") return response({launched:true});
  });
  ui.state.solo_config = structuredClone(ui.state.config);
  ui.state.server_config = structuredClone(ui.state.config);
  Object.assign(ui.state.solo_config.mod_config, {bots:0, EliteBots:false, ElitePlayers:true});
  Object.assign(ui.state.server_config.mod_config, {bots:64, EliteBots:true, ElitePlayers:false});
  await ui.start();
  for (const server of [false,true]) {
    if (server) await ui.click("playServer");
    await ui.click("goLoadout");
    assert.equal(ui.el("playerEliteHint").hidden,false);
    assert.equal(ui.el("eliteLimits").hidden,!server);
    assert.equal(ui.run("settingValue('mod_config.ElitePlayers')"),!server);
    const text = "玩家精英兵 · " + (server ? "开启" : "关闭");
    await ui.all("button").find(b => b.getAttribute("aria-label") === text).click();
    assert.match(ui.run("applyTime()"),/下次启动/);
    await ui.preview();
    const config = ui.body("/api/preview").config.mod_config;
    assert.equal(config.ElitePlayers,server);
    assert.equal(ui.run("settingValue('mod_config.EliteBots')"),server);
  }
  await ui.click("playJoin");
  assert.equal(ui.el("joinEliteOption").hidden,false);
  await ui.input(ui.el("friendAddress"),"192.168.1.2");
  ui.el("joinElitePlayers").checked = true;
  await ui.click("btnDeployLaunch");
  assert.equal(ui.body("/api/game/join").player_elites,true);
  await ui.input(ui.el("friendAddress"),"192.168.1.3");
  assert.equal(ui.el("joinElitePlayers").checked,false);
  await ui.click("playSolo");
  assert.equal(ui.run("settingValue('mod_config.ElitePlayers')"),false);
  ui.close();
});

test("Alpha v0.5 separates solo, native hosting and headless startup", async () => {
  const ui = page("alpha5", (url, body) => {
    if (url === "/api/game/server-controls") return response({pid:42, players:[{slot:9,team:1,ticket:16,actions:[1]}]});
    if (url === "/api/game/join-local") return response({launched:true});
  });
  ui.state.solo_config = structuredClone(ui.state.config);
  ui.state.server_config = structuredClone(ui.state.config);
  Object.assign(ui.state.server_config.mod_config, {bots:87, EliteBots:true, HorseAimPercent:74, EngineProcessors:12});
  ui.state.solo_config.mod_config.bots=63;
  await ui.start();
  assert.equal(ui.el("upstream").textContent, "v0.5 Alpha");
  assert.equal(ui.el("playServer").hidden, false);
  assert.equal(ui.el("equipment").hidden, false);
  await ui.click("playHost");
  await ui.preview();
  assert.equal(ui.el("dedicatedHint").hidden, false);
  assert.match(ui.el("launchCommand").textContent, /BF1BOT_Alpha_Client/);
  assert.equal(ui.run('supported("mod_config.UseDedicatedServer")'), true);
  await ui.click("playServer");
  assert.equal(ui.el("serverGuide").hidden, false);
  await ui.preview();
  assert.match(ui.el("launchCommand").textContent, /BF1BOT_Alpha_Server.*-server.*-Thread.ProcessorCount 12/);
  assert.equal(ui.el("equipment").hidden, false);
  assert.equal(ui.run('get("mod_config.bots")'),87);
  assert.equal(ui.run('supported("mod_config.HorseAimPercent")'),true);
  assert.equal(ui.body("/api/preview").alpha_server,true);
  await ui.click("refreshServerPlayers");
  assert.equal(ui.el("serverRequests").hidden,false);
  await ui.click("submitServerRequest");
  assert.deepEqual(ui.body("/api/game/server-controls"),{game_dir:"fixture",pid:42,slot:9,ticket:16,action:1});
  await ui.click("joinLocalServer");
  assert.equal(ui.count("/api/game/join-local"),1);
  await ui.click("serverNative");
  await ui.preview();
  assert.equal(ui.el("equipment").hidden, true);
  assert.doesNotMatch(ui.el("launchCommand").textContent,/BF1BOT_Alpha_Server/);
  await ui.click("btnDeployLaunch");
  assert.equal(ui.body("/api/deploy-and-launch").alpha_server,false);
  await ui.click("serverTuned");
  await ui.preview();
  assert.equal(ui.run('get("mod_config.bots")'),87);
  await ui.click("btnDeployLaunch");
  const server = ui.body("/api/deploy-and-launch");
  assert.equal(server.headless, true);
  assert.equal(server.alpha_server, true);
  assert.ok(!server.alpha_solo);
  await ui.click("playSolo");
  await ui.preview();
  assert.doesNotMatch(ui.el("launchCommand").textContent, /-server/);
  assert.equal(ui.run('supported("mod_config.UseDedicatedServer")'), false);
  ui.close();
});

test("Alpha solo keeps a private draft, deployment and launch parameters", async () => {
  const ui = page("alphaSolo");
  ui.state.compatibility.game_build = "5142699";
  ui.state.solo_config = structuredClone(ui.state.config);
  Object.assign(ui.state.solo_config.mod_config, {bots:63, EliteBots:true, ElitePerTeam:7, TeamPriority:true,
    SeatPriority:true, banned_weapons:"BrowningM1917", RespawnEnabled:true, RespawnSeconds:5});
  await ui.start();
  assert.equal(ui.el("equipment").hidden,false);
  assert.match(ui.el("platformBuild").textContent,/5142699.*5161504/);
  assert.match(ui.el("launchCommand").textContent,/BF1BOT_Alpha_Solo.*RespawnTimeScale/);
  assert.match(ui.el("eliteBrief").textContent,/7 人/);
  await ui.set("mod_config.bots",55);
  await ui.click("playHost");
  await ui.preview();
  assert.equal(ui.el("equipment").hidden,true);
  assert.equal(ui.run("app.config.mod_config.bots"),21);
  assert.doesNotMatch(ui.el("launchCommand").textContent,/RespawnTimeScale|BF1BOT_Alpha_Solo/);
  await ui.click("btnDeployLaunch");
  const host=ui.body("/api/deploy-and-launch");
  assert.ok(!host.alpha_solo && !host.config.mod_config.EliteBots);
  await ui.click("playJoin");
  assert.equal(ui.el("btnDeployGame").disabled,true);
  await ui.click("playSolo");
  await ui.preview();
  assert.equal(ui.run("app.config.mod_config.bots"),55);
  assert.equal(ui.el("equipment").hidden,false);
  await ui.click("btnDeployLaunch");
  const solo=ui.body("/api/deploy-and-launch");
  assert.equal(solo.alpha_solo,true);
  assert.equal(solo.config.mod_config.bots,55);
  assert.equal(ui.count("/api/game/join"),0);
  ui.close();
});

test("Alpha friends mode keeps join separate from deployment and clears the launch target for solo", async () => {
  const ui = page("alpha", url => {
    if (url === "/api/game/local-addresses") return response({addresses:["10.1.2.3:25200"]});
    if (url === "/api/game/join") return response({launched:true});
  });
  await ui.start();
  assert.equal(ui.el("friendCard").hidden, false);
  assert.equal(ui.el("joinGuide").hidden, true);
  assert.equal(ui.count("/api/game/local-addresses"), 0);
  await ui.click("playHost");
  await ui.click("listAddresses");
  await ui.click("copyAddress");
  assert.equal(ui.clipboard.at(-1),"10.1.2.3:25200");
  assert.equal(ui.el("launchLabel").textContent, "部署并启动房主端");
  await ui.click("playJoin");
  assert.equal(ui.el("joinEliteOption").hidden, true);
  assert.equal(ui.el("btnDeployLaunch").disabled,true);
  await ui.input(ui.el("friendAddress"), "192.168.1.2:65536");
  assert.equal(ui.el("btnDeployLaunch").disabled,true);
  await ui.input(ui.el("friendAddress"), "192.168.1.2");
  assert.match(ui.el("launchCommand").textContent, /-Client.ServerIp 192.168.1.2:25200/);
  await ui.click("btnDeployLaunch");
  assert.equal(ui.count("/api/game/join"),1);
  assert.deepEqual(ui.body("/api/game/join"), {game_dir:"fixture", profile:external, address:"192.168.1.2:25200"});
  assert.equal(ui.count("/api/deploy-and-launch") + ui.count("/api/game-dir/deploy"),0);
  await ui.click("playSolo");
  assert.doesNotMatch(ui.el("launchCommand").textContent, /ServerIp/);
  assert.equal(ui.el("launchLabel").textContent, "一键部署并启动");
  const test5 = page("test5");
  await test5.start();
  assert.equal(test5.el("friendCard").hidden,true);
});

test("four tabs use the real shell, all ID references resolve and only local assets are used", async () => {
  const ui = page();
  await ui.start();
  assert.deepEqual(ui.all("[data-tab]").map(n => n.dataset.tab), ["quick","combat","rules","advanced"]);
  assert.deepEqual(ui.all("section").map(n => n.id), ["tab-quick","tab-combat","tab-rules","tab-advanced"]);
  for (const [, id] of source.matchAll(/(?:\$|message)\("(\w+)"/g)) ui.el(id);
  for (const [, id] of html.matchAll(/(?:aria-controls|for)="([^"]+)"/g)) ui.el(id);
  for (const [, id] of html.matchAll(/id="(\w+)"/g)) assert.ok(source.includes('"' + id + '"') || css.includes("#" + id), id);
  assert.doesNotMatch(source + css + html, /cave|diffDetail|0x227|sidebarCave|XPPerRank|MaxRank|Progression|BF1OFFLINE\.exe|btnDeployConquest|btnLaunchGame|\/api\/game\/launch|\/api\/conquest-target/i);
  assert.doesNotMatch(html + css, /(?:src|href)=["']https?:|@import|url\(["']?https?:/i);
  assert.equal(ui.el("previewFile").children.length, 1);
  assert.doesNotMatch(ui.el("mainContent").textContent, /DO_NOT_RENDER|预留扩展/);
  for (const nav of ui.all("[data-tab]")) {
    await nav.click();
    assert.equal(ui.all("section").filter(n => !n.hidden)[0].id, "tab-" + nav.dataset.tab);
  }
  for (const [q, tab] of [["刺刀冲锋","quick"],["sample_seconds","combat"],["返票","rules"],["性能","advanced"]]) {
    await ui.input(ui.el("settingsSearch"),q);
    const hit = ui.el("searchResults").querySelector("button");
    assert.ok(hit,q);
    await hit.click();
    assert.equal(ui.run("app.tab"), tab);
    if (q === "sample_seconds") assert.equal(ui.field("modules.stuck_recovery.sample_seconds").closest("details").open, true);
  }
  await ui.input(ui.el("settingsSearch"),"abc_no_match");
  assert.match(ui.el("searchResults").textContent,/无匹配/);
  await ui.el("settingsSearch").dispatch("keydown",{key:"Escape"});
  assert.equal(ui.el("searchResults").hidden, true);
});

test("Stage 2A identity, mixed directions, mismatched hosts and no-install state gate real controls", async () => {
  for (const mode of ["native","mixed","legacy","mismatch","reverse","unknown",null]) {
    const ui = page(mode);
    await ui.start();
    const native = mode === "native" || mode === "mixed";
    const paired = native || mode === "legacy";
    assert.equal(ui.el("btnDeployLaunch").disabled, !paired, String(mode));
    assert.equal(ui.el("btnDeployGame").disabled, !paired);
    assert.equal(ui.el("patchLight").dataset.tone, native ? "warn" : paired ? "good" : mode ? "bad" : "off");
    assert.equal(ui.el("tickets").hidden, !paired);
    assert.equal(ui.el("scenarios").children.length, paired ? native ? 3 : 4 : 0);
    assert.equal(ui.el("quickRules").children.length, mode === "legacy" ? 5 : 0);
    if (native) {
      assert.match(ui.el("host").textContent,/bf1_no_drm/);
      assert.match(ui.el("patchState").textContent,/待适配/);
      assert.match(ui.el("combatReason").textContent,/未验证/);
      assert.ok(ui.all("[data-path]").every(n => /^(mod_config\.(match_mode|bots|bots_switches\.BayonetCharge)|map_list\.mode|operations\.\w+)$/.test(n.dataset.path)));
      assert.equal(ui.el("eliteClasses").querySelectorAll("input").length,0);
      assert.match(ui.el("eliteBrief").textContent,/资源已识别.*未启用/);
      assert.equal(ui.el("presetSelect").children.length,0);
    }
    if (mode === "mixed") assert.match(ui.el("compatMessage").textContent,/以 v0\.4 运行.*两份.*保留/);
    if (mode === "reverse") assert.doesNotMatch(ui.el("compatMessage").textContent,/以 v0\.4 运行/);
    if (mode === "legacy") {
      assert.match(ui.el("host").textContent,/BF1OFFLINE/);
      assert.equal(ui.el("advancedSettings").querySelectorAll("[data-path]").filter(n => n.dataset.path.includes("bots_switches")).length,19);
      assert.equal(ui.el("vanillaStatus").textContent.includes("v0.4 测试4"),true);
      assert.deepEqual(ui.el("backupsList").querySelectorAll("button").map(n => n.disabled),[false,true]);
    }
  }
  const ui = page();
  for (const key of ["conquest","vehicle_claims","BayonetCharge","deploy_and_launch"]) ui.state.capabilities[key] = {available:false,reason:"测试能力关闭"};
  await ui.start();
  assert.ok(!ui.all("[data-path]").some(n => /conquest|vehicle_claims|BayonetCharge/.test(n.dataset.path)));
  assert.deepEqual(ui.all("[data-rule]").map(n => n.dataset.rule), ["trip","mortar"]);
  assert.equal(ui.el("btnDeployLaunch").disabled,true);
  assert.match(ui.el("actionHint").textContent,/测试能力关闭/);
});

test("wrong menu catalog and stale proxy stop deployment and explain recovery on the home page", async () => {
  for (const mode of ["wrongPack","legacy"]) {
    const ui = page(mode);
    if (mode === "legacy") ui.inspect.proxy_source_error = "请运行 proxy/build.ps1 重新编译";
    await ui.start();
    assert.equal(ui.el("patchLight").dataset.tone,"bad");
    assert.equal(ui.el("btnDeployGame").disabled,true);
    assert.equal(ui.el("btnDeployLaunch").disabled,true);
    assert.match(ui.el("compatMessage").textContent,mode === "legacy" ? /build\.ps1/ : /navigation\.bf1pack.*3598/);
    if (mode === "legacy") {
      assert.equal(ui.el("btnSaveRepo").disabled,false);
      ui.inspect.proxy_source_error = null;
      await ui.run("scan('fixture')");
      assert.equal(ui.el("btnDeployLaunch").disabled,false);
    }
    ui.close();
  }
});

test("resource validation, immutable class bits, automatic memory, failed profile and unsupported player menu", async () => {
  const ui = page();
  ui.schema.elite_masks = Object.fromEntries(Object.entries(ui.schema.elite_masks).reverse());
  await ui.start();
  assert.match(ui.el("resource").textContent,/六职业扩展/);
  assert.match(ui.el("resourceInfo").textContent,/6 \/ 6/);
  assert.deepEqual(ui.el("modDetails").children.map(n => n.textContent), profile.mod_details.map(m => m.name + " · " + m.version));
  assert.equal(ui.el("launchCommand").textContent, 'BF1OFFLINE.exe -dataPath "ModData/Touhou-UI"');
  assert.match(ui.el("eliteSides").textContent,/此方案不含玩家精英菜单/);
  assert.match(ui.el("patchLog").textContent,/缺少精英资源 冲锋枪哨兵/);
  assert.equal(ui.el("eliteSides").querySelectorAll("input").length, 1);
  const boxes = ui.el("eliteClasses").querySelectorAll("input");
  assert.equal(boxes.length,6);
  assert.ok(boxes.every(n => n.checked));
  assert.equal(ui.run("eliteMask(app.config.elite_kits.classes)"),0x3f);
  await ui.input(boxes.find(n => n.value === "SentrySMG"), false);
  assert.equal(ui.run("eliteMask(app.config.elite_kits.classes)"),0x1f);
  await ui.input(boxes[1], true);
  assert.equal(ui.run("eliteMask(app.config.elite_kits.classes)"),0x3f);
  assert.equal(ui.el("dirtyIndicator").hidden,true);
  await ui.input(ui.el("eliteSides").querySelector("input"),true);
  assert.equal(ui.el("selLaunchProfile").value,external);
  assert.equal(ui.count("/api/launch-options"),1);
  await ui.preview();
  await ui.input(ui.el("selLaunchProfile"),"none");
  assert.deepEqual(ui.body("/api/launch-options"),{profile:"none"});
  assert.equal(ui.el("btnDeployLaunch").disabled,true);
  await ui.input(ui.el("eliteSides").querySelector("input"),false);
  await ui.preview();
  assert.equal(ui.el("btnDeployLaunch").disabled,false);
  await ui.input(ui.el("selLaunchProfile"),"elite");
  assert.match(ui.el("profileWarning").textContent,/资源缺失/);
  assert.equal(ui.el("btnDeployLaunch").disabled,true);
  ui.opts.profiles[external].data_path = ".bf1bot-profile-alias";
  await ui.input(ui.el("selLaunchProfile"),external);
  assert.deepEqual(ui.body("/api/launch-options"),{profile:external});
  assert.match(ui.el("launchCommand").textContent,/\.bf1bot-profile-alias/);
  await ui.set("respawn.enabled",true);
  await ui.set("respawn.seconds",30);
  assert.match(ui.el("launchCommand").textContent,/SoldierRespawnTimeScale 2 -SyncedGame.ManDownTimeModifier 1/);
  await ui.set("respawn.apply_to_bots",false);
  assert.doesNotMatch(ui.el("launchCommand").textContent,/RespawnTimeScale/);
  ui.close();
});

test("test 5 loadout is independent of Frosty and deploys sparse lists", async () => {
  const ui = page("loadout");
  await ui.start();
  assert.equal(ui.el("eliteCard").hidden,false);
  assert.equal(ui.el("equipment").hidden,false);
  assert.equal(ui.run("dirty()"),false);
  const on = ui.all("button").find(b => b.getAttribute("aria-label") === "人机精英兵 · 开启");
  await on.click();
  await ui.set("mod_config.ElitePerTeam",2);
  ui.run('setBans("banned_gadgets",["Mortar"])');
  ui.run('setBans("banned_weapons",["RemingtonM10"])');
  const payload = JSON.parse(ui.run("JSON.stringify(deploymentConfig())"));
  assert.deepEqual(payload.mod_config,{bots_switches:{}, EliteBots:true,ElitePerTeam:2,
    banned_gadgets:"Mortar", banned_weapons:"RemingtonM10"});
  assert.equal(ui.run("applyTime()"),"部署后人机下次配装生效");
  assert.equal(ui.run("requestedElites().ai"),false);
});

test("test 5 offline rules write changed values only", async () => {
  const ui=page("rules5");
  await ui.start();
  assert.equal(ui.el("quickRules").children.length,5);
  ui.inspect.loadout_log="最近采样在场 · 队伍 1 有 3 人";
  ui.inspect.priority_log="已确认换边至队伍 2";
  await ui.el("loadoutRefresh").click();
  assert.equal(ui.el("loadoutStatus").textContent,ui.inspect.loadout_log);
  assert.equal(ui.run("app.priorityResult.textContent"),ui.inspect.priority_log);
  assert.equal(ui.run("dirty()"),false);
  await ui.set("mod_config.class_weight_medic","78");
  await ui.set("mod_config.heavy_tank","32");
  await ui.set("mod_config.RespawnSeconds","7.5");
  await ui.el("quickRules").children.find(n=>n.dataset.rule==="aa").click();
  const payload=JSON.parse(ui.run("JSON.stringify(deploymentConfig())"));
  assert.deepEqual(payload.mod_config, {bots_switches:{},class_weight_medic:78,heavy_tank:32,RespawnSeconds:7.5,stationary_aa:0});
  await ui.set("mod_config.soldier_damage_percent", "150");
  await ui.set("mod_config.player_damage_taken_percent", "50");
  await ui.set("mod_config.bot_extra_seconds", "10");
  assert.equal(ui.all("b").some(b => b.textContent==="75%"),true);
  assert.equal(ui.run("previewCommand({}).includes('RespawnTimeScale')"),false);
  ui.run("app.config.mod_config.RespawnEnabled=true");
  assert.match(ui.run("previewCommand({})"), /RespawnTimeScale 0\.5 /);
  ui.run("app.inspect={legacy_rules:{heavy_tank:60, landship:50, prefer_smoke_grenade:85}};buildControls()");
  await ui.all("button").find(b => b.textContent==="导入旧版设置（2 项）").click();
  assert.equal(ui.run("settingValue('mod_config.heavy_tank')"),32);
  assert.equal(ui.run("settingValue('mod_config.landship')"),50);
  assert.equal(ui.run("settingValue('mod_config.prefer_smoke_grenade')"),85);
  ui.run("applyPreset(app.presets.find(p=>p.id==='intense_battlefield'))");
  assert.equal(ui.run("settingValue('mod_config.smoke_sight')"),true);
  assert.equal(ui.run("settingValue('mod_config.prefer_smoke_grenade')"),85);
  assert.equal(ui.run("ruleKeys().filter(k => !app.labels.has('mod_config.'+k)).join(',')"),"");
});

test("test 5 player priority switches and automatic squads deploy independently", async () => {
  const ui = page("priority");
  await ui.start();
  const btn = label => ui.all("button").find(b => b.getAttribute("aria-label") === label);
  for (const label of ["满员换边","人机让座与补位","随机人机名"]) {
    assert.equal(btn(label+" · 开启").getAttribute("aria-pressed"),"true");
  }
  assert.equal(ui.el("names").hidden,false);
  assert.equal(ui.el("presetSelect").children.length,6);
  assert.equal(ui.el("quickRules").children.length,4);
  const foot = ui.el("quickRules").children.find(n => n.dataset.rule==="foot");
  await foot.click();
  assert.equal(ui.run("app.config.mod_config.bots_switches.VehicleDrive"), false);
  await foot.click();
  ui.run("editNames('Echo\\nDelta\\necho')");
  await ui.set("mod_config.Squad", "1");
  await btn("人机让座与补位 · 关闭").click();
  const payload = JSON.parse(ui.run("JSON.stringify(deploymentConfig())"));
  assert.deepEqual(payload.mod_config, {bots_switches:{}, Squad:1, SeatPriority:false});
  assert.deepEqual(payload.bot_names, ["Echo","Delta"]);
  await ui.all("button").find(b => b.textContent==="恢复自动分队").click();
  assert.equal(ui.run("settingValue('mod_config.Squad')"),0);
});

test("test 5 DIY exposes defaults without writing them and supports undo, groups and real time", async () => {
  const ui = page("diy");
  await ui.start();
  await ui.click("goTuning");
  const btn = label => ui.all("button").find(b => b.getAttribute("aria-label") === label);
  assert.equal(ui.run("app.tab"),"combat");
  assert.equal(ui.el("eliteCard").hidden,true);
  assert.equal(ui.all(".tune-number").length,23);
  assert.equal(ui.field("mod_config.SupportRadius").value,"18");
  assert.equal(ui.run("dirty()"),false);
  assert.equal(btn("医疗与补弹 · 使用优化").getAttribute("aria-pressed"),"true");
  await ui.set("mod_config.SupportRadius",23.5);
  await btn("医疗与补弹 · MSK 原版").click();
  assert.equal(ui.field("mod_config.SupportRadius").disabled,true);
  await btn("医疗与补弹 · 使用优化").click();
  await btn("撤销寻找队友的半径").click();
  assert.equal(ui.run("dirty()"),false);
  await ui.set("mod_config.SupportCooldown",360);
  await btn("服务器刷新率 · 60 Hz").click();
  assert.match(ui.el("combatSettings").textContent,/约 6 秒/);
  await ui.preview();
  await ui.click("btnDeployGame");
  const mod = ui.body("/api/game-dir/deploy").config.mod_config;
  assert.deepEqual(Object.keys(mod).sort(), ["Enable60Hz","SupportCooldown","bots_switches"]);
  assert.equal(mod.SupportCooldown,360);
  ui.close();
});

test("test 5 exposes native AI settings, filters presets and deploys sparse game keys", async () => {
  const ui = page("test5");
  await ui.start();
  assert.equal(ui.el("upstream").textContent, "v0.4 测试5");
  assert.equal(ui.el("host").textContent, "bf1_no_drm.exe");
  assert.match(ui.el("patchInfo").textContent, /未启用/);
  assert.equal(ui.el("patchLog").textContent, "");
  assert.equal(ui.all("[data-path]").filter(n => n.dataset.path.startsWith("mod_config.bots_switches.")).length,20);
  assert.equal(ui.field("mod_config.Squad").type, "number");
  assert.equal(ui.el("presetSelect").children.length,4);
  assert.equal(ui.el("networkHint").hidden, false);
  await ui.el("scenarios").children.at(-1).children[2].click();
  assert.equal(ui.field("mod_config.bots_switches.VehicleDrive").value,"false");
  assert.equal(ui.field("mod_config.bots_switches.Mortars").value,"false");
  assert.equal(ui.run("app.config.mod_config.AimErrorPercent"),120);
  await ui.set("mod_config.MaxVehicleCrewPerTeam", 7);
  assert.equal(ui.el("scenarios").children.at(-1).children[2].getAttribute("aria-pressed"), "false");
  await ui.set("mod_config.UnlockAll", "false");
  await ui.set("mod_config.Enable60Hz", "true");
  await ui.preview();
  assert.match(ui.el("changeList").textContent, /60 Hz/);
  assert.match(ui.el("changeList").textContent, /按等级解锁/);
  await ui.click("btnDeployGame");
  const body = ui.body("/api/game-dir/deploy");
  assert.equal(body.copy_proxy_dll, false);
  assert.equal(body.write_mod_config,true);
  assert.equal(body.config.mod_config.UnlockAll,false);
  assert.equal(body.config.mod_config.Enable60Hz,true);
  assert.equal(body.config.mod_config.MaxVehicleCrewPerTeam,7);
  assert.equal(body.config.mod_config.bots_switches.VehicleDrive,false);
  assert.equal(body.config.mod_config.bots,undefined);
  assert.deepEqual(body.config.operations,{});
  assert.equal(body.config.rules,undefined);
  ui.close();
});

test("native match, rotation, bayonet, six ticket controls and sparse deploy preserve dormant values", async () => {
  const ui = page("native");
  await ui.start();
  assert.equal(ui.field("map_list.mode").value,"Rush0");
  await ui.set("mod_config.match_mode","Breakthrough0");
  assert.equal(ui.field("map_list.mode").value,"Rush0");
  assert.equal(ui.el("goTickets").hidden,false);
  await ui.click("goTickets");
  assert.equal(ui.run("app.tab"),"rules");
  await ui.set("map_list.mode","Frontlines0");
  await ui.set("mod_config.bots",0);
  await ui.set("mod_config.bots_switches.BayonetCharge", "false");
  const modes = ui.all("[data-ticket]");
  assert.equal(modes.length,6);
  for (const mode of modes) {
    const path = "operations." + mode.dataset.ticket;
    await ui.input(mode, "custom");
    assert.equal(ui.field(path).disabled,false);
    await ui.set(path, 250);
    await ui.input(mode, "stock");
    assert.equal(ui.run("get('" + path + "')"),-1);
    await ui.input(mode,"custom");
    assert.equal(Number(ui.field(path).value),250);
  }
  await ui.set("operations.InitialTickets",0);
  await ui.preview();
  ui.disabled(true);
  await ui.click("resetTickets");
  assert.ok(modes.every(m => m.value === "stock"));
  await ui.input(modes[5],"custom");
  await ui.set("operations.RetreatKillTickets",0);
  await ui.preview();
  assert.match(ui.el("changeList").textContent,/第一营初始兵力.*原版值/);
  await ui.click("btnSaveRepo");
  assert.equal(ui.count("/api/save-repo"),0);
  assert.ok(ui.body("/api/presets").config.elite_kits.classes.includes("SentrySMG"));
  assert.equal(ui.el("dirtyIndicator").hidden,false);
  await ui.click("btnDeployGame");
  const body = ui.body("/api/game-dir/deploy");
  assert.deepEqual(body.config, {mod_config:{match_mode:"Breakthrough0", bots:0, bots_switches:{BayonetCharge:false}},
    map_list:{mode:"Frontlines0"},operations:{InitialTickets:-1,RetreatKillTickets:0}});
  assert.equal(body.write_mod_config,true);
  assert.equal(body.copy_proxy_dll,false);
  assert.ok(ui.run("app.config.elite_kits.classes.includes('SentrySMG')"));
  assert.equal(ui.el("dirtyIndicator").hidden,true);
});

test("one atomic operation, launch failure never retries or starts separately, success names host and arguments", async () => {
  for (const failed of [true,false]) {
    const gate = deferred();
    const ui = page("mixed",url => url === "/api/deploy-and-launch" ? gate.promise : undefined);
    await ui.start();
    await ui.set("mod_config.bots",65);
    await ui.preview();
    const running = ui.click("btnDeployLaunch");
    ui.disabled(true);
    await ui.click("btnDeployGame");
    await ui.click("btnDeployLaunch");
    assert.equal(ui.count("/api/deploy-and-launch"),1);
    const body = ui.body("/api/deploy-and-launch");
    assert.equal(body.profile,external);
    assert.equal(body.game_dir,"fixture");
    assert.equal(body.config.mod_config.bots,65);
    if (failed) gate.resolve(response({error:"部署失败"},400,"req_failure"));
    else gate.resolve(response({game_dir:"fixture",backup_id:"b",host:"bf1_no_drm.exe",launched:true,arguments:'-dataPath "ModData/Touhou-UI"'}));
    await running;
    assert.match(ui.el("toast").textContent,failed ? /部署失败.*req_failure/ : /bf1_no_drm\.exe -dataPath "ModData\/Touhou-UI"/);
    assert.equal(ui.el("dirtyIndicator").hidden,!failed);
    assert.equal(ui.count("/api/game/launch") + ui.count("/api/game-dir/deploy"),0);
  }
});

test("v0.3 score mirrors, sparse native choices, last infantry class, damage, stock mode and invalid input", async () => {
  const ui = page();
  await ui.start();
  assert.equal(ui.field("conquest.target_score").parentElement.hidden,false);
  await ui.set("mod_config.match_mode","Rush0");
  assert.equal(ui.field("conquest.target_score").parentElement.hidden,true);
  await ui.set("mod_config.match_mode","Conquest0");
  assert.equal(ui.el("dirtyIndicator").hidden,true);
  await ui.set("conquest.target_score",1753);
  assert.equal(Number(ui.field("conquest.target_score",1).value),1753);
  await ui.set("mod_config.bots",4.5);
  await ui.preview();
  ui.disabled(true);
  await ui.set("mod_config.bots",21);
  assert.equal(ui.run("writesGameplay()"),false);
  for (const [key, value] of [["AimErrorPercent",200],["MaxVehicleCrewPerTeam",7],["UnlockAll","false"],["bots_switches.Support","false"]]) {
    await ui.set("mod_config." + key, value);
    assert.equal(ui.run("writesGameplay()"),true);
    await ui.set("mod_config." + key, "");
    assert.equal(ui.run("writesGameplay()"),false);
  }
  for (const key of ["assault","medic","support","scout"]) await ui.set("rules.class_weight_" + key,0);
  assert.equal(ui.run("classWeight(app.config.rules, 'scout')"),25);
  assert.equal(ui.run("app.config.rules.ban_assault"),true);
  await ui.set("rules.class_weight_assault",75);
  assert.equal(ui.run("app.config.rules.ban_assault"),false);
  for (const [key,value] of [["soldier_damage",175],["player_damage_dealt",240],["player_damage_taken",25],["ai_damage",120]]) {
    await ui.set("rules." + key + "_percent",value);
  }
  const damage = () => ui.el("ruleSettings").querySelector(".damage").textContent.match(/[\d.]+%/g);
  assert.deepEqual(damage(),["420%","43.75%","210%"]);
  await ui.set("rules.upstream_only",true);
  assert.deepEqual(damage(),["100%","100%","100%"]);
  assert.equal(ui.el("patchLight").dataset.tone,"off");
  await ui.click("exitStock");
  await ui.set("mod_config.bots",42);
  await ui.preview();
  await ui.click("btnSaveRepo");
  assert.equal(ui.el("dirtyIndicator").hidden,false);
  await ui.click("btnDeployGame");
  const {config,write_mod_config} = ui.body("/api/game-dir/deploy");
  assert.equal(config.conquest.target_score,1753);
  assert.equal(write_mod_config,true);
  assert.equal(config.diagnostics.observe_combat,true);
  assert.match(config.elite_kits.classes,/SentrySMG/);
  assert.equal(ui.count("/api/conquest-target"),0);
});

test("all 22 claims, 20 old switches, module details and reversible quick rules cooperate with equipment bans", async () => {
  const ui = page();
  ui.state.config.rules.banned_gadgets = "U_Dynamite,U_TripWireGas";
  await ui.start();
  const groups = ui.all("[data-group]");
  assert.deepEqual(groups.map(n => n.parentElement.querySelectorAll("input").length),[10,5,4,3]);
  assert.equal(groups[0].value,"custom");
  await ui.input(groups[0],"0");
  assert.equal(ui.run("app.config.vehicle_claims.horse"),0);
  await ui.input(groups[0],"100");
  await ui.input(groups[0],"custom");
  assert.equal(groups[0].parentElement.querySelector("details").open,true);
  await ui.set("vehicle_claims.horse",56);
  assert.equal(groups[0].value,"custom");
  for (const [prefix,count] of [["modules.mortar_nerf.",8],["modules.grenades.",6],["modules.support.",7],["spot.",9]]) {
    const details = ui.all("[data-path]").filter(n => n.dataset.path.startsWith(prefix) && n.closest("details"));
    assert.equal(details.length,count,prefix);
    assert.ok(details.every(n => !n.closest("details").open));
  }
  const rule = id => ui.all("[data-rule]").find(n => n.dataset.rule === id);
  for (const id of ["trip","mortar","aa","air","foot"]) {
    await rule(id).click();
    assert.equal(rule(id).getAttribute("aria-pressed"), "true");
  }
  assert.equal(ui.run("app.config.mod_config.bots_switches.Mortars"),false);
  assert.equal(ui.run("app.config.mortar_enabled"),false);
  assert.equal(rule("air").disabled,true);
  await rule("foot").click();
  assert.equal(ui.run("app.config.vehicle_claims.horse"),56);
  assert.equal(ui.run("app.config.vehicle_claims.fighter + app.config.vehicle_claims.stationary_aa"),0);
  for (const id of ["trip","mortar","aa","air"]) await rule(id).click();
  assert.equal(ui.run("app.config.rules.banned_gadgets"),"U_Dynamite,U_TripWireGas");
  assert.ok(ui.run("app.config.mortar_enabled && app.config.mod_config.bots_switches.Mortars"));
  await ui.set("modules.fixed_weapons.enabled",false);
  assert.equal(rule("aa").disabled,true);
  assert.equal(ui.field("modules.fixed_weapons.allow_heavy_mg").disabled,true);
  await ui.set("modules.fixed_weapons.enabled",true);
  assert.equal(ui.field("modules.fixed_weapons.allow_heavy_mg").disabled,false);
  await ui.set("modules.fixed_weapons.use_frequency_pct",0);
  assert.equal(rule("aa").disabled,true);
  await ui.set("modules.mortar_nerf.enabled",false);
  await ui.set("modules.mortar_nerf.team_limit",0);
  assert.equal(rule("mortar").getAttribute("aria-pressed"),"false");
  await ui.set("rules.banned_gadgets","U_Wrench,U_Mortar,U_Mortar_HE");
  assert.equal(rule("mortar").getAttribute("aria-pressed"),"true");
  await rule("mortar").click();
  assert.equal(ui.run("app.config.rules.banned_gadgets"),"U_Wrench");
  await ui.input(ui.el("equipmentSearch"),"扳手");
  assert.ok(ui.all("[data-ban]").some(n => n.value === "U_Wrench" && n.checked));
  await ui.input(ui.el("equipmentSearch"),"MP18");
  const chosen = ui.all("[data-ban]").find(n => n.value === "MP18");
  await ui.input(chosen,true);
  assert.equal(ui.run("app.config.rules.banned_weapons"),"MP18");
  await ui.input(ui.el("botNames"),"山\nSea\nsea");
  assert.equal(ui.run("app.config.bot_names.join()"),"山,Sea");
  await ui.click("useBuiltinNames");
  assert.equal(ui.run("app.config.bot_names.join()"),"第一,第二");
  ui.close();
});

test("presets, diagnostics and names survive scenarios, v0.4 imports native fields only", async () => {
  const ui = page();
  ui.state.config.bot_names = ["Existing"];
  await ui.start();
  await ui.el("scenarios").children[2].click();
  assert.ok(ui.run("app.config.elite_kits.classes.includes('SentrySMG') && app.config.diagnostics.observe_combat"));
  assert.equal(ui.run("app.config.bot_names.join()"),"Existing");
  await ui.preview();
  ui.el("presetName").value = "演练";
  await ui.click("savePreset");
  assert.equal(ui.el("presetSelect").value,"user-test");
  await ui.click("deletePreset");
  assert.equal(ui.count("/api/presets/user-test"),1);
  await ui.input(ui.el("presetSelect"),"stock_gameplay");
  await ui.click("loadPreset");
  assert.equal(ui.run("app.restoreGameplay"),true);
  assert.equal(ui.el("stockBanner").hidden,false);
  ui.close();
  const native = page("native");
  const config = structuredClone(fixture.schema.default_config);
  config.mod_config.bots = 123;
  config.mod_config.AimErrorPercent = 310;
  config.mod_config.bots_switches.Support = false;
  config.elite_kits.player_enabled = true;
  config.vehicle_claims.horse = 0;
  native.presets.push({id:"user-legacy",name:"旧预设",description:"旧版",builtin:false,config});
  await native.start();
  await native.click("loadPreset");
  assert.ok(native.run("app.config.elite_kits.classes.includes('SentrySMG')"));
  assert.equal(native.run("app.config.elite_kits.player_enabled"),false);
  assert.equal(native.run("app.config.mod_config.AimErrorPercent"),null);
  assert.equal(native.run("app.config.mod_config.bots_switches.Support"),null);
  assert.equal(native.run("app.config.vehicle_claims.horse"),100);
  assert.equal(native.run("app.config.mod_config.bots"),123);
  native.close();
});

test("automatic matching honors dual-only resources, unknown custom choices fail closed and a missing host cannot launch", async () => {
  const ui = page();
  ui.opts.profile_key = "auto";
  ui.opts.elite_combinations.both = {ready:true,profile:"BF1Bot-Elite-Both-OneClick"};
  await ui.start();
  await ui.input(ui.el("eliteSides").querySelectorAll("input")[1], true);
  await ui.preview();
  assert.equal(ui.el("btnDeployLaunch").disabled, true);
  assert.match(ui.el("eliteWarning").textContent,/同时开启/);
  await ui.input(ui.el("eliteSides").querySelector("input"), true);
  await ui.preview();
  assert.equal(ui.el("btnDeployLaunch").disabled, false);
  assert.match(ui.el("launchCommand").textContent,/ModData\/BF1Bot-Elite-Both-OneClick/);
  const blocked = page("legacy");
  blocked.state.capabilities.external_profiles = {available:false,reason:"外部资源暂不可用"};
  await blocked.start();
  assert.match(blocked.el("profileWarning").textContent,/外部资源暂不可用/);
  assert.equal(blocked.el("btnDeployLaunch").disabled,true);
  const missing = page("native");
  missing.state.compatibility.host = null;
  await missing.start();
  assert.equal(missing.el("btnDeployLaunch").disabled,true);
});

test("a package source keeps installed gameplay when changing only one field", async () => {
  const ui = page();
  ui.state.config_source = "repo";
  ui.state.config = structuredClone(fixture.schema.default_config);
  await ui.start();
  assert.equal(ui.run("app.config.operations.InitialTickets"),420);
  await ui.set("mod_config.bots",37);
  await ui.preview();
  await ui.click("btnDeployGame");
  const body = ui.body("/api/game-dir/deploy");
  assert.equal(body.config.operations.InitialTickets,420);
  assert.equal(body.config.mod_config.match_mode,"Conquest0");
  assert.equal(body.config.mod_config.bots,37);
});

test("an edit invalidates writes and stale previews cannot authorize a write or disconnect newer edits", async () => {
  for (const lost of [true,false]) {
    const earlier = deferred();
    const ui = page("native",(url,body) => {
      if (url === "/api/preview" && body.config.mod_config.bots === 31) return earlier.promise;
    });
    await ui.start();
    await ui.set("mod_config.bots",31);
    const request = ui.preview();
    await ui.set("mod_config.bots",32);
    ui.disabled(true);
    assert.equal(ui.el("btnCopyPreview").disabled,true);
    await ui.preview();
    if (lost) earlier.reject(new TypeError("lost")); else earlier.resolve(response({valid:false,errors:["stale"]}));
    await request;
    ui.disabled(false);
    assert.equal(ui.el("codePreview").textContent,"Count=32");
    assert.equal(ui.el("globalBanner").hidden,true);
    await ui.input(ui.el("gameDirInput"),"other");
    ui.disabled(true);
    await ui.preview();
    assert.equal(ui.el("btnDeployLaunch").disabled,true);
  }
});

test("startup failure recovers once, a lost write response keeps edits and reconnect only revalidates", async () => {
  let offline = true;
  const ui = page("legacy",url => {
    if (url === "/api/state" && offline) throw new TypeError("disconnected");
    if (url === "/api/save-repo") return {...response({}),text:async () => { throw new TypeError("lost ack"); }};
  });
  await ui.document.dispatch("DOMContentLoaded");
  ui.disabled(true);
  assert.equal(ui.count("/api/state"),2);
  assert.match(ui.el("bannerMessages").textContent,/参数控制台\.bat/);
  offline = false;
  await Promise.all([ui.click("btnRetryConnection"),ui.click("btnRetryConnection")]);
  assert.equal(ui.count("/api/state"),3);
  ui.disabled(false);
  await ui.set("mod_config.bots",111);
  await ui.preview();
  await ui.click("btnSaveRepo");
  ui.disabled(true);
  assert.match(ui.el("bannerMessages").textContent,/核对结果/);
  assert.equal(ui.el("dirtyIndicator").hidden,false);
  await ui.set("mod_config.bots",45);
  const before = ui.calls.length;
  await ui.click("btnRetryConnection");
  assert.deepEqual(ui.calls.slice(before).map(c=>c.url),["/api/preview"]);
  assert.equal(ui.count("/api/save-repo"),1);
  assert.equal(ui.run("app.config.mod_config.bots"),45);
  ui.disabled(false);
});

test("non-idempotent operations are never retried, even for failed acknowledgements", async () => {
  const ui = page(null, () => { throw new TypeError("lost"); });
  for (const url of ["/api/deploy-and-launch","/api/game-dir/import-mod","/api/game-dir/rollback","/api/game-dir/deploy",
    "/api/game-dir/inspect","/api/game-dir/load","/api/presets","/api/presets/demo","/api/launch-options"]) {
    await assert.rejects(ui.run("api('" + (url.endsWith("/demo") ? "DELETE":"POST") + "','" + url + "')"),/核对结果/);
    assert.equal(ui.count(url),1);
  }
});

test("late log responses and optional catalog failures leave the draft usable, verification and sanitized copy work", async () => {
  const slow = deferred();
  const ui = page("legacy",url => {
    if (url === "/api/equipment") throw new TypeError("optional");
    if (url.includes("q=slow")) return slow.promise;
  });
  await ui.start();
  assert.equal(ui.count("/api/equipment"),2);
  assert.equal(ui.el("catalogError").hidden,false);
  ui.el("logQuery").value = "slow";
  const pending = ui.click("refreshLogs");
  ui.el("logQuery").value = "now";
  await ui.input(ui.el("logLevel"),"ERROR");
  slow.resolve(response({session_id:"stale"}));
  await pending;
  assert.match(ui.el("logSession").textContent,/current/);
  assert.ok(ui.calls.some(c => c.url.includes("level=ERROR") && c.url.includes("q=now")));
  await ui.click("verifyLog");
  assert.equal(ui.el("verifyReport").textContent,"PASS");
  await ui.click("copyReport");
  await ui.click("btnCopyPreview");
  assert.deepEqual(ui.clipboard, ["sanitized report","Count=21"]);
  ui.disabled(false);
});

test("HTTP trace, local file mode, timeout and malformed preview fail closed", async () => {
  const http = page(null,() => response({error:"指定目录无效"},400,"req_demo"));
  await assert.rejects(http.run('api("GET","/api/state")'),/指定目录无效.*req_demo/);
  assert.equal(http.count("/api/state"),1);
  const file = page(null,undefined,"file:");
  await file.document.dispatch("DOMContentLoaded");
  assert.equal(file.calls.length,0);
  assert.match(file.el("bannerMessages").textContent,/launch_gui\.bat/);
  const hung = page(null, (url, body, opts) => new Promise((resolve,reject) => opts.signal.addEventListener("abort",()=>reject(new Error("aborted")))));
  hung.run("const wait = setTimeout; setTimeout = fn => wait(fn,350)");
  await assert.rejects(hung.run('api("GET","/api/schema")'),/超时/);
  assert.equal(hung.count("/api/schema"),1);
  for (const invalid of [{valid:"false"},{valid:true}]) {
    const ui = page("legacy",url => url === "/api/preview" ? response(invalid) : undefined);
    await ui.document.dispatch("DOMContentLoaded");
    ui.disabled(true);
    assert.match(ui.el("bannerMessages").textContent,/无效的预览/);
  }
});
