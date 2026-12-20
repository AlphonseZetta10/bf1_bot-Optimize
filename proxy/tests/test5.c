/* Test the compiled offline mod settings against a non-executed image.
   Optionally pass the original image and independently computed expected bytes. */
#include "../proxy.c"
/* Historical MSK byte-layout tests. Live v0.5 uses the read-only host path. */
#include "../alpha5_layout.inc"
#include <assert.h>

static size_t SAMPLE_SIZE = 0x33eb0c;
static void read_image(const char *path, BYTE *dest) {
  FILE *f = fopen(path, "rb");
  assert(f && fread(dest, 1, SAMPLE_SIZE, f) == SAMPLE_SIZE && fgetc(f) == EOF);
  assert(!fclose(f));
}

static float scalar(BYTE *image, DWORD after) {
  int32_t disp;
  float value;
  memcpy(&disp, image + after - 4, 4);
  memcpy(&value, image + after + disp, 4);
  return value;
}

static int int_at(BYTE *image, DWORD site) {
  int result;
  memcpy(&result, image + site, 4);
  return result;
}

static void custom(BYTE *image, BYTE *original, WCHAR *config) {
  const WCHAR values[] =
    L"ThrowRange=48\0ThrowTargets=3\0ThrowSingle=1.25\0ThrowDense=0.33\0ThrowPrepare=28\0ThrowRecovery=450\0"
    L"HealBelow=89\0SupportRadius=23.5\0AmmoBelow=25\0SupportCooldown=360\0SupportHeight=3.5\0"
    L"MortarCap=3\0MortarDismount=1200\0MortarFail=2000\0MortarPoll=70\0MortarPost=114\0MortarRetry=78\0"
    L"ExitEmpty=0\0VaultMin=0.32\0VaultMax=3.15\0VaultSuccess=50\0VaultFail=18\0VaultProbe=12\0VaultStep=0.035\0";
  assert(WritePrivateProfileSectionW(L"OfflineAI", values, config));
  memcpy(image, original, SAMPLE_SIZE);
  image[MSK_SITE(0xf807c,0xf855c,0x133a78)] ^= 1;
  assert(!apply_test5((HMODULE)image, SAMPLE_SIZE, config));
  image[MSK_SITE(0xf807c,0xf855c,0x133a78)] ^= 1;
  assert(!memcmp(image, original, SAMPLE_SIZE));
  assert(apply_test5((HMODULE)image, SAMPLE_SIZE, config));
  assert(scalar(image,MSK_SITE(0xf6ab4,0xf6f94,0x1321e4))==48 && scalar(image,MSK_SITE(0xf6d7a,0xf725a,0x1324aa))==48 && image[MSK_SITE(0xf6e0d,0xf72ed,0x13253d)]==3);
  assert(scalar(image,MSK_SITE(0xf6e38,0xf7318,0x132568))==1.25f && scalar(image,MSK_SITE(0xf6e2e,0xf730e,0x13255e))==0.33f);
  assert(image[MSK_SITE(0xf6b39,0xf7019,0x132269)]==28 && image[MSK_SITE(0xf67cd,0xf6cad,0x131efd)]==28 && image[MSK_SITE(0xf6a7b,0xf6f5b,0x1321ab)]==28 && int_at(image,MSK_SITE(0xf7204,0xf76e4,0x132934))==450);
  assert(scalar(image,MSK_SITE(0xf42f0,0xf47d0,0x12fa30))==89 && scalar(image,MSK_SITE(0xf432e,0xf480e,0x12fa6e))==23.5f && scalar(image,MSK_SITE(0xf429a,0xf477a,0x12f9db))==3.5f);
  assert(image[MSK_SITE(0xf4315,0xf47f5,0x12fa55)]==25 && int_at(image,MSK_SITE(0xf4e27,0xf5307,0x130561))==360);
  assert(image[MSK_SITE(0x14c3fd,0x14c8dd,0x18a51c)]==3 && image[MSK_SITE(0x14c9d3,0x14ceb3,0x18aadd)]==3 && image[MSK_SITE(0x14c9dc,0x14cebc,0x18aae6)]==3);
  assert(int_at(image,MSK_SITE(0x14db13,0x14dff3,0x18bc13))==1200 && int_at(image,MSK_SITE(0x14c258,0x14c738,0x18a387))==2000);
  assert(image[MSK_SITE(0x14c2bc,0x14c79c,0x18a3e0)]==70 && image[MSK_SITE(0x14d8a1,0x14dd81,0x18b9a1)]==114 && image[MSK_SITE(0x14e18a,0x14e66a,0x18c28a)]==78);
  assert(!memcmp(image+MSK_SITE(0x14d8e6,0x14ddc6,0x18b9e6), original+MSK_SITE(0x14d8e6,0x14ddc6,0x18b9e6), 15));
  assert(scalar(image,MSK_SITE(0xf84b5,0xf8995,0x133be5))==0.32f && scalar(image,MSK_SITE(0xf84c3,0xf89a3,0x133bf3))==3.15f);
  assert(image[MSK_SITE(0xf9e25,0xfa305,0x135590)]==50 && image[MSK_SITE(0xe4085,0xe4565,0x11e965)]==18 && image[MSK_SITE(0xfac1b,0xfb0fb,0x136406)]==12);
  assert(scalar(image,MSK_SITE(0xf9a8a,0xf9f6a,0x1351c0))==0.035f && scalar(image,MSK_SITE(0xf9aab,0xf9f8b,0x13521f))==0.035f);
  assert(!memcmp(image+0x250000, original+0x250000, SAMPLE_SIZE-0x250000));
  memcpy(image,original,SAMPLE_SIZE);
  assert(WritePrivateProfileStringW(L"OfflineAI",L"ThrowTargets",L"5",config));
  assert(!apply_test5((HMODULE)image, SAMPLE_SIZE, config) && !memcmp(image,original,SAMPLE_SIZE));
}

