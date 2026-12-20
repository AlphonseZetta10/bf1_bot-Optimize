"""Exercise configuration selection through the same loopback routes as the browser."""

from contextlib import closing, redirect_stdout
import http.client
import hashlib
import io
import json
from pathlib import Path
import shutil
import tempfile
import threading
import unittest
from unittest.mock import patch

from gui import compatibility, engine, server
from tests.navigation_fixture import navigation_pack


class ConfigSourceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.game = self.root / "离线 游戏"
        self.game.mkdir()
        self.state_path = self.root / ".gui_state.json"
        package = self.root / "files"
        shutil.copytree(engine.PATCHES, package)
        package_path = patch.object(engine, "PATCHES", package)
        package_path.start()
        self.addCleanup(package_path.stop)

    def serve(self, port=0, game_dir=None):
        httpd = server.create_server(
            port, game_dir=game_dir, state_path=self.state_path, log_dir=self.root / "logs",
        )
        self.addCleanup(httpd.server_close)
        thread = threading.Thread(target=httpd.serve_forever, kwargs={"poll_interval": 0.01})
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(httpd.shutdown)
        return httpd

    def request(self, httpd, route, body=None):
        method = "GET" if body is None else "POST"
        with closing(http.client.HTTPConnection(*httpd.server_address, timeout=5)) as connection:
            connection.request(method, route, body=None if body is None else json.dumps(body),
                               headers={"Content-Type": "application/json"})
            with connection.getresponse() as response:
                data = json.load(response)
                self.assertEqual(response.status, 200, data)
                return data

    def test_alpha5_upgrade_preserves_settings_isolates_progress_and_selects_server(self):
        game, source = self.game, self.root / "MSK"
        source.mkdir()
        for folder, dll in ((game, b"v4"), (source, b"v5")):
            for name, data in {"bf1_no_drm.exe": b"host", "2042LSX.dll": b"lsx",
                               "navigation.bf1pack": navigation_pack(3897), "dinput8.dll": dll,
                               "config.txt": b"[Match]\r\nMode=Conquest0\r\n[Bots]\r\nCount=12\r\n"}.items():
                (folder / name).write_bytes(data)
        solo = engine._alpha_path(game, create=True)
        (solo / "bf1bot.dll").write_bytes(b"v4")
        (solo / "dinput8.dll").write_bytes(b"old proxy")
        (solo / "config.txt").write_bytes(b"[Bots]\r\nCount=63\r\n[OfflineAI]\r\nHorseAimPercent=74\r\n")
        (game / "bf1stats.bin").write_bytes(b"friends")
        (solo / "bf1stats.bin").write_bytes(b"solo")
        proxy = self.root / "proxy.dll"
        proxy.write_bytes(b"MZ dinput8 proxy attach patch summary: Alpha solo v2 Alpha v0.5 solo verified")
        sha = lambda data: hashlib.sha256(data).hexdigest()
        with (patch.dict(compatibility.DLL_HASH, {engine.ALPHA:sha(b"v4"), engine.ALPHA5:sha(b"v5")}),
              patch.dict(compatibility.HOST_HASH, {engine.ALPHA:sha(b"host")}),
              patch.object(compatibility, "LSX_HASH", sha(b"lsx")),
              patch.dict(engine.ALPHA_SOLO_BACKUPS, {sha(b"old proxy"):"v079.bak"}),
              patch.object(engine, "PROXY_OVERRIDE", proxy),
              patch.object(engine, "_alpha_source", return_value=sha(proxy.read_bytes())),
              patch.object(engine.subprocess, "Popen") as launch,
              patch.object(engine.os, "startfile", create=True) as native):
            httpd = self.serve(game_dir=str(game))
            request = dict(game_dir=str(game), zip_path=str(source))
            imported = self.request(httpd, "/api/game-dir/import-mod", request)
            backup = Path(imported["previous_build"])
            self.assertEqual((backup / "dinput8.dll").read_bytes(), b"v4")
            self.assertEqual((backup / "bf1stats.bin").read_bytes(), b"friends")
            self.assertEqual((backup / solo.name / "bf1stats.bin").read_bytes(), b"solo")
            self.assertFalse(any((folder / "bf1stats.bin").exists() for folder in (game, solo)))
            engine.install_alpha_solo(game)
            self.assertEqual((solo / "bf1bot.dll").read_bytes(), b"v5")
            self.assertEqual((solo / "v079.bak").read_bytes(), b"old proxy")
            state = self.request(httpd, "/api/state")
            self.assertEqual(state["compatibility"]["upstream"], engine.ALPHA5)
            self.assertTrue(state["capabilities"]["UseDedicatedServer"]["available"])
            self.assertTrue(state["config"]["mod_config"]["UseDedicatedServer"])
            self.assertEqual(state["config"]["mod_config"]["bots"], 12)
            self.assertEqual(state["solo_config"]["mod_config"]["HorseAimPercent"], 74)
            self.assertIn(b"UseDedicatedServer=0", (solo / "config.txt").read_bytes())
            (solo / "bf1stats.bin").write_bytes(b"new save")
            self.assertIsNone(self.request(httpd, "/api/game-dir/import-mod", request)["previous_build"])
            self.assertEqual((solo / "bf1stats.bin").read_bytes(), b"new save")
            deploy = dict(game_dir=str(game), config={}, profile="none")
            self.assertTrue(state["capabilities"]["server_ai"]["available"])
            dedicated = game / engine.ALPHA_SERVER
            original = {f:f.read_bytes() for base in (game, solo) for f in base.iterdir() if f.is_file()}
            self.assertEqual(state["server_config"]["mod_config"]["HorseAimPercent"], 74)
            preview = self.request(httpd, "/api/preview", dict(game_dir=str(game), config=state["server_config"], alpha_server=True))
            self.assertIn("UseDedicatedServer=1", preview["files"]["config.txt"])
            self.assertIn("HorseAimPercent=74", preview["files"]["config.txt"])
            engine.install_alpha_server(game)
            self.assertTrue((dedicated / "navigation.bf1pack").samefile(game / "navigation.bf1pack"))
            self.assertEqual((dedicated / "bf1bot.dll").read_bytes(), b"v5")
            self.assertEqual((dedicated / "dinput8.dll").read_bytes(), proxy.read_bytes())
            self.assertFalse((dedicated / "bf1stats.bin").exists())
            (dedicated / "bf1stats.bin").write_bytes(b"dedicated progress")
            server_cfg = {"mod_config":{"UseDedicatedServer": False, "ElitePerTeam":4, "SeatPriority":True,
                          "player_damage_taken_percent":65, "HorseAimPercent":49, "AimErrorBoost":True,
                          "banned_weapons":"BrowningM1917", "EngineProcessors":12}, "bot_names":["Test"]}
            request = dict(game_dir=str(game), headless=True, alpha_server=True, config=server_cfg)
            receipt = self.request(httpd, "/api/game-dir/deploy", request)
            loaded = self.request(httpd, "/api/game-dir/load", dict(game_dir=str(game)))["server_config"]
            self.assertEqual(loaded["bot_names"], ["Test"])
            self.assertEqual(loaded["mod_config"]["HorseAimPercent"], 49)
            self.assertIn(b"UseDedicatedServer=1", (dedicated / "config.txt").read_bytes())
            self.assertIn(b"player_damage_taken_percent=65", (dedicated / "config.txt").read_bytes())
            self.request(httpd, "/api/deploy-and-launch", deploy | dict(headless=True, alpha_server=True, write_mod_config=False))
            self.assertIn('-server -Thread.ProcessorCount 12', launch.call_args.args[0])
            self.assertEqual(launch.call_args.kwargs["cwd"], dedicated)
            self.assertEqual(launch.call_args.kwargs["env"]["BF1BOT_ALPHA_SERVER"], "1")
            self.assertNotIn("BF1BOT_ALPHA_SOLO",launch.call_args.kwargs["env"])
            native.assert_not_called()
            engine.install_alpha_server(game)
            self.assertEqual((dedicated / "bf1stats.bin").read_bytes(), b"dedicated progress")
            self.assertEqual({f:f.read_bytes() for f in original}, original)
            info = self.request(httpd, "/api/game-dir/inspect", dict(game_dir=str(game)))
            self.assertIn(receipt["backup_id"], [b["id"] for b in info["server_backups"]])
            self.request(httpd, "/api/game-dir/rollback", dict(game_dir=str(game), alpha_server=True, backup_id=receipt["backup_id"]))
            self.assertIn(b"HorseAimPercent=74", (dedicated / "config.txt").read_bytes())
            self.assertIn(b"UseDedicatedServer=1", (dedicated / "config.txt").read_bytes())
            self.assertEqual({f:f.read_bytes() for f in original}, original)
            self.request(httpd, "/api/deploy-and-launch", deploy | dict(headless=True, alpha_server=False))
            self.assertEqual(native.call_args.kwargs["arguments"], "-server")
            self.assertEqual(native.call_args.kwargs["cwd"], str(game))
            (dedicated / "ServerSettings.txt").write_text("Network.ServerPort 25333\n", encoding="ascii")
            def running(folder, strict):
                self.assertTrue(strict)
                return ("bf1_no_drm.exe",345) if folder==dedicated else None
            with patch.object(server,"_running_game",side_effect=running):
                self.request(httpd,"/api/game/join-local",dict(game_dir=str(game),profile="none"))
                client = game / engine.ALPHA_CLIENT
                self.assertTrue(launch.call_args.args[0].endswith(" -Client.ServerIp 127.0.0.1:25333"))
                self.assertEqual(launch.call_args.kwargs["cwd"], client)
                self.assertEqual(launch.call_args.kwargs["env"]["BF1BOT_ALPHA_CLIENT"], "1")
                self.assertEqual(launch.call_args.kwargs["env"]["BF1BOT_ALPHA_LOCAL_PID"], "345")
                self.assertNotIn("BF1BOT_ALPHA_SERVER", launch.call_args.kwargs["env"])
                self.assertNotIn("BF1BOT_ALPHA_SOLO", launch.call_args.kwargs["env"])
                self.assertEqual((client / "bf1bot.dll").read_bytes(), b"v5")
                self.assertFalse((client / "bf1stats.bin").exists())
                self.assertEqual((client / "config.txt").read_bytes(), (game / "config.txt").read_bytes())
                (client / "bf1stats.bin").write_bytes(b"client save")
                server.join_friend(game, "192.168.1.20", "none")
                self.assertNotIn("BF1BOT_ALPHA_LOCAL_PID", launch.call_args.kwargs["env"])
                self.assertTrue(launch.call_args.args[0].endswith(" -Client.ServerIp 192.168.1.20:25200"))
                self.request(httpd, "/api/deploy-and-launch", deploy | dict(config={"mod_config":{"bots":17}}))
                self.assertEqual(launch.call_args.kwargs["cwd"], client)
                self.assertFalse("-Client.ServerIp" in launch.call_args.args[0])
                self.assertIn(b"Count=17", (client / "config.txt").read_bytes())
                self.assertEqual((client / "bf1stats.bin").read_bytes(), b"client save")
                self.assertFalse((game / "bf1stats.bin").exists())
                self.assertEqual((solo / "bf1stats.bin").read_bytes(), b"new save")
                self.assertEqual((dedicated / "bf1stats.bin").read_bytes(), b"dedicated progress")
                with self.assertRaisesRegex(server.HTTPError,"已在运行"):
                    engine.deploy_and_launch({},game,{"headless":True},profile="none")
            self.request(httpd, "/api/deploy-and-launch", deploy | dict(alpha_solo=True, write_mod_config=False))
            self.assertNotIn("-server", launch.call_args.args[0])
            self.assertEqual(launch.call_args.kwargs["cwd"], solo)
            with self.assertRaisesRegex(engine.ConfigError, "独立开服"):
                engine.deploy_to_game_dir({}, game, dict(headless=True, alpha_solo=True))
            engine.deploy_to_game_dir({"mod_config":{"UseDedicatedServer":False}}, game)
            self.assertIn(b"UseDedicatedServer=0", (game / "config.txt").read_bytes())
            (source / "dinput8.dll").write_bytes(b"v4")
            with self.assertRaisesRegex(engine.ConfigError, "旧版"):
                engine.import_offline_mod(str(source), game)

    def test_alpha5_all_supported_fields_survive_both_hosts_and_rollback(self):
        game = self.game
        for name, data in {"bf1_no_drm.exe": b"host", "2042LSX.dll": b"lsx", "dinput8.dll": b"v5",
                           "navigation.bf1pack": navigation_pack(3897),
                           "config.txt": b"[Player]\r\nName=Local\r\nUnlockAll=1\r\n[Bots]\r\nCount=10\r\n"}.items():
            (game / name).write_bytes(data)
        proxy = self.root / "proxy.dll"
        proxy.write_bytes(b"MZ dinput8 proxy attach patch summary: Alpha v0.5 solo verified "
                          b"Alpha v0.5 server verified Alpha v0.5 client verified giant=%u loadout=%u cavalry=%u "
                          b"alpha5 sight trigger=%ld team_hook=%u smoke_hook=%u alpha5 player_elite stage=ready")
        sha = lambda data: hashlib.sha256(data).hexdigest()
        with (patch.dict(compatibility.DLL_HASH, {engine.ALPHA5:sha(b"v5")}),
              patch.dict(compatibility.HOST_HASH, {engine.ALPHA:sha(b"host")}),
              patch.object(compatibility, "LSX_HASH", sha(b"lsx")),
              patch.object(engine, "PROXY_OVERRIDE", proxy),
              patch.object(engine, "_alpha_source", return_value=sha(proxy.read_bytes())),
              patch.object(engine.subprocess, "Popen", side_effect=AssertionError("unexpected launch"))):
            httpd = self.serve(game_dir=str(game))
            compat = engine.resolve_compatibility(game)
            caps = compat["capabilities"]
            self.assertEqual({k for k in engine.OFFLINE_FIELDS if not caps[k]["available"]}, engine.ALPHA5_CONFLICTS)
            self.assertTrue(engine.load_game_config(game, solo=True)["config"]["mod_config"]["ElitePlayers"])
            self.assertTrue(engine.load_game_config(game, server=True)["config"]["mod_config"]["ElitePlayers"])
            fields = dict(ElitePlayers=False, EliteBots=True, ElitePerTeam=3, EliteCooldown=65, EliteMask=35,
                          banned_weapons="RemingtonM10", banned_gadgets="U_TripWireBomb,U_TripWireGas,U_TripWireBurn",
                          CavalryFocusLimit=2, HorseAimPercent=57, CavalryLagMs=210,
                          AimErrorBoost=True, SimulationCores=True, EngineProcessors=12, PreferFastCores=False,
                          DriverDelay=900, TeamPriority=True, SeatPriority=True, RandomBotNames=True,
                          class_weight_assault=40, class_weight_medic=30, class_weight_support=20, class_weight_scout=10,
                          faction_weapons="loose", team1_faction="central", prefer_antitank_gadgets=True,
                          prefer_smoke_grenade=72, prefer_ammo_crate=True, high_precision_timer=True, boost_priority=1,
                          disable_power_throttling=True, shotgun_reaction_ms=320, smoke_sight=True,
                          soldier_damage_percent=125, player_damage_dealt_percent=150, player_damage_taken_percent=50,
                          ai_damage_percent=80, GlobalDriver=True, FixedYield=True, SampleMovement=True,
                          bot_extra_seconds=3, vehicle_spawn_grace_ms=1800, observe_combat=True,
                          RespawnEnabled=True, RespawnSeconds=7.5)
            fields.update({k: i for i, k in enumerate(engine.VEHICLE_CLAIM_PARAMETERS, 1)})
            self.assertEqual(fields.keys(), engine.OFFLINE_FIELDS.keys() - engine.ALPHA5_CONFLICTS)
            fields.update(Squad=2, AimErrorPercent=185, MaxVehicleCrewPerTeam=23, UnlockAll=False, Enable60Hz=True,
                          bots=85, match_mode="Breakthrough0", bots_switches={k: True for k in engine.BOT_SWITCHES})
            tickets = {key: i for i, key in enumerate(engine.OPERATIONS_PARAMETERS, 5)}
            initial = (game / "config.txt").read_bytes()
            for server_mode in (False, True):
                with self.subTest(dedicated=server_mode):
                    options = dict(headless=True, alpha_server=True) if server_mode else dict(alpha_solo=True)
                    folder = engine._alpha_path(game, server=server_mode, create=True)
                    stale = b"".join(key.swapcase().encode()+b"=obsolete\r\n" for key in sorted(engine.ALPHA5_CONFLICTS))
                    (folder / "config.txt").write_bytes(initial + b"[OfflineAI]\r\n; keep\r\nCustom=1\r\n" + stale +
                                                       b"HorseAimPercent=11\r\n[Other]\r\nVaultFail=99\r\n")
                    (folder / "MapList.txt").write_bytes(b"MP_Amiens Conquest0 1\r\n")
                    cfg = dict(mod_config=fields | dict(VaultTiming=True, HealBelow=80, OpsCrowding=True),
                               operations=tickets, bot_names=["Alpha","Bravo"], map_list={"mode":"Rush0"})
                    payload = dict(game_dir=str(game), config=cfg, **options)
                    preview = self.request(httpd, "/api/preview", payload)
                    self.assertIn("ElitePlayers=0", preview["files"]["config.txt"])
                    self.assertNotIn("VaultTiming", preview["files"]["config.txt"])
                    self.assertIn("UseDedicatedServer="+str(int(server_mode)), preview["files"]["config.txt"])
                    receipt = self.request(httpd, "/api/game-dir/deploy", payload)
                    loaded = engine.load_game_config(game, solo=not server_mode, server=server_mode)["config"]
                    self.assertEqual({k:loaded["mod_config"][k] for k in fields}, fields)
                    self.assertEqual(loaded["mod_config"]["UseDedicatedServer"], server_mode)
                    self.assertEqual(loaded["operations"], tickets)
                    self.assertEqual(loaded["bot_names"], cfg["bot_names"])
                    self.assertEqual(loaded["map_list"], cfg["map_list"])
                    self.assertEqual((folder / "dinput8.dll").read_bytes(), proxy.read_bytes())
                    if server_mode:
                        with (game / "config.txt").open("ab") as root_config:
                            root_config.write(b"[OfflineAI]\r\nVaultTiming=1\r\nSupportRadius=22.5\r\n; retain\r\n")
                        engine._prepare_alpha_client(game, compat, {"data_path": ""}, local_server=True)
                        client = (game / engine.ALPHA_CLIENT / "config.txt").read_bytes()
                        self.assertIn(b"UnlockAll=0", client)
                        self.assertIn(b"Enable60Hz=1", client)
                        self.assertNotIn(b"ElitePlayers=", client)
                        self.assertNotIn(b"VaultTiming=", client)
                        self.assertNotIn(b"SupportRadius=", client)
                        self.assertIn(b"; retain", client)
                        self.assertIn(b"VaultTiming=1", (game / "config.txt").read_bytes())
                        (game / "config.txt").write_bytes(initial)
                    engine.rollback_backup(game, receipt["backup_id"], alpha_server=server_mode, alpha_solo=not server_mode)
                    restored = (folder / "config.txt").read_bytes()
                    self.assertNotIn(b"obsolete", restored)
                    self.assertIn(b"; keep\r\nCustom=1", restored)
                    self.assertIn(b"[Other]\r\nVaultFail=99", restored)
                    self.assertIn(b"HorseAimPercent=11", restored)
                    self.assertEqual(initial, (game / "config.txt").read_bytes())

    def test_elite_join_is_scoped_to_remote_client_launch(self):
        exe = self.game / "bf1_no_drm.exe"
        key = "BF1BOT_ALPHA_PLAYER_ELITE"
        with patch.object(engine.os, "environ", {key: "1"}), patch.object(engine.subprocess, "Popen") as launch:
            for mode, players, pid in (("CLIENT", True, None), ("CLIENT", False, None),
                                       ("CLIENT", True, 123), ("SOLO", True, None), ("SERVER", True, None)):
                engine._launch_alpha(exe, "", mode, player_elites=players, local_pid=pid)
                env = launch.call_args.kwargs["env"]
                self.assertEqual(env.get(key), "1" if players and mode == "CLIENT" and pid is None else None)
        with self.assertRaises(server.HTTPError):
            server.join_friend(self.game, "192.168.1.2", "none", player_elites="0")

    @unittest.skipUnless(server.os.name == "nt", "Win64 local mapping")
    def test_dedicated_local_panel_only_accepts_live_slot_and_allowed_actions(self):
        import ctypes
        import mmap
        import struct
        pid = server.os.getpid()
        httpd = self.serve(game_dir=str(self.game))
        data = {"game_dir":str(self.game)}
        with (mmap.mmap(-1,4096,tagname=rf"Local\BF1BOT-v05-server-{pid}") as panel,
              patch.object(server, "_local_server", return_value=(self.game,pid))):
            tick = ctypes.windll.kernel32.GetTickCount() & 0xffffffff
            struct.pack_into("<IIIIQ",panel,0,2,tick,7,0x354b534d,0)
            struct.pack_into("<IIIIII",panel,24,41,2,42,5,43,14)
            route = "/api/game/server-controls"
            listing = self.request(httpd,route,data)
            self.assertEqual([p["actions"] for p in listing["players"]],[[1],[2],list(range(3,11))])
            struct.pack_into("<I",panel,8,15)
            struct.pack_into("<I",panel,44,14|16|32)
            listing = server.server_controls(self.game, data)
            self.assertEqual(listing["players"][1]["actions"], [2,11,13])
            self.assertEqual(listing["players"][2]["actions"], list(range(3,11))+[12])
            self.assertTrue(listing["players"][2]["shortcuts"])
            self.assertTrue(listing["players"][2]["giant"])
            struct.pack_into("<I",panel,8,18)
            listing = server.server_controls(self.game, data)
            self.assertEqual([p["actions"] for p in listing["players"]], [[1,13],[1,13],[1]])
            struct.pack_into("<I",panel,8,31)
            listing = server.server_controls(self.game, data)
            self.assertEqual(listing["players"][1]["actions"], [2,1,11,13])
            self.assertEqual(listing["players"][2]["actions"], list(range(3,11))+[1,12])
            command = data | dict(pid=pid,slot=2,ticket=43,action=4)
            for bad in (dict(slot=1),dict(action=2),dict(ticket=1),dict(pid=0),dict(action=True)):
                with self.assertRaises(server.HTTPError):
                    server.server_controls(self.game,command | bad)
            self.assertEqual(struct.unpack_from("<Q",panel,16)[0],0)
            self.assertTrue(self.request(httpd,route,command)["submitted"])
            self.assertEqual(struct.unpack_from("<I",panel,16)[0],(43<<12)|0x24)
            with self.assertRaisesRegex(server.HTTPError,"上一次"):
                server.server_controls(self.game,command)
            struct.pack_into("<I",panel,4,(tick-3000)&0xffffffff)
            with self.assertRaisesRegex(server.HTTPError,"刷新"):
                server.server_controls(self.game,command)

    def test_alpha_solo_settings_launch_and_rollback_never_touch_friends(self):
        game = self.game
        setup = {"bf1_no_drm.exe": b"host", "dinput8.dll": b"alpha", "2042LSX.dll": b"lsx",
                 "version.json": b'{"build":"5142699"}',
                 "navigation.bf1pack": navigation_pack(3897),
                 "config.txt": b"[Bots]\r\nCount=63\r\n[OfflineAI]\r\nEliteBots=0\r\nElitePerTeam=7\r\n"}
        for name, payload in setup.items():
            (game / name).write_bytes(payload)
        (game / "Data").mkdir()
        proxy = self.root / "proxy.dll"
        proxy.write_bytes(b"MZ dinput8 proxy attach patch summary: Alpha solo v2")
        sha = lambda data: hashlib.sha256(data).hexdigest()
        solo = game / engine.ALPHA_SOLO
        with (patch.dict(compatibility.DLL_HASH, {engine.ALPHA:sha(b"alpha")}),
              patch.dict(compatibility.HOST_HASH, {engine.ALPHA:sha(b"host")}),
              patch.object(compatibility, "LSX_HASH", sha(b"lsx")),
              patch.object(engine, "PROXY_OVERRIDE", proxy),
              patch.object(engine, "_alpha_source", return_value=sha(proxy.read_bytes())),
              patch.object(engine.subprocess, "Popen") as launch,
              patch.object(engine.os, "startfile", create=True) as native):
            httpd = self.serve(game_dir=str(game))
            state = self.request(httpd, "/api/state")
            self.assertEqual(state["compatibility"]["game_build"], "5142699")
            self.assertFalse(state["capabilities"]["ElitePlayers"]["available"])
            self.assertTrue(all(state["capabilities"][k]["solo_only"]
                                for k in engine.OFFLINE_FIELDS.keys() - {"ElitePlayers"}))
            cfg = {"mod_config":dict(bots=128, SimulationCores=True, VaultFail=24, VaultProbe=12,
                                     AimErrorPercent=180, AimErrorBoost=True, player_damage_dealt_percent=200,
                                     CavalryFocusLimit=2, HorseAimPercent=70, CavalryLagMs=185,
                                     EliteBots=True, TeamPriority=True, SeatPriority=True,
                                     banned_weapons="BrowningM1917", banned_gadgets="",
                                     RespawnEnabled=True, RespawnSeconds=5, EngineProcessors=12), "bot_names":["Test"]}
            request = dict(game_dir=str(game), alpha_solo=True, config=cfg, profile="none")
            result = self.request(httpd, "/api/deploy-and-launch", request)
            self.assertTrue(result["launched"])
            self.assertEqual(launch.call_args.kwargs["cwd"], solo)
            self.assertEqual(launch.call_args.kwargs["env"]["BF1BOT_ALPHA_SOLO"], "1")
            self.assertIn("RespawnTimeScale", launch.call_args.args[0])
            self.assertIn("-Thread.ProcessorCount 12 -Thread.MaxProcessorCount 12 -Thread.MinFreeProcessorCount 0", launch.call_args.args[0])
            self.assertNotIn("ServerIp", launch.call_args.args[0])
            self.assertEqual((solo / "bf1bot.dll").read_bytes(), b"alpha")
            self.assertEqual((solo / "dinput8.dll").read_bytes(), proxy.read_bytes())
            self.assertTrue((solo / "Data").samefile(game / "Data"))
            self.assertEqual({n:(game/n).read_bytes() for n in setup}, setup)
            state = self.request(httpd, "/api/state")
            self.assertFalse(state["config"]["mod_config"]["EliteBots"])
            saved = state["solo_config"]["mod_config"]
            self.assertEqual(saved["ElitePerTeam"], 7)
            for key, value in cfg["mod_config"].items():
                self.assertEqual(saved[key], value)
            self.assertEqual(state["solo_config"]["bot_names"], ["Test"])
            host = cfg | {"mod_config":cfg["mod_config"] | {"bots":42}}
            self.request(httpd, "/api/deploy-and-launch", request | dict(alpha_solo=False, config=host))
            self.assertIn(b"Count=128", (solo / "config.txt").read_bytes())
            self.assertEqual(native.call_args.kwargs["cwd"], str(game))
            self.assertEqual(native.call_args.kwargs["arguments"], "")
            self.assertNotIn(b"TeamPriority", (game / "config.txt").read_bytes())
            self.assertNotIn(b"SimulationCores", (game / "config.txt").read_bytes())
            self.assertNotIn(b"AimErrorBoost", (game / "config.txt").read_bytes())
            for key in engine.CAVALRY_FIELDS:
                self.assertNotIn(key.encode(), (game / "config.txt").read_bytes())
            self.assertNotIn(b"player_damage_dealt_percent", (game / "config.txt").read_bytes())
            self.assertFalse((game / engine.NAME_FILE).exists())
            server.join_friend(game, "192.168.1.2", "none")
            self.assertEqual(native.call_args.kwargs["arguments"], "-Client.ServerIp 192.168.1.2:25200")
            launch.assert_called_once()
            self.request(httpd, "/api/game-dir/rollback", dict(game_dir=str(game), alpha_solo=True,
                                                              backup_id=result["backup_id"]))
            self.assertEqual((solo / "config.txt").read_bytes(), setup["config.txt"])
            self.assertIn(b"Count=42", (game / "config.txt").read_bytes())
            previous = {b"old solo proxy": "dinput8.dll.alpha-v1.bak",
                        b"startup repair": "dinput8.dll.alpha-v060-fix.bak",
                        b"v0.6.1": "dinput8.dll.alpha-v061.bak",
                        b"v0.6.2": "dinput8.dll.alpha-v062.bak",
                        b"v0.7.0": "dinput8.dll.alpha-v070.bak",
                        b"v0.7.1": "dinput8.dll.alpha-v071.bak",
                        b"v0.7.2": "dinput8.dll.alpha-v072.bak",
                        b"v0.7.3": "dinput8.dll.alpha-v073.bak",
                        b"v0.7.4": "dinput8.dll.alpha-v074.bak",
                        b"v0.7.5": "dinput8.dll.alpha-v075.bak",
                        b"v0.7.6": "dinput8.dll.alpha-v076.bak",
                        b"v0.7.7": "dinput8.dll.alpha-v077.bak",
                        b"v0.7.8": "dinput8.dll.alpha-v078.bak"}
            for old, backup in previous.items():
                (solo / "dinput8.dll").write_bytes(old)
                with patch.dict(engine.ALPHA_SOLO_BACKUPS, {sha(old): backup}):
                    engine._prepare_alpha(game, solo, engine.resolve_compatibility(game), {"data_path":""})
                self.assertEqual((solo / "dinput8.dll").read_bytes(), proxy.read_bytes())
            for old, backup in previous.items():
                self.assertEqual((solo / backup).read_bytes(), old)
            (solo / "dinput8.dll").write_bytes(b"corrupt")
            with self.assertRaisesRegex(engine.ConfigError, "校验未通过"):
                engine.deploy_and_launch(cfg, game, dict(alpha_solo=True), profile="none")
            launch.assert_called_once()
            self.assertEqual((game / "dinput8.dll").read_bytes(), b"alpha")

    def test_alpha_solo_combat_report_matches_client_and_latest_settings(self):
        folder = self.game / engine.ALPHA_SOLO
        folder.mkdir()
        log = folder / "bf1bot_test5.log"
        base = (b"[pid=7] Alpha solo v2 stage=client\n[pid=7] Alpha solo v2 stage=module_loaded\n"
                b"[pid=7] test5 AI start 0.7.4\n[pid=7] test5 AI summary: applied=38\n"
                b"[pid=7] test5 rules v5: weights=25/25/25/25\n[pid=7] test5 rules active mask=520\n")
        setting = b"[pid=7] solo tuning global=100 dealt=200 taken=100 bots=100 aim=180 boost=1\n"
        sample = (b"[pid=7] solo applied outgoing=3 incoming=0 bots=0 unmatched=0 last=40.000/80.000 "
                  b"aim_native=1.80 aim_calls=46 adjusted=42\n")
        log.write_bytes(base + setting + b"[pid=7] sample\n"*40000 + sample +
                        sample.replace(b"pid=7",b"pid=8").replace(b"80.000",b"90.000"))
        report = {}
        engine.test5_last_run(folder, rules=True, report=report)
        self.assertIn("旧版记录来自载具",report["damage_log"])
        self.assertNotIn("80.000",report["damage_log"])
        setting = setting.replace(b"taken=100",b"taken=60")
        proof = (sample.rstrip().replace(b"incoming=0",b"incoming=2") +
                 b" hit_calls=300 soldier=1 invalid=0 ready=17 firing=8 spread=8 hp_samples=2 hp_down=1 "
                 b"hit=30.000/60.000 hp=100.000/40.000 taken_samples=2 taken_down=2 "
                 b"taken_hit=40.000/24.000 taken_hp=100.000/76.000\n")
        base = base.replace(b"0.7.4",b"0.7.6")
        log.write_bytes(base + setting + proof + proof.replace(b"pid=7",b"pid=8").replace(b"76.000",b"96.000"))
        engine.test5_last_run(folder, rules=True, report=report)
        self.assertIn("玩家打人机确认扣血 1 次",report["damage_log"])
        self.assertIn("原值 30.000 → 送入 60.000，生命值 100.000 → 40.000",report["damage_log"])
        self.assertIn("人机打玩家确认扣血 2 次",report["damage_log"])
        self.assertIn("原值 40.000 → 送入 24.000，生命值 100.000 → 76.000",report["damage_log"])
        self.assertIn("开火指令 8 次，其中额外偏移 8 次",report["aim_log"])
        cavalry = b"[pid=7] solo cavalry limit=3 horse=65 lag=160\n"
        rider = b"[pid=7] solo rider peak=3 redirected=60 blocked=3 fire=8 lowered=5 delayed=7\n"
        log.write_bytes(base + setting + proof + cavalry + rider +
                        rider.replace(b"pid=7", b"pid=8").replace(b"peak=3", b"peak=5"))
        engine.test5_last_run(folder, rules=True, report=report)
        self.assertIn("同时追踪峰值 3 人", report["cavalry_log"])
        self.assertIn("5 次压低瞄点，7 次延迟跟枪", report["cavalry_log"])
        log.write_bytes(base + setting + proof + cavalry + rider + b"[pid=7] test5 elite stage=world_reset\n")
        engine.test5_last_run(folder, rules=True, report=report)
        self.assertIsNone(report["cavalry_log"])
        log.write_bytes(base + setting + proof.replace(b"hp_down=1",b"hp_down=0").replace(b"taken_down=2",b"taken_down=0"))
        engine.test5_last_run(folder, rules=True, report=report)
        self.assertIn("尚未确认实际扣血",report["damage_log"])
        self.assertNotIn("生命值",report["damage_log"])
        log.write_bytes(base + setting + sample + setting.replace(b"dealt=200",b"dealt=100"))
        engine.test5_last_run(folder, rules=True, report=report)
        self.assertIn("等待对局采样",report["damage_log"])
        self.assertNotIn("80.000",report["damage_log"])

    def test_alpha_only_reports_client_pid(self):
        folder = self.game / engine.ALPHA_SOLO
        folder.mkdir()
        log = folder / "bf1bot_test5.log"
        log.write_bytes(b"[pid=1] Alpha solo v1\n[pid=1] test5 AI summary: applied=38\n")
        self.assertIn("旧版日志", engine.test5_last_run(folder))
        with log.open("ab") as out:
            out.write(b"[pid=2] Alpha solo v2 stage=bootstrap\n")
        self.assertIn("引导进程", engine.test5_last_run(folder))
        with log.open("ab") as out:
            out.write(b"[pid=3] Alpha solo v2 stage=client\n[pid=3] test5 AI start 0.6.0\n"
                      b"[pid=3] Alpha solo v2 stage=module_loaded\n[pid=3] test5 AI summary: applied=36\n"
                      b"[pid=2] test5 AI summary: applied=38\n")
        self.assertIn("加载 36", engine.test5_last_run(folder))

    def test_alpha_native_changes_leave_old_optimization_settings_untouched(self):
        game = self.game
        setup = {"bf1_no_drm.exe": b"alpha host", "dinput8.dll": b"alpha dll", "bf1bot.dll": b"old",
                 "navigation.bf1pack": navigation_pack(3897), "2042LSX.dll": b"lsx",
                 "config.txt": b"[Player]\r\nName=PRIVATE\r\n[Bots]\r\nCount=63\r\nAimErrorPercent=140\r\n"
                               b"[Network]\r\nEnable60Hz=0\r\n[OfflineAI]\r\nEliteBots=1\r\nElitePerTeam=7\r\n"}
        for name, payload in setup.items():
            (game / name).write_bytes(payload)
        sha = lambda s: hashlib.sha256(s).hexdigest()
        with (patch.dict(compatibility.DLL_HASH, {engine.ALPHA: sha(b"alpha dll"), engine.TEST5: sha(b"old")}),
              patch.dict(compatibility.HOST_HASH, {engine.ALPHA: sha(b"alpha host"), engine.V04:sha(b"test5 host")}),
              patch.object(compatibility, "LSX_HASH", sha(b"lsx"))):
            httpd = self.serve(game_dir=str(game))
            state = self.request(httpd, "/api/state")
            self.assertEqual(state["compatibility"]["upstream"], engine.ALPHA)
            self.assertEqual(state["compatibility"]["mode"], "native")
            self.assertTrue(state["capabilities"]["launch"]["available"])
            self.assertFalse(state["capabilities"]["test5_ai"]["available"])
            self.assertFalse(state["capabilities"]["copy_proxy_dll"]["available"])
            cfg = state["config"]
            cfg["mod_config"].update(bots=75, AimErrorPercent=155, ElitePerTeam=1, Enable60Hz=True)
            request = {"game_dir": str(game), "config": cfg}
            result = self.request(httpd, "/api/game-dir/deploy", request)
            self.assertEqual(result["written"], ["config.txt"])
            self.assertEqual((game/"config.txt").read_bytes(), setup["config.txt"].replace(
                b"Count=63", b"Count=75").replace(b"=140", b"=155").replace(b"60Hz=0", b"60Hz=1"))
            (game / "bf1_no_drm.exe").write_bytes(b"test5 host")
            self.assertEqual(engine.resolve_compatibility(game)["state"], "host_mismatch")
            self.assertFalse(compatibility.installation_info(game)["test5_assets"])
            (game / "bf1_no_drm.exe").write_bytes(b"alpha host")
            (game / "2042LSX.dll").write_bytes(b"broken")
            self.assertEqual(engine.resolve_compatibility(game)["state"], "companion_mismatch")

    def test_native_mode_ignores_stale_patch_table_and_preserves_private_config(self):
        game = self.game
        dll, host, old = b"test4 fixture", b"native host", b"old module"
        original = ("; retain header\r\n[Player]\r\nName=PRIVATE\r\n[Match]\r\n Mode = Conquest0  ; mode\r\n"
                    "[Bots]\r\nCount=0\r\nBayonetCharge=on\r\nCombat=0\r\nFoo=Keep\r\n[Progression]\r\n"
                    "XPPerRank=10000\r\nMaxRank=100\r\n[Operations]\r\n"
                    + "".join(f"{k}=-1\r\n" for k in engine.OPERATIONS_PARAMETERS))
        files = {engine.PROXY_FILE: dll, "bf1bot.dll": old, engine.HOSTS[engine.V04]: host,
                 engine.NAV_FILE: navigation_pack(3853),
                 engine.HOSTS[engine.V03]: b"old host", "bf1bot_patch_version.txt": b"version_scheme=semver\nversion=0.5.21",
                 engine.TWEAK_FILE: (b"[elite_kits]\nenabled=1\n"
                                     b"classes=Sentry,SentrySMG,Flamethrower,AntiTank,Raider,Runner\n"),
                 engine.PATCH_FILE: b"stale data",
                 engine.MOD_FILE: original.encode("utf-16"),
                 engine.MAP_FILE: b"A  Rush0 1\r\nB;Conquest0;2\n"}
        for name, data in files.items():
            (game / name).write_bytes(data)
        sha = lambda data: hashlib.sha256(data).hexdigest()
        target = {"game_dir": str(game)}
        with (patch.dict(compatibility.DLL_HASH, {engine.TEST4: sha(dll), engine.V03: sha(old)}),
              patch.dict(compatibility.HOST_HASH, {engine.V04: sha(host)}),
              patch.object(engine, "_compile", side_effect=AssertionError("unexpected legacy table"))):
            httpd = self.serve(game_dir=str(game))
            state = self.request(httpd, "/api/state")
            self.assertEqual(state["config_source"], "game")
            self.assertEqual(state["compatibility"]["state"], "mixed_upstream")
            self.assertNotIn("PRIVATE", json.dumps(state))
            inspected = self.request(httpd, "/api/game-dir/inspect", target)
            self.assertIsNone(inspected["installed_version"])
            self.assertFalse(inspected["proxy_downgrade_blocked"])
            self.assertTrue(inspected["capabilities"]["launch"]["available"])
            self.assertEqual(inspected["native_config"], state["config"]["mod_config"])
            self.assertEqual(inspected["operations"], state["config"]["operations"])
            self.assertNotIn("PRIVATE", json.dumps(inspected))
            for key in ("copy_proxy_dll", "hooks", "log_sampling", "patch_table", "combat_observer", "conquest"):
                self.assertFalse(inspected["capabilities"][key]["available"])
                self.assertTrue(inspected["capabilities"][key]["reason"])
            cfg = state["config"]
            self.assertEqual(cfg["elite_kits"]["classes"], ",".join(engine.ELITE_CLASSES))
            self.assertEqual(engine.elite_launch_args(game), "")
            self.assertEqual(cfg["mod_config"]["match_mode"], "Conquest0")
            self.assertEqual(cfg["map_list"]["mode"], "Rush0")
            self.assertTrue(cfg["mod_config"]["bots_switches"]["BayonetCharge"])
            self.assertEqual(cfg["operations"], dict.fromkeys(engine.OPERATIONS_PARAMETERS, -1))
            self.assertEqual(self.request(httpd, "/api/game-dir/deploy", target | {"config": cfg})["written"], [])
            cfg["mod_config"].update(bots=91, match_mode="Breakthrough0", AimErrorPercent=300, UnlockAll=True,
                                     MaxVehicleCrewPerTeam=19, bots_switches=dict.fromkeys(engine.BOT_SWITCHES, True))
            cfg["operations"] = {k: 50 + i for i, k in enumerate(engine.OPERATIONS_PARAMETERS)}
            preview = self.request(httpd, "/api/preview", {"config": cfg})
            self.assertEqual(preview["row_count"], 0)
            self.assertIsNone(preview["cave_map"])
            self.assertIsNone(preview["diff"])
            self.assertNotIn(engine.PATCH_FILE, preview["files"])
            self.assertNotIn("Combat=", preview["files"][engine.MOD_FILE])
            result = self.request(httpd, "/api/game-dir/deploy", target | {"config": cfg})
            self.assertEqual(result["written"], [engine.MOD_FILE])
            expected = original.replace("Count=0", "Count=91").replace("Conquest0", "Breakthrough0")
            for k, v in cfg["operations"].items():
                expected = expected.replace(k + "=-1", f"{k}={v}")
            self.assertEqual((game / engine.MOD_FILE).read_bytes(), expected.encode("utf-16"))
            manifest = engine.read_json(game / engine.BACKUP_ROOT / result["backup_id"] / "manifest.json")
            self.assertEqual(manifest["identities"][0], dict(filename="dinput8.dll", kind=engine.TEST4, sha256=sha(dll)))
            self.assertEqual(manifest["identities"][1]["kind"], engine.V03)
            self.assertEqual(self.request(httpd, "/api/game-dir/vanilla")["identities"], manifest["identities"])
            history = self.request(httpd, "/api/game-dir/inspect", target)["backups"]
            self.assertEqual(history[0]["upstream"], engine.TEST4)
            with self.assertRaises(engine.ConfigError):
                engine.deploy_to_game_dir(cfg, game, {"copy_proxy_dll": True})
            with self.assertRaises(engine.ConfigError):
                engine.save_conquest_target(2500, game)
            (game / engine.HOSTS[engine.V04]).write_bytes(b"wrong version")
            with self.assertRaisesRegex(engine.ConfigError, "SHA-256"):
                engine.rollback_backup(game, result["backup_id"])
            self.assertEqual((game / engine.MOD_FILE).read_bytes(), expected.encode("utf-16"))
            (game / engine.HOSTS[engine.V04]).write_bytes(host)
            engine.rollback_backup(game, result["backup_id"])
            for name, content in files.items():
                self.assertEqual((game / name).read_bytes(), content)

    def test_test5_all_rule_fields_round_trip(self):
        values = {k: {"bool": True, "int": v.get("max"), "float": v.get("max"),
                      "enum": v.get("choices", [""])[-1]}[v["type"]] for k, v in engine.TEST5_RULES.items()}
        result = engine.parse_mod_config(engine.update_mod_config("[Bots]\nCount=87\n", values, upstream=engine.TEST5))
        self.assertEqual(result["bots"], 87)
        self.assertEqual({k: result[k] for k in values}, values)

    def test_test5_numeric_options_preserve_sparse_values_and_reject_invalid_steps(self):
        original = "[Bots]\r\nCount=87\r\n[OfflineAI]\r\nSupportRadius=18 ; comment\r\nFixedMG=1\r\n"
        updated = engine.update_mod_config(original, dict(SupportRadius=22.5, MortarDismount=2000,
            ExitEmpty=False, VaultStep=0.035, HealBelow=82), upstream=engine.TEST5)
        self.assertIn("SupportRadius=22.5 ; comment", updated)
        self.assertIn("ExitEmpty=0", updated)
        self.assertNotIn("TeamSupport=", updated)
        self.assertEqual(updated.count("[OfflineAI]"), 1)
        fields = engine.parse_mod_config(updated)
        self.assertEqual([fields[key] for key in ("MortarDismount","ExitEmpty","VaultStep","HealBelow","FixedMG")],
                         [2000, False, 0.035, 82, True])
        for key, val in (("VaultMax",2.813),("ThrowTargets",5),("SupportCooldown",119),("MortarCap",-1)):
            with self.assertRaises(engine.ConfigError):
                engine.update_mod_config(original, {key:val}, upstream=engine.TEST5)
        self.assertEqual(engine.update_mod_config(original,dict(HealBelow=76),upstream=engine.TEST4),original)

    def test_host_log_separates_rejected_writes_and_real_combat_samples(self):
        folder = self.game / engine.ALPHA_SERVER
        folder.mkdir()
        path = folder / "bf1bot_test5.log"
        prefix = "[pid=15] Alpha server v5 stage=server\n[pid=15] Alpha server v5 stage=module_loaded\n"
        fail = "[pid=15] patch 0x1321DD: cannot make pages writable (win32=5); nothing written\n"
        path.write_text(prefix+fail, encoding="ascii")
        report = {}
        self.assertIn("拒绝写入", engine.test5_last_run(folder, report=report))
        self.assertIn("未加载", report["damage_log"])
        active = ("[pid=15] solo tuning global=100 dealt=200 taken=60 bots=100 aim=250 boost=1\n"
                  "[pid=15] alpha5 host roster=1 damage=1 aim=1 seats=1 panel=1 giant=1\n")
        path.write_text(prefix+fail+prefix+active, encoding="ascii")
        dedicated = folder / "dedicated.log"
        stopped = "[BF1 Server 15] Runtime did not start. Check installation and navigation pack.\n"
        dedicated.write_text(stopped, encoding="ascii")
        self.assertIn("独立服启动失败", engine.test5_last_run(folder, report=report))
        self.assertIn("未进入地图", report["loadout_log"])
        dedicated.write_text(stopped.replace("15]", "14]"), encoding="ascii")
        self.assertIn("上次加载", engine.test5_last_run(folder))
        dedicated.write_text(stopped + "[BF1 Server 15] Server created: MP_Chateau\n", encoding="ascii")
        self.assertIn("巨兽上下车已加载", engine.test5_last_run(folder, rules=True, loadout=True, report=report))
        self.assertIn("等待对局采样", report["aim_log"])
        with path.open("a", encoding="ascii") as f:
            f.write("[pid=15] test5 perf roster bots=159 registered=159 samples=2\n"
                    "[pid=15] test5 perf roster bots=63 registered=63 samples=1\n"
                    "[pid=15] solo applied outgoing=1 incoming=1 bots=0 unmatched=0 last=40/80 "
                    "aim_native=2.5 aim_calls=6 adjusted=6 hit_calls=2 soldier=1 invalid=0 ready=0 firing=6 spread=6 "
                    "hp_samples=1 hp_down=1 hit=40/80 hp=100/20 taken_samples=1 taken_down=1 taken_hit=40/24 taken_hp=100/76\n"
                    "[pid=15] alpha5 behemoth action=12 confirmed=1\n")
        engine.test5_last_run(folder, report=report)
        self.assertIn("40 → 送入 80", report["damage_log"])
        self.assertIn("40 → 送入 24", report["damage_log"])
        self.assertIn("额外偏移 6 次", report["aim_log"])
        self.assertIn("尚无扳机回读记录", report["aim_log"])
        self.assertIn("旧组件缺少已部署换边", report["priority_log"])
        self.assertIn("巨兽下车已确认", report["rules_log"])
        self.assertIn("63 名人机，最高 159 名", report["rules_log"])
        self.assertIn("未加载", report["loadout_log"])
        with path.open("a", encoding="ascii") as f:
            f.write("[pid=15] team_hook=1 smoke_hook=1\n"
                    "[pid=15] alpha5 rules team=1 seats=1 drive=0 fixed=1 delay=500 grace=1000 respawn=10 smoke=1 reaction=400\n"
                    "[pid=15] test5 team from=1 to=2 before=32/32 swap=1 confirmed=1 step=0 squad=0\n"
                    "[pid=15] test5 team check target=2 actual=2 teams=32/32 confirmed=1\n"
                    "[pid=15] alpha5 sight trigger=22 types=1 clouds=3 crossed=15 smoke=5 first=4 pause=3 shotgun=2 rider=1 failed=1\n")
        engine.test5_last_run(folder,report=report)
        self.assertIn("已确认换边至队伍 2", report["priority_log"])
        self.assertIn("烟雾 5 次", report["aim_log"])
        self.assertIn("起爆 3 次，视线穿烟 15 次", report["aim_log"])
        self.assertIn("1 次松开扳机后回读失败", report["aim_log"])
        self.assertIn("人机额外重生等待 10 秒", report["rules_log"])
        flags = " loadout=1 cavalry=1 vehicles=1 names=1 smoke=1 reaction=350\n"
        path.write_text(prefix+active.rstrip()+flags+
                        "[pid=15] alpha5 player_elite stage=ready menu=0 simulation=1\n"
                        "[pid=15] alpha5 player_elite stage=simulation team=1 ready=0x1f rejected=0x0\n"
                        "[pid=15] test5 loadout v3: elite=1 limit=2 cooldown=65 weapons=1 gadgets=3\n"
                        "[pid=15] test5 loadout stage=tripwire_blocked slot=6\n"
                        "[pid=15] test5 elite team=1 bot=4 kit=Sentry stage=spawned\n"
                        "[pid=15] solo cavalry limit=2 horse=57 lag=210\n"
                        "[pid=15] solo rider peak=2 redirected=4 blocked=3 fire=12 lowered=5 delayed=2\n"
                        "[pid=15] test5 combat outgoing=7 incoming=8 bots=9 other=10\n", encoding="ascii")
        result = engine.test5_last_run(folder, loadout=True, rules=True, report=report)
        self.assertIn("精英与配装已加载", result)
        self.assertIn("已拦截绊雷", report["loadout_log"])
        self.assertIn("队伍 1 哨兵", report["loadout_log"])
        self.assertIn("主机队伍 1 已识别 5 个职业", report["loadout_log"])
        self.assertIn("拦下额外开火指令 3 次", report["cavalry_log"])
        self.assertIn("人机互伤 9 次", report["combat_log"])

    def test_loadout_report_uses_latest_settings_only(self):
        path = self.game / "bf1bot_test5.log"
        path.write_bytes(b"test5 AI start 1\ntest5 AI controls v2\ntest5 AI summary: applied=36\n"
                         b"test5_loadout installed=3 mask=1\ntest5 elite bot=2 kit=Raider stage=primary_verified\n"
                         b"test5 loadout v3: elite=1 limit=2 cooldown=90 weapons=1 gadgets=2\n"
                         b"test5 elite team=1 bot=3 kit=Sentry index=6 stage=selected\n")
        report = {}
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertIn("尚未核对",report["loadout_log"])
        with path.open("ab") as f:
            f.write(b"test5 elite bot=3 kit=Sentry stage=primary_verified\ntest5 loadout stage=filtered slot=0\n")
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertIn("尚未确认精英兵出场",report["loadout_log"])
        with path.open("ab") as f:
            f.write(b"test5 priority v4: mask=15\ntest5_priority installed=3\n"
                    b"test5 team from=1 to=2 before=32/32 swap=1 confirmed=0\n"
                    b"test5 elite team=2 bot=3 kit=Sentry stage=spawned\n"
                    b"test5 elite count active=0/1 pending=2 total=1/2\n")
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertIn("换边失败",report["priority_log"])
        self.assertIn("队伍 2 哨兵",report["loadout_log"])
        self.assertIn("队伍 2 有 1 人，待确认 2 人",report["loadout_log"])
        self.assertIn("累计确认出场 3 次",report["loadout_log"])
        with path.open("ab") as f:
            f.write(b"test5 team from=1 to=2 before=32/32 swap=1 confirmed=1 step=2 squad=4\n"
                    b"test5 team check target=2 actual=2 teams=32/32 confirmed=1\n"
                    b"test5 elite stage=world_reset\ntest5 elite count active=0/0 pending=0 total=0/0\n")
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertIn("已确认换边至队伍 2",report["priority_log"])
        self.assertNotIn("哨兵",report["loadout_log"])
        self.assertIn("累计确认出场 0 次",report["loadout_log"])
        self.assertIn("已筛除禁用候选",report["loadout_log"])
        with path.open("ab") as f:
            f.write(b"test5 elite mode=Breakthrough0\ntest5 elite team=1 bot=2 stage=submit result=5\n")
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertIn("行动模式",report["loadout_log"])
        self.assertIn("返回码 5",report["loadout_log"])
        with path.open("ab") as f:
            f.write(b"test5 elite team=2 bot=3 stage=submit result=0\n"
                    b"test5 elite count active=0/0 pending=1 total=0/0 accepted=1\n")
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertIn("等待确认角色出场",report["loadout_log"])
        self.assertNotIn("返回码",report["loadout_log"])
        with path.open("ab") as f:
            f.write(b"test5 elite team=2 bot=3 kit=Raider stage=spawned\n"
                    b"test5 elite count active=0/1 pending=0 total=0/1\n")
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertIn("队伍 2 为 1 次",report["loadout_log"])
        self.assertNotIn("等待确认角色出场",report["loadout_log"])
        with path.open("ab") as f:
            f.write(b"test5 elite stage=world_reset\ntest5 elite mode=Rush0\n"
                    b"test5 elite count active=0/0 pending=0 total=0/0\n")
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertIn("突袭",report["loadout_log"])
        self.assertNotIn("行动模式",report["loadout_log"])
        self.assertNotIn("已接受",report["loadout_log"])
        with path.open("ab") as f:
            f.write(b"test5 elite team=1 bot=5 kit=Runner index=11 stage=selected\n"
                    b"test5 elite bot=5 stage=build_rejected\n")
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertIn("已改回普通步兵",report["loadout_log"])
        self.assertIn("配装通过 0 次，部署获准 0 次",report["loadout_log"])
        with path.open("ab") as f:
            f.write(b"test5 elite bot=6 kit=Runner stage=primary_verified\n"
                    b"test5 elite team=1 bot=6 stage=role_restored\n"
                    b"test5 elite team=1 bot=6 stage=submit result=0\n"
                    b"test5 elite count active=0/0 pending=1 total=0/0 accepted=1\n")
        engine.test5_last_run(self.game, diy=True, loadout=True, report=report)
        self.assertNotIn("已改回普通步兵",report["loadout_log"])
        self.assertIn("配装通过 1 次，部署获准 1 次",report["loadout_log"])
        self.assertIn("累计确认出场 0 次",report["loadout_log"])

    def test_loadout_roundtrip_and_clear(self):
        original = "[Bots]\r\nCount=0\r\n[Player]\r\nName=private\r\n"
        values = dict(EliteBots=True, EliteMask=17, ElitePerTeam=2, EliteCooldown=90,
                      banned_weapons="A,U_B", banned_gadgets="C,D")
        updated = engine.update_mod_config(original, values, upstream=engine.TEST5)
        self.assertTrue(updated.startswith(original))
        parsed = engine.parse_mod_config(updated)
        self.assertEqual({k: parsed[k] for k in values}, values)
        cleared = engine.update_mod_config(updated, dict(banned_weapons="", EliteBots=False), upstream=engine.TEST5)
        self.assertIn("banned_weapons=\r\n", cleared)
        self.assertEqual(engine.parse_mod_config(cleared)["banned_gadgets"], "C,D")
        self.assertEqual(engine.update_mod_config(original, values, upstream=engine.TEST4), original)
        with self.assertRaises(engine.ConfigError):
            engine.update_mod_config(original, dict(banned_weapons="x\n[Bots]"), upstream=engine.TEST5)

    def test_test5_tuned_keeps_native_launch_and_separate_group_settings(self):
        game = self.game
        proxy = b"MZ dinput8 proxy attach patch summary: test5 AI start "
        native = b"[Bots]\r\nCount=87\r\n[Network]\r\nEnable60Hz=0\r\n"
        files = {"dinput8.dll": proxy, "bf1bot.dll": b"five", "2042LSX.dll": b"lsx",
                 "bf1_no_drm.exe": b"host", engine.NAV_FILE: navigation_pack(3897), engine.MOD_FILE: native,
                 engine.PATCH_FILE: b"legacy", "bf1bot_test5.log": b"test5 AI start 1\ntest5 AI summary: applied=36\n"}
        for name, data in files.items():
            (game / name).write_bytes(data)
        sha = lambda b: hashlib.sha256(b).hexdigest()
        with (patch.dict(compatibility.DLL_HASH, {engine.TEST5: sha(b"five")}),
              patch.dict(compatibility.HOST_HASH, {engine.V04: sha(b"host")}),
              patch.object(compatibility, "LSX_HASH", sha(b"lsx")),
              patch.object(engine, "_compile", side_effect=AssertionError("legacy compilation"))):
            httpd = self.serve(game_dir=str(game))
            target = {"game_dir": str(game)}
            result = self.request(httpd, "/api/game-dir/inspect", target)
            self.assertEqual(result["test5_last_run"], "上次加载 36 处")
            self.assertFalse(result["capabilities"]["patch_table"]["available"])
            self.assertTrue(all(result["capabilities"][k]["available"] for k in engine.TEST5_AI_FIELDS))
            self.assertEqual(engine.respawn_launch_args(game), "")
            changes = {name: i % 2 == 0 for i, name in enumerate(engine.TEST5_AI_FIELDS)}
            body = target | {"config": {"mod_config": changes}}
            preview = self.request(httpd, "/api/preview", body)
            self.assertEqual(set(preview["files"]), {engine.MOD_FILE})
            self.assertIn("TeamSupport=0", preview["files"][engine.MOD_FILE])
            deployed = self.request(httpd, "/api/game-dir/deploy", body)
            self.assertEqual(deployed["written"], [engine.MOD_FILE])
            loaded = engine.load_game_config(game)["config"]["mod_config"]
            self.assertEqual({k: loaded[k] for k in changes}, changes)
            self.assertEqual((game / engine.PATCH_FILE).read_bytes(), b"legacy")
            (game / "dinput8.dll").write_bytes(proxy + b"test5 AI controls v2 test5 loadout v3 test5 priority v4:")
            upgraded = {"bot_names": ["Alpha", "Beta", "alpha"], "mod_config": {"Squad": 0, "TeamPriority": True}}
            saved = engine.deploy_to_game_dir(upgraded, game, {"write_mod_config": True, "copy_proxy_dll": False})
            self.assertEqual(set(saved["written"]), {engine.NAME_FILE, engine.MOD_FILE})
            current = engine.load_game_config(game)["config"]
            self.assertEqual(current["bot_names"], ["Alpha", "Beta"])
            self.assertEqual(current["mod_config"]["Squad"], 0)
            self.assertIs(current["mod_config"]["TeamPriority"], True)
            engine.rollback_backup(game, saved["backup_id"])
            self.assertFalse((game / engine.NAME_FILE).exists())
            (game / "dinput8.dll").write_bytes(proxy + b"test5 AI controls v2 test5 loadout v3 test5 priority v4: test5 rules v5:")
            options = {"write_mod_config": True, "copy_proxy_dll": False}
            self.assertIn("等待本版首次加载", engine.inspect_game_dir(game)["test5_last_run"])
            preset = game / "old.json"
            preset.write_text(json.dumps(dict(name="legacy", description="", config={
                "rules": {"smoke_sight": True, "player_damage_dealt_percent": 150},
                "vehicle_claims": {"heavy_tank": 50}, "respawn": {"seconds": 5}})))
            self.assertEqual(engine._preset(preset, "user-legacy", False)["legacy_rules"],
                             dict(smoke_sight=True, player_damage_dealt_percent=150, heavy_tank=50, RespawnSeconds=5))
            migrated = engine.test5_legacy_rules(
                "[rules]\nfaction_weapons=loose\nban_medic=1\nclass_weight_medic=20\n"
                "[respawn]\nenabled=1\nseconds=5.0\napply_to_bots=0\n[vehicle_claims]\nheavy_tank=50\n")
            self.assertEqual(migrated, dict(faction_weapons="loose", class_weight_medic=0, RespawnEnabled=False,
                                             RespawnSeconds=5.0, heavy_tank=50))
            rules = dict(RespawnEnabled=True, RespawnSeconds=7.5, class_weight_medic=70, heavy_tank=0, faction_weapons="loose")
            engine.deploy_to_game_dir({"mod_config": rules}, game, options)
            engine.deploy_to_game_dir({"mod_config": {"stationary_aa": 0}}, game, options)
            loaded = engine.load_game_config(game)["config"]["mod_config"]
            self.assertEqual({k: loaded[k] for k in rules}, rules)
            self.assertEqual(loaded["stationary_aa"], 0)
            self.assertIn("-Server.SoldierRespawnTimeScale 0.5 ", engine.respawn_launch_args(game))
            with self.assertRaises(ValueError):
                engine.deploy_to_game_dir({"mod_config": dict.fromkeys(engine.CLASS_WEIGHTS, 0)}, game, options)
            (game / "dinput8.dll").write_bytes(proxy.split(b"test5")[0])
            self.assertEqual(engine.resolve_compatibility(game)["state"], "unsupported_layout")
            (game / "dinput8.dll").write_bytes(proxy)
            (game / engine.LSX_FILE).write_bytes(b"bad")
            self.assertEqual(engine.resolve_compatibility(game)["state"], "companion_mismatch")

    def test_test5_native_ai_preview_deploy_and_rollback(self):
        game = self.game
        original = ("[Player]\r\nName=Private\r\nUnlockAll=1\r\n[Bots]\r\nCount=87\r\n"
                    "ManualGroundRoute=1\r\n\r\n# network options\r\n[Network]\r\nEnable60Hz=0 ; default\r\n"
                    "[Operations]\r\nInitialTickets=500\r\n")
        files = {"dinput8.dll": b"five", "2042LSX.dll": b"lsx", "bf1_no_drm.exe": b"host",
                 engine.NAV_FILE: navigation_pack(3897), engine.MOD_FILE: original.encode("utf-16"),
                 engine.PATCH_FILE: b"stale patch", engine.LOG_FILE: b"old log"}
        for name, data in files.items():
            (game / name).write_bytes(data)
        sha = lambda b: hashlib.sha256(b).hexdigest()
        with (patch.dict(compatibility.DLL_HASH, {engine.TEST5: sha(b"five"), engine.TEST4: sha(b"four")}),
              patch.dict(compatibility.HOST_HASH, {engine.V04: sha(b"host")}),
              patch.object(compatibility, "LSX_HASH", sha(b"lsx")),
              patch.object(engine, "_compile", side_effect=AssertionError("legacy compilation"))):
            httpd = self.serve(game_dir=str(game))
            target = {"game_dir": str(game)}
            state = self.request(httpd, "/api/state")
            self.assertEqual(state["compatibility"]["upstream"], engine.TEST5)
            self.assertTrue(state["config"]["mod_config"]["UnlockAll"])
            self.assertFalse(state["config"]["mod_config"]["Enable60Hz"])
            self.assertNotIn("Private", json.dumps(state))
            self.assertIsNone(self.request(httpd, "/api/game-dir/inspect", target)["patch_log"])
            for key in (*engine.BOT_SWITCHES, *engine.MOD_FIELDS):
                self.assertTrue(state["capabilities"][key]["available"])
            for key in ("copy_proxy_dll", "hooks", "patch_table", "elite_kits", "oneclick"):
                self.assertFalse(state["capabilities"][key]["available"])
            fields = {"bots_switches": {k:i % 2 == 0 for i, k in enumerate(engine.BOT_SWITCHES)},
                      "Enable60Hz": True, "UnlockAll": False, "MaxVehicleCrewPerTeam": 6, "AimErrorPercent": 120}
            body = target | {"config":{"mod_config": fields}}
            preview = self.request(httpd, "/api/preview", body)
            self.assertEqual(preview["row_count"], 0)
            self.assertEqual(set(preview["files"]), {engine.MOD_FILE})
            self.assertIn("Enable60Hz=1", preview["files"][engine.MOD_FILE])
            result = self.request(httpd, "/api/game-dir/deploy", body)
            self.assertEqual(result["written"], [engine.MOD_FILE])
            text = (game / engine.MOD_FILE).read_bytes().decode("utf-16")
            self.assertIn("Enable60Hz=1 ; default", text)
            self.assertIn("ManualGroundRoute=1", text)
            self.assertIn("MaxVehicleCrewPerTeam=6\r\n\r\n# network options\r\n[Network]", text)
            self.assertIn("InitialTickets=500", text)
            self.assertEqual(engine.parse_mod_config(text), state["config"]["mod_config"] | fields)
            (game / engine.LSX_FILE).write_bytes(b"wrong")
            self.assertEqual(engine.resolve_compatibility(game)["state"], "companion_mismatch")
            with self.assertRaisesRegex(engine.ConfigError, "2042LSX"):
                engine.deploy_to_game_dir({}, game)
            (game / engine.LSX_FILE).write_bytes(b"lsx")
            (game / engine.PROXY_FILE).write_bytes(b"four")
            self.assertEqual(engine.resolve_compatibility(game)["state"], "navigation_mismatch")
            (game / engine.NAV_FILE).write_bytes(navigation_pack(3853))
            with self.assertRaisesRegex(engine.ConfigError, "身份"):
                engine.rollback_backup(game, result["backup_id"])
            (game / engine.PROXY_FILE).write_bytes(b"five")
            (game / engine.NAV_FILE).write_bytes(navigation_pack(3897))
            engine.rollback_backup(game, result["backup_id"])
            for name, content in files.items():
                self.assertEqual((game / name).read_bytes(), content, name)

    def test_gameplay_and_names_through_loopback_keep_private_bytes_local(self):
        httpd = self.serve(game_dir=str(self.game))
        path = self.game / engine.MOD_FILE
        original = ("; 注释\r\n[Player]\r\nName=PRIVATE-HANDLE\r\nEA_email=PRIVATE-MAIL\r\n"
                    "[Bots]\r\n Count = \"61\"  ; 数量\r\nEA_password=PRIVATE-PASS\r\nModProbe=PRIVATE-KEY\r\n")
        path.write_bytes(original.encode("utf-16"))
        names = self.request(httpd, "/api/names")["names"]
        self.assertGreaterEqual(len(names), 60)
        target = {"game_dir": str(self.game)}
        config = {"bot_names": ["蓝杉", "Lark", "lark"], "mod_config": {
            "AimErrorPercent": 375, "UnlockAll": True, "MaxVehicleCrewPerTeam": 5, "bots": 64,
            "bots_switches": {"Combat": True, "Mortars": False}}, "operations": {"InitialTickets": 620}}
        deploy = lambda c: self.request(httpd, "/api/game-dir/deploy",
                                       target | {"config": c, "write_mod_config": True})
        result = deploy(config)
        self.assertEqual((self.game/f"config.txt.{result['backup_id']}.bak").read_bytes(), original.encode("utf-16"))
        loaded = self.request(httpd, "/api/game-dir/load", target)
        self.assertEqual(loaded["config"]["bot_names"], ["蓝杉", "Lark"])
        self.assertEqual(loaded["config"]["mod_config"]["MaxVehicleCrewPerTeam"], 5)
        self.assertEqual(loaded["config"]["operations"]["InitialTickets"], 620)
        self.assertTrue(loaded["config"]["mod_config"]["UnlockAll"])
        updated = path.read_bytes().decode("utf-16")
        self.assertIn(' Count = "64"  ; 数量\r\n', updated)
        path.write_bytes(updated.replace("PRIVATE-PASS","PRIVATE-NEW").encode("utf-16"))
        self.assertNotIn("PRIVATE-", json.dumps([result,loaded,self.request(httpd,"/api/state"),
                                                self.request(httpd,"/api/game-dir/inspect",target)]))
        deploy(next(p["config"] for p in engine.list_presets() if p["id"]=="stock_gameplay"))
        self.assertEqual(path.read_bytes(),original.replace("PRIVATE-PASS","PRIVATE-NEW").encode("utf-16"))
        logs = b"".join(p.read_bytes() for p in (self.root/"logs").rglob("*") if p.is_file())
        self.assertNotIn(b"PRIVATE-", logs)

    def test_stock_scene_restores_whitelist_then_applies_native_edits(self):
        httpd = self.serve(game_dir=str(self.game))
        path = self.game / engine.MOD_FILE
        path.write_bytes(b"[Player]\r\nName=PRIVATE\r\n[Bots]\r\nCount=17\r\nSupport=1\r\n[Operations]\r\nInitialTickets=420\r\n")
        def deploy(config, restore):
            self.request(httpd, "/api/game-dir/deploy", dict(game_dir=str(self.game), config=config,
                         write_mod_config=True, restore_gameplay=restore))
        deploy({"mod_config":{"bots_switches":{"Support":False}}}, False)
        original = {"rules":{"upstream_only":True}, "mod_config":{"bots":41}}
        deploy(original, True)
        self.assertEqual(path.read_bytes(), b"[Player]\r\nName=PRIVATE\r\n[Bots]\r\nCount=41\r\nSupport=1\r\n[Operations]\r\nInitialTickets=420\r\n")
        deploy({"rules":{"upstream_only":True}, "mod_config":{"bots_switches":{"Support":False}}}, False)
        self.assertIn(b"Count=41\r\nSupport=0", path.read_bytes())
        inspection = self.request(httpd, "/api/game-dir/inspect", {"game_dir":str(self.game)})
        self.assertIs(inspection["native_switches"]["Support"], False)
        self.assertNotIn("PRIVATE", json.dumps(inspection))

    def test_stock_mode_skips_auto_elite_and_round_respawn_arguments(self):
        config = {"rules":{"upstream_only":True}, "elite_kits":{"enabled":True, "player_enabled":True},
                  "respawn":{"enabled":True, "seconds":5, "apply_to_bots":True}}
        engine.deploy_to_game_dir(config, self.game)
        self.assertEqual(engine.launch_selection(self.game, "auto"), (None, ""))

    def test_legacy_state_reads_installed_configuration_without_writing_it(self):
        # Earlier releases stored only game_dir, even after deploying both elite switches.
        self.state_path.write_text(json.dumps({"game_dir": str(self.game)}), encoding="utf-8")
        engine.deploy_to_game_dir({"elite_kits": {"enabled": True, "player_enabled": True}}, self.game)
        (self.game / engine.MOD_FILE).write_bytes(b"\xef\xbb\xbf; original\r\n[Bots]\r\nCount=73\r\nunknown=\xff\r\n")
        before = {p: p.read_bytes() for p in self.game.rglob("*") if p.is_file()}
        httpd = self.serve()
        state = self.request(httpd, "/api/state")
        self.assertEqual((state["config_dir"], state["config_source"], state["load_error"]), ("files", "game", None))
        self.assertTrue(state["config"]["elite_kits"]["enabled"])
        self.assertTrue(state["config"]["elite_kits"]["player_enabled"])
        self.assertEqual(state["config"]["mod_config"]["bots"], 73)
        self.request(httpd, "/api/game-dir/inspect", {"game_dir": str(self.game)})
        self.assertEqual(before, {p: p.read_bytes() for p in self.game.rglob("*") if p.is_file()})
        self.assertEqual(json.loads(self.state_path.read_text()), {"game_dir": str(self.game)})

    def test_deploy_save_package_and_manual_load_restore_the_chosen_source(self):
        httpd = self.serve()
        target = {"game_dir": str(self.game)}
        self.assertEqual(self.request(httpd, "/api/state")["config_source"], "repo")
        deployed = self.request(httpd, "/api/game-dir/deploy", target | {"config": {"elite_kits": {"player_enabled": True}}})
        self.assertTrue(deployed["elite_profile"]["enabled"])
        self.assertFalse(deployed["elite_profile"]["ready"])
        self.assertEqual(self.request(self.serve(), "/api/state")["config_source"], "game")
        self.request(httpd, "/api/save-repo", {"config": {}})
        self.request(httpd, "/api/game-dir/inspect", target)
        package = self.request(self.serve(), "/api/state")
        self.assertEqual(package["config_source"], "repo")
        self.assertFalse(package["config"]["elite_kits"]["player_enabled"])
        self.assertTrue(self.request(httpd, "/api/game-dir/load", target)["config"]["elite_kits"]["player_enabled"])
        reopened = self.request(self.serve(), "/api/state")
        self.assertEqual(reopened["config_source"], "game")
        self.assertTrue(reopened["config"]["elite_kits"]["player_enabled"])
        other = self.root / "另一套安装"
        other.mkdir()
        fresh = self.request(self.serve(game_dir=other), "/api/state")
        self.assertEqual((fresh["game_dir"], fresh["config_source"], fresh["load_error"]), (str(other), "repo", None))

    def test_unreadable_install_falls_back_visibly_and_can_recover(self):
        httpd = self.serve()
        target = {"game_dir": str(self.game)}
        self.request(httpd, "/api/game-dir/deploy", target | {"config": {"elite_kits": {"enabled": True}}})
        patches = self.game / engine.PATCH_FILE
        original = patches.read_bytes()
        patches.write_bytes(b"malformed patch\n")
        failed = self.request(httpd, "/api/state")
        self.assertEqual(failed["config_source"], "repo")
        self.assertIn("游戏目录配置读取失败", failed["load_error"])
        self.assertEqual(patches.read_bytes(), b"malformed patch\n")
        patches.write_bytes(original)
        restored = self.request(httpd, "/api/state")
        self.assertEqual((restored["config_source"], restored["load_error"]), ("game", None))
        self.assertTrue(restored["config"]["elite_kits"]["enabled"])

    def test_rollback_to_uninstalled_configuration_remembers_package_source(self):
        httpd = self.serve()
        target = {"game_dir": str(self.game)}
        deployment = self.request(httpd, "/api/game-dir/deploy", target | {"config": {}})
        self.request(httpd, "/api/game-dir/rollback", target | {"backup_id": deployment["backup_id"]})
        state = self.request(self.serve(), "/api/state")
        self.assertEqual((state["config_source"], state["load_error"]), ("repo", None))
        self.assertFalse((self.game / engine.PATCH_FILE).exists())

    def test_occupied_port_prints_the_new_url_and_release(self):
        old = self.serve()
        port = old.server_address[1]
        new = server.create_server(port, state_path=self.state_path, log_dir=self.root / "logs")
        self.addCleanup(new.server_close)
        self.assertNotEqual(new.server_address[1], port)
        output = io.StringIO()
        with patch.object(server, "create_server", return_value=new), patch.object(new, "serve_forever"), redirect_stdout(output):
            server.main(["--port", str(port), "--no-browser", "--game-dir", str(self.game)])
        self.assertIn(f"BF1BOT GUI: http://{new.authority}/", output.getvalue())
        self.assertIn(engine.RELEASE_VERSION, output.getvalue())
        self.assertIn(f"端口 {port} 已被占用", output.getvalue())
