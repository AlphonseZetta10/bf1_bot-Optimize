/* Self-contained EBX graph and read-only gate tests. No upstream images. */
#include "../proxy.c"
#include <assert.h>

typedef struct { Addr value, reference; unsigned id, access; } Field;
typedef struct { unsigned pad, count; Field items[7]; } Ports;
typedef struct { Addr words[26]; } Asset;
static Asset carrier, descriptor, clone[7], links[7], primary[7], weapon[7];
static Ports ports, grants[7];
static char labels[7][64];

static void resources(void) {
  assert(ELITE_KIND_COUNT == 6 && elite_fields[5] == 0x9317669d && elite_field_sentry_smg_op6 == 0x87fca134);
  carrier.words[0] = 123;
  carrier.words[2] = (Addr)"Gameplay/Characters/Soldiers/MpSoldier";
  carrier.words[5] = (Addr)&descriptor;
  descriptor.words[2] = (Addr)ports.items;
  for (unsigned i = 0; i < 7; ++i) {
    unsigned k = i == 6 ? 5 : i;
    ports.items[i] = (Field){.id=i == 6 ? elite_field_sentry_smg_op6 : elite_fields[i], .reference=(Addr)&clone[i]};
    snprintf(labels[i], sizeof labels[i], "BF1Bot/EliteDeploy/%s%s", elite_names[k], i == 6 ? "_Op6" : "");
    clone[i].words[0] = carrier.words[0];
    clone[i].words[2] = (Addr)labels[i];
    clone[i].words[5] = (Addr)&links[i];
    clone[i].words[8] = (Addr)&clone[i];
    links[i].words[2] = (Addr)grants[i].items;
    grants[i].count = 1;
    grants[i].items[0] = (Field){.id=0x12c41e34, .reference=(Addr)&primary[i]};
    primary[i].words[2] = (Addr)elite_ai_paths[k];
    primary[i].words[25] = (Addr)&weapon[i];
    weapon[i].words[8] = (Addr)&weapon[i];
  }
  elite_enter_map(42, 1);
  EliteResources *a = &elite_resources[0], *b = &elite_resources[1];
  elite_mask = 63;
  ports.count = 5;
  elite_resolve(a, 1, (Addr)&carrier, 0);
  assert(a->status.available == 31 && !a->operation.available);
  ports.count = 6;
  elite_resolve(a, 1, (Addr)&carrier, 30000);
  assert(a->status.available == 63 && !a->operation.available);
  elite_resolve(b, 2, (Addr)&carrier, 30000);
  assert(b->status.available == 63 && !b->operation.available);
  ports.count = 7;
  elite_resolve(a, 1, (Addr)&carrier, 60000);
  assert(a->operation.available == 32 && !b->operation.available);
  assert(elite_flamer_weapon_data[0] == (Addr)&weapon[1]);

  Asset sentry = {0}, smg = {0};
  Addr rows[13] = {0};
  rows[8] = (Addr)&sentry;
  sentry.words[2] = (Addr)"Gameplay/Kits/GERSentry_Verdun";
  elite_mask = 32;
  EliteAttempt chosen = {0};
  assert(!elite_select_kit(&chosen, a, (Addr)rows, 12, 1, 60000));
  rows[5] = (Addr)&smg;
  smg.words[2] = (Addr)"Gameplay/Kits/GERSentrySMG_Verdun";
  assert(!elite_select_kit(&chosen, b, (Addr)rows, 12, 2, 60000));
  assert(elite_select_kit(&chosen, a, (Addr)rows, 12, 1, 60000));
  assert(chosen.kind == 5 && chosen.kit == rows[5] && chosen.resource.blueprint == (Addr)&clone[6]);
  rows[5] = 0;
  rows[12] = (Addr)&smg;
  sentry.words[2] = (Addr)"Gameplay/Kits/FRASentry_Operation7_Marne";
  smg.words[2] = (Addr)"Gameplay/Kits/FRASentrySMG_Operation7_Marne";
  assert(elite_select_kit(&chosen, a, (Addr)rows, 13, 1, 60000));
  assert(chosen.kit == rows[12] && chosen.resource.blueprint == (Addr)&clone[6]);
  smg.words[2] = (Addr)"Gameplay/Kits/FRASentrySMG_Operation6_Marne";
  assert(!elite_select_kit(&chosen, a, (Addr)rows, 13, 1, 60000));
  sentry.words[2] = (Addr)"Gameplay/Kits/FRASentry";
  assert(!elite_select_kit(&chosen, a, (Addr)rows, 13, 1, 60000));
  rows[12] = 0;
  assert(elite_select_kit(&chosen, a, (Addr)rows, 13, 1, 60000));
  assert(chosen.resource.blueprint == (Addr)&clone[5]);
  elite_refused[0][5] = 61000;
  assert(!elite_select_kit(&chosen, a, (Addr)rows, 13, 1, 60000));
  elite_enter_map(42, 2);
  assert(!elite_refused[0][5] && !a->checked && !b->checked && !a->operation.available);
  assert(!a->sentry_smg_op6.blueprint && !b->types[5].blueprint && !elite_flamer_weapon_data[0]);
  ports.items[5].reference = 0;
  elite_resolve(a, 1, (Addr)&carrier, 1);
  assert(!a->status.available && a->operation.available == 32);
  elite_enter_map(43, 2);
  assert(!a->operation.available);
}