static void loadout(BYTE *image,BYTE *original,WCHAR *config,bool sample) {
  assert(WritePrivateProfileSectionW(L"OfflineAI",
    L"EliteBots=1\0EliteMask=1\0ElitePerTeam=1\0EliteCooldown=80\0banned_weapons=BadGun\0banned_gadgets=U_BadKit\0",config));
  memcpy(image,original,SAMPLE_SIZE);
  if (!sample) for (unsigned i=0;i<ARRAYSIZE(t5_loadout_hooks);i++) {
    GameplayHook *hook=t5_loadout_hooks+i;
    memcpy(image+hook->rva,hook->expect,hook->len);
  }
  image[MSK_SITE(0xab4e9,0xab9c9,0xe56a4)]^=1;
  assert(!test5_loadout_start((Addr)image,config));
  assert(image[MSK_SITE(0xaafa1,0xab481,0xe5130)]==0x8b && image[MSK_SITE(0xabfec,0xac4cc,0xe61d0)]==0x41);
  image[MSK_SITE(0xab4e9,0xab9c9,0xe56a4)]^=1;
  assert(test5_loadout_start((Addr)image,config));
  assert(image[MSK_SITE(0xaafa1,0xab481,0xe5130)]==0xe9 && image[MSK_SITE(0xab4e9,0xab9c9,0xe56a4)]==0xe9 && image[MSK_SITE(0xabfec,0xac4cc,0xe61d0)]==0xe9);
  static Addr players[3][1024];
  Addr p=(Addr)players[0],q=(Addr)players[1],human=(Addr)players[2];
  for (int i=0;i<3;i++) {
    players[i][7]=i==2 ? 42 : UINT64_C(0x4246314400000001)+i;
    players[i][0x1c30/8]=UINT64_C(1)<<32;
  }
  Addr items[]={1}, slot[5]={[4]=(Addr)items}, list[]={UINT64_C(1)<<32,(Addr)slot};
  Addr group[3]={[2]=(Addr)(list+1)};
  Addr kit[12]={[2]=(Addr)"Gameplay/Kits/UKSentry",[6]=(Addr)group};
  Addr teams[13]={[0]=UINT64_C(12)<<32,[7]=(Addr)kit}, rows=(Addr)(teams+1);
  assert(t5_choose(human,2,rows,2)==2);
  assert(t5_choose(p,0,rows,0)==0); /* Only the deployment permission reserves. */
  t5_elites[0][0]=(T5Elite){.player=p,.bot=0};
  T5KitBuild build={.player=p,.bot=0};
  t5_building=&build;
  assert(t5_choose(p,0,rows,0)==0x106);
  assert(t5_choose(q,1,rows,1)==1);
  assert(t5_choose(p,0,rows,1)==0x106 && t5_choose(q,1,rows,1)==1);
  t5_building=NULL;
  t5_elites[0][0]=(T5Elite){0};
  Addr bad[3]={[2]=(Addr)"Gameplay/BadGun/U_A"},good[3]={[2]=(Addr)"Gameplay/Good/U_B"};
  Addr tool[3]={[2]=(Addr)"Gameplay/Gadget/U_BadKit"};
  Addr pool[]={ (Addr)bad,(Addr)good,(Addr)tool };
  T5Pool src={.bot=1,.entries=(Addr)pool,.count=3}, test=src;
  t5_filter(human,1,0,&test);
  assert(test.count==3 && test.entries==(Addr)pool);
  t5_filter(q,1,0,&test);
  assert(test.count==2 && spot_ptr(test.entries)==(Addr)good && pool[0]==(Addr)bad);
  test=src;
  t5_filter(q,1,2,&test);
  assert(test.count==2 && spot_ptr(test.entries)==(Addr)bad);
  Addr result[12]={[1]=(Addr)bad};
  assert(!t5_confirm(q,1,(Addr)result,(Addr)(result+12)));
  assert(t5_choose(q,1,rows,1)==2);
  result[1]=(Addr)good;
  assert(t5_confirm(q,1,(Addr)result,(Addr)(result+12)));
  assert(WritePrivateProfileSectionW(L"OfflineAI",L"EliteBots=0\0banned_weapons=\0banned_gadgets=\0",config));
  /* Exercise the mtime gate even on a coarsely timestamped temp volume. */
  t5_modified.dwLowDateTime ^= 1;
  t5_next_read=0;
  assert(t5_choose(q,1,rows,2)==2);
  assert(!weapon_count && !gadget_count && !elite_mask);
  assert(WritePrivateProfileSectionW(L"OfflineAI",
    L"class_weight_assault=0\0class_weight_support=100\0class_weight_medic=0\0class_weight_scout=0\0"
    L"faction_weapons=strict\0prefer_ammo_crate=1\0prefer_smoke_grenade=100\0",config));
  for (int i=1;i<=4;i++) teams[i]=(Addr)kit;
  t5_modified.dwLowDateTime^=1;
  t5_next_read=0;
  assert(t5_choose(q,1,rows,0)==2 && t5_plan[1].smoke);
  assert(t5_choose(human,2,rows,0)==0);
  bad[2]=(Addr)"Gameplay/X/U_Bergmann1915MG";
  good[2]=(Addr)"Gameplay/X/U_BrowningM1917";
  test=src;
  t5_filter(q,2,0,&test);
  assert(test.count==1 && spot_ptr(test.entries)==(Addr)good);
  tool[2]=(Addr)"Gameplay/X/U_AmmoCrate";
  test=src;
  t5_filter(q,2,2,&test);
  assert(test.count==1 && spot_ptr(test.entries)==(Addr)tool);
  assert(WritePrivateProfileStringW(L"OfflineAI",L"banned_gadgets",L"U_AmmoCrate",config));
  t5_modified.dwLowDateTime^=1;
  t5_next_read=0;
  assert(t5_choose(q,1,rows,1)==2);
  test=src;
  t5_filter(q,2,2,&test);
  assert(test.count==2 && spot_ptr(test.entries)==(Addr)bad);
}

static void rules(BYTE *image,BYTE *original,WCHAR *config,bool sample) {
  assert(WritePrivateProfileSectionW(L"OfflineAI",
    L"shotgun_reaction_ms=200\0smoke_sight=1\0OpsCrowding=1\0aa_acquisition_m=800\0enable_bl9_howitzer=1\0fixed_aa_pause_ticks=24\0bot_extra_seconds=10\0vehicle_spawn_grace_ms=5000\0observe_combat=1\0player_damage_dealt_percent=150\0player_damage_taken_percent=50\0ai_damage_percent=75\0heavy_tank=0\0stationary_aa=0\0aim_accuracy_pct=65\0use_frequency_pct=150\0GlobalDriver=1\0",config));
  memcpy(image,original,SAMPLE_SIZE);
  if (!sample) for (unsigned i=0;i<ARRAYSIZE(t5_rule_hooks);i++) {
    GameplayHook *h=t5_rule_hooks+i;
    memcpy(image+h->rva,h->expect,h->len);
  }
  if (!sample) memcpy(image+MSK_SITE(0x1313ac,0x13188c,0x16ec25),"\xf3\x41\x0f\x59\xce\xf3\x41\x0f\x59\xc7",10);
  assert(apply_test5((HMODULE)image,SAMPLE_SIZE,config));
  image[MSK_SITE(0x14dce2,0x14e1c2,0x18bde2)]^=1;
  assert(!test5_rules_start((Addr)image,config) && image[MSK_SITE(0xa8f44,0xa9424,0xe3134)]==0x4c);
  image[MSK_SITE(0x14dce2,0x14e1c2,0x18bde2)]^=1;
  assert(test5_rules_start((Addr)image,config));
  assert(t5_features==(T5_CLAIM|T5_FIXED|T5_SPREAD|T5_HIT|T5_WAIT|T5_AA|T5_BL9|T5_AIR|T5_OPS|T5_SIGHT|T5_SMOKE|(alpha_ai ? T5_SOLO : 0)));
  assert(aa_pause_ticks==24);
  assert(fixed_frequency==150 && mortar_accuracy==65 && t5_global_driver);
  for (unsigned i=0;i<ARRAYSIZE(t5_rule_hooks);i++) {
    GameplayHook *h=t5_rule_hooks+i;
    if (h->feature&t5_features) assert(image[h->rva]==0xe9);
    else assert(h->feature==T5_SOLO && !memcmp(image+h->rva,h->expect,h->len));
  }
  assert(!t5_allowed(CLAIM_AA,1,42,0,true) && t5_allowed(CLAIM_MG,1,42,0,true));
  assert(!t5_allowed(CLAIM_HEAVY,2,42,0,true) && t5_allowed(CLAIM_HORSE,2,42,0,true));
  puts("test5: rule entry points, class weights, faction, preference and ban precedence passed");
}