static void settings_and_gate(void) {
  WCHAR dir[MAX_PATH];
  assert(GetTempPathW(MAX_PATH, dir) && GetTempFileNameW(dir, L"sg2", 0, g_tweakpath));
  FILE *file = _wfopen(g_tweakpath, L"wb");
  assert(file && fwrite("abc", 1, 3, file) == 3 && !fclose(file));
  HANDLE h = CreateFileW(g_tweakpath, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
  assert(file_matches_sha256(h, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"));
  assert(!file_matches_sha256(h, V03_DLL) && !file_matches_sha256(h, V04_DLL));
  CloseHandle(h);
  file = _wfopen(g_tweakpath, L"wb");
  assert(file && !fclose(file));
  assert(WritePrivateProfileStringW(L"elite_kits", L"classes",
          L"Sentry,SentrySMG,Flamethrower,AntiTank,Raider,Runner", g_tweakpath));
  assert(elite_config(true) == 4 && elite_mask == 0x3f);
  assert(WritePrivateProfileStringW(L"elite_kits", L"classes", L"VillarPerosa", g_tweakpath));
  assert(elite_config(true) == 4 && elite_mask == 0x20);
  Asset kit = {0};
  char path[96];
  kit.words[2] = (Addr)path;
  for (unsigned i = 0; i < ARRAYSIZE(elite_suffixes); ++i) {
    bool action = false;
    snprintf(path, sizeof path, "Gameplay/Kits/FRASentrySMG%s", elite_suffixes[i]);
    assert(elite_type((Addr)&kit, &action) == 5 && action);
  }
  bool action = false;
  strcpy(path, "Gameplay/Kits/GERSentrySMG_Verdun_Unknown");
  assert(elite_type((Addr)&kit, &action) == ELITE_KIND_COUNT);
  strcpy(path, "Gameplay/Kits/ZZZSentry_Marne");
  assert(elite_type((Addr)&kit, &action) == ELITE_KIND_COUNT);
  wcscpy(g_exepath, L"bf1_no_drm.exe");
  assert(!legacy_host());
  wcscpy(g_exepath, L"bf1.exe");
  assert(!legacy_host());
  HMODULE guard = (HMODULE)VirtualAlloc(NULL, 0x1000000, MEM_RESERVE | MEM_COMMIT, PAGE_NOACCESS);
  assert(guard && !apply_configured_patches(guard, 0x1000000));
  assert(WritePrivateProfileStringW(L"diagnostics", L"observe_combat", L"1", g_tweakpath));
  assert(WritePrivateProfileStringW(L"rules", L"upstream_only", L"1", g_tweakpath));
  g_certified_mod = guard;
  assert(!patch_allowed(guard) && !apply_patches_and_spot(guard, 0x1000000));
  do_patch_work(guard);
  assert(!g_npatch && !conquest_active && !sight_mask && !census_log_active && !end_period);
  file = _wfopen(g_tweakpath, L"wb");
  assert(file && fputs("\xef\xbb\xbf[rules]\r\nupstream_only=1\r\n", file) >= 0 && !fclose(file));
  assert(!patch_allowed(guard));
  assert(DeleteFileW(g_tweakpath) && VirtualFree(guard, 0, MEM_RELEASE));
}

int main(void) {
  settings_and_gate();
  resources();
  puts("PASS six kinds, operation routing, late ports, per-team reset and zero-write gate");
}