#include "test5_priority.inc"

static void alpha_launch_policy(void) {
  assert(SetEnvironmentVariableW(L"BF1BOT_ALPHA_BASELINE",L"1"));
  alpha_phase=ALPHA_GAME;
  assert(!alpha_baseline());
  alpha_ai=true;
  assert(alpha_baseline());
  alpha_phase=ALPHA_BOOT;
  assert(!alpha_baseline());
  alpha_phase=ALPHA_GAME;
  assert(SetEnvironmentVariableW(L"BF1BOT_ALPHA_BASELINE",L"11") && !alpha_baseline());
  assert(SetEnvironmentVariableW(L"BF1BOT_ALPHA_BASELINE",NULL) && !alpha_baseline());
  alpha_ai=false;
  alpha_phase=ALPHA_REJECT;
#define SOLO_EXE L"F:\\Game root\\BF1BOT_Alpha_Solo\\bf1_no_drm.exe"
#define SOLO_CMD L"\"" SOLO_EXE L"\""
  assert(alpha_command(SOLO_EXE,SOLO_CMD,L"1")==ALPHA_BOOT);
#define LAN_ARGS L" -Server.OutgoingFrequency 30 -Server.OutgoingRate 3276800 -Client.IncomingFrequency 30 -Client.IncomingRate 3276800 -Server.OutgoingHighFrequencyCap 30 -Server.OutgoingHighFrequency 30 -SyncedBFSettings.IsRanked true -Online.ClientIsPresenceEnabled false -Online.ServerIsPresenceEnabled false -Online.Backend Backend_Lan -Game.MaxPlayerCount 255 -Game.MaxSpectatorCount 0 -Network.MaxClientCount 255 -Game.DefaultLayerInclusion GameMode=Breakthrough0"
  assert(alpha_command(SOLO_EXE,SOLO_CMD LAN_ARGS,L"1")==ALPHA_GAME);
#define JOBS L" -Thread.ProcessorCount 12 -Thread.MaxProcessorCount 12 -Thread.MinFreeProcessorCount 0"
  assert(alpha_command(SOLO_EXE,SOLO_CMD JOBS,L"1")==ALPHA_BOOT);
  assert(alpha_command(SOLO_EXE,SOLO_CMD JOBS LAN_ARGS,L"1")==ALPHA_GAME);
  assert(!alpha_command(SOLO_EXE,SOLO_CMD JOBS JOBS LAN_ARGS,L"1"));
  assert(!alpha_command(SOLO_EXE,SOLO_CMD JOBS LAN_ARGS L" -Client.ServerIp 192.168.1.2:25200",L"1"));
  assert(!alpha_command(SOLO_EXE,SOLO_CMD L" -Thread.ProcessorCount 12 -Thread.MaxProcessorCount 24 -Thread.MinFreeProcessorCount 0",L"1"));
  assert(!alpha_command(SOLO_EXE,SOLO_CMD L" -Thread.ProcessorCount 99",L"1"));
#define SERVER_EXE L"F:\\Game root\\BF1BOT_Alpha_Server\\bf1_no_drm.exe"
#define SERVER_CMD L"\"" SERVER_EXE L"\" -server"
  assert(!alpha_command(SERVER_EXE,SERVER_CMD,L"1"));
  alpha_server=true;
  assert(alpha_command(SERVER_EXE,SERVER_CMD,L"1")==ALPHA_SERVER);
  assert(alpha_command(SERVER_EXE,SERVER_CMD L" -dataPath \"ModData/Local Mod\"" JOBS LAN_ARGS,L"1")==ALPHA_SERVER);
  assert(!alpha_command(SOLO_EXE,SOLO_CMD L" -server",L"1"));
  assert(!alpha_command(SERVER_EXE,SERVER_CMD L" -Client.ServerIp 10.0.0.1:25200",L"1"));
  assert(!alpha_command(SERVER_EXE,SERVER_CMD L" -server",L"1"));
  assert(!alpha_command(SERVER_EXE,SERVER_CMD L"x",L"1"));
  assert(!alpha_command(SERVER_EXE,L"\"" SERVER_EXE L"\"" LAN_ARGS,L"1"));
  assert(!alpha_command(SERVER_EXE,SERVER_CMD,L""));
  alpha_server=false;
#define EXTRA L" -Network.UseFrameManager true -Client.IncomingHighFrequencyRate 3276800 -Server.OutgoingHighFrequencyRate 3276800 -SyncedBFSettings.EnableMapVoting false -SyncedGame.AllowClientSideDamageArbitration false -BFServer.NoInteractivityTimeoutTime 0 -BFServer.NoInteractivityPreroundTimeoutTime 0"
#define CLIENT_EXE L"F:\\Game root\\BF1BOT_Alpha_Client\\bf1_no_drm.exe"
#define CLIENT_CMD L"\"" CLIENT_EXE L"\""
#define JOIN L" -Client.ServerIp 127.0.0.1:25200"
  assert(alpha_command(SOLO_EXE,SOLO_CMD LAN_ARGS EXTRA,L"1")==ALPHA_GAME);
  assert(!alpha_command(CLIENT_EXE,CLIENT_CMD JOIN,L"1"));
  alpha_client=true;
  assert(alpha_command(CLIENT_EXE,CLIENT_CMD JOIN,L"1")==ALPHA_BOOT);
  assert(alpha_command(CLIENT_EXE,CLIENT_CMD JOIN LAN_ARGS EXTRA,L"1")==ALPHA_GAME);
  assert(alpha_command(CLIENT_EXE,CLIENT_CMD LAN_ARGS,L"1")==ALPHA_GAME);
  assert(alpha_command(CLIENT_EXE,CLIENT_CMD L" -server" EXTRA LAN_ARGS,L"1")==ALPHA_SERVER);
  assert(!alpha_command(CLIENT_EXE,CLIENT_CMD L" -server" JOIN,L"1"));
  assert(!alpha_command(CLIENT_EXE,CLIENT_CMD JOIN JOIN,L"1"));
  assert(!alpha_command(CLIENT_EXE,CLIENT_CMD LAN_ARGS L" -SyncedGame.AllowClientSideDamageArbitration true",L"1"));
  assert(!alpha_command(SOLO_EXE,SOLO_CMD LAN_ARGS,L"1"));
  alpha_client=false;
#undef JOIN
#undef CLIENT_CMD
#undef CLIENT_EXE
#undef EXTRA
#undef SERVER_EXE
#undef SERVER_CMD
#undef JOBS
  assert(alpha_command(SOLO_EXE,SOLO_CMD L" -dataPath \"ModData/Local Mod\"" LAN_ARGS,L"1")==ALPHA_GAME);
  assert(!alpha_command(SOLO_EXE,SOLO_CMD LAN_ARGS L" -Client.ServerIp 192.168.124.7:25200",L"1"));
  assert(!alpha_command(SOLO_EXE,SOLO_CMD LAN_ARGS,L""));
  assert(!alpha_command(SOLO_EXE,SOLO_CMD L" -Server.OutgoingFrequency 60 -Online.Backend Other",L"1"));
#undef LAN_ARGS
  assert(alpha_command(SOLO_EXE,SOLO_CMD L" -dataPath \"ModData/Local Mod\" -Server.SoldierRespawnTimeScale 0.333333333333 -SyncedGame.ManDownTimeModifier 0.172413793103",L"1"));
  assert(!alpha_command(SOLO_EXE,SOLO_CMD,L""));
  assert(!alpha_command(SOLO_EXE,SOLO_CMD L" -Client.ServerIp 192.168.1.2:25200",L"1"));
  assert(!alpha_command(SOLO_EXE,SOLO_CMD L" -unknown 1",L"1"));
  assert(!alpha_command(L"F:\\Game root\\bf1_no_drm.exe",L"\"F:\\Game root\\bf1_no_drm.exe\"",L"1"));
#undef SOLO_CMD
#undef SOLO_EXE
}

int main(int argc, char **argv) {
  alpha_launch_policy();
  if (argc==4 && (!strcmp(argv[3],"--alpha") || !strcmp(argv[3],"--alpha5"))) {
    alpha_ai=true;
    alpha5=!strcmp(argv[3],"--alpha5");
    SAMPLE_SIZE=alpha5 ? 0x3b7000 : 0x340160;
    --argc;
  }
  BYTE *image = VirtualAlloc(NULL, SAMPLE_SIZE, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
  BYTE *original = calloc(1, SAMPLE_SIZE), *expected = calloc(1, SAMPLE_SIZE);
  assert(image && original && expected);
  if (argc == 3) {
    read_image(argv[1], original);
    read_image(argv[2], expected);
    if (alpha5) {
      const DWORD anchors[]={0x6ce3f,0x41780,0xe788e};
      for (unsigned i=0;i<ARRAYSIZE(anchors);i++) {
        original[anchors[i]]^=1;
        assert(!alpha5_layout((Addr)original));
        original[anchors[i]]^=1;
      }
      assert(!alpha_layout((Addr)original));
      assert(alpha5_layout((Addr)original));
      puts("Alpha v0.5 solo: launch policy, aim scalar, 33 hooks and mismatch rejection passed");
    } else if (alpha_ai) {
      original[0x5045f]^=1;
      assert(!alpha_layout((Addr)original));
      original[0x5045f]^=1;
      original[0x38510]^=1;
      assert(!alpha_layout((Addr)original));
      original[0x38510]^=1;
      original[0xad7e7]^=1;
      assert(!alpha_layout((Addr)original));
      original[0xad7e7]^=1;
      assert(alpha_layout((Addr)original));
      puts("Alpha solo: launch policy, aim scalar, 33 hooks and mismatch rejection passed");
    }
  } else {
    assert(argc == 1);
    for (int i=0; i<4; ++i) {
      const DWORD slots[] = {MSK_SITE(0xf6704,0xf6be4,0x131e34),MSK_SITE(0xf7288,0xf7768,0x1329b8),MSK_SITE(0xf7f98,0xf8478,0x1337a8),MSK_SITE(0xf8078,0xf8558,0x133a74)};
      memset(original+slots[i],0xcc,8);
      memset(expected+slots[i],0xcc,8);
    }
#define GROUP(name)
#define ROW(site, from, to, label) memcpy(original+site, from, sizeof(from)-1); memcpy(expected+site, to, sizeof(to)-1);
#define CHECK(site, bytes) ROW(site, bytes, bytes, "")
#include "../test5.inc"
#undef CHECK
#undef ROW
#undef GROUP
  }
  WCHAR temp[MAX_PATH], config[MAX_PATH];
  assert(GetTempPathW(MAX_PATH, temp) && GetTempFileNameW(temp, L"ai5", 0, config));
  memcpy(image, original, SAMPLE_SIZE);
  for (int i=0; i<2; ++i) {
    DWORD target = i ? MSK_SITE(0x2b761c,0x2b899c,0x32316c) : MSK_SITE(0xf84bb,0xf899b,0x133beb);
    image[target] ^= 1;
    assert(!apply_test5((HMODULE)image, SAMPLE_SIZE, config));
    image[target] ^= 1;
    assert(!memcmp(image, original, SAMPLE_SIZE));
  }
  assert(apply_test5((HMODULE)image, SAMPLE_SIZE, config));
  assert(!memcmp(image, expected, SAMPLE_SIZE));
  memcpy(image, original, SAMPLE_SIZE);
  assert(WritePrivateProfileStringW(L"OfflineAI", L"VaultTiming", L"0", config));
  assert(apply_test5((HMODULE)image, SAMPLE_SIZE, config));
  assert(image[MSK_SITE(0xf8598,0xf8a78,0x133cc8)] == 0xcc && image[MSK_SITE(0xe4085,0xe4565,0x11e965)] == 30 && image[MSK_SITE(0xf6b39,0xf7019,0x132269)] == 15);
  custom(image, original, config);
  loadout(image, original, config, argc==3);
  rules(image,original,config,argc==3);
  priority(image,original,config,argc==3);
  assert(DeleteFileW(config));
  puts("test5: full image, group mask, 23 settings, ExitEmpty, loadout selection, bans and reload passed");
  return 0;
}
