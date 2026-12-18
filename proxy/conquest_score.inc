/* FullEntityBus stores its interface-bearing blueprint at +0x68 (low tag bit)
   and its parent bus at +8. Domination uses the same inner Conquest prefab. */
static unsigned conquest_target;
static Addr score_blueprint(Addr bus) {
  if (!bus || (spot_int(bus+0x34)&(1u<<27))) return 0;
  return spot_ptr(bus+0x68)&~(Addr)1;
}

static unsigned conquest_math_input(Addr entity) {
  Addr bus=spot_ptr(entity+0x20), core=score_blueprint(bus);
  if (!core || !elite_asset_name(core,"Gameplay/GameModes/Conquest/Conquest")) return 0;
  Addr layout=score_blueprint(spot_ptr(bus+8)), math=spot_ptr(entity+0x28);
  if (!layout || spot_int(math+0x18)!=1 ||
      !(elite_asset_name(layout,"Gameplay/GameModes/Conquest/Conquest_Layout") ||
        elite_asset_name(layout,"Gameplay/GameModes/Conquest/ConquestSmall_Layout"))) return 0;
  /* Only replace the input actually wired to the public base score. */
  typedef struct { Addr source,target; uint32_t from,to,flags,pad; } Edge;
  Addr face=spot_ptr(core+0x28);
  const Edge *edges=(const Edge *)spot_ptr(core+0x18);
  unsigned n=edges ? ((const uint32_t *)edges)[-1] : 0;
  for (unsigned i=0;i<n;i++)
    if (edges[i].target==math && edges[i].source==face &&
        edges[i].from==0x85694abc && edges[i].to==0x686d1281)
      return ((BYTE (*)(Addr,unsigned))(spot_game+0xad4130))(entity,0x686d1281) ? conquest_target : 0;
  return 0;
}

R2_DECL(conquest_score);
enum { SCORE_INPUT_SLOT=0xad26b8, SCORE_INPUT_I=0xad1750, SCORE_CONST_STORE=0xad16d3 };
static bool install_conquest_score(Addr game) {
  volatile LONG *slot=(volatile LONG *)(game+SCORE_INPUT_SLOT);
  if (spot_int((Addr)slot)!=SCORE_INPUT_I ||
      !spot_bytes(game+0xad168a,"\x48\x63\x02\x49\x8b\xf8\x48\x8b\xda\x48\x8b\xf1",12) ||
      !spot_bytes(game+SCORE_INPUT_I,"\x44\x8b\x72\x08\x48\x8b\x4e\x08\x41\x8b\xd6\xe8\xd0\x29\x00\x00",16) ||
      !spot_bytes(game+SCORE_CONST_STORE,"\x41\x89\x84\x88\x00\x0d\x00\x00",8)) return false;
  size_t size=r2_conquest_score_end-r2_conquest_score;
  BYTE *relay=spot_relay(game,size);
  if (!relay) return false;
  memcpy(relay,r2_conquest_score,size);
  Addr links[]={(Addr)conquest_math_input,game+SCORE_INPUT_I,game+SCORE_CONST_STORE};
  memcpy(relay+(r2_conquest_score_slots-r2_conquest_score),links,sizeof links);
  DWORD old,discard;
  if (VirtualProtect(relay,size,PAGE_EXECUTE_READ,&old) &&
      FlushInstructionCache(GetCurrentProcess(),relay,size) &&
      VirtualProtect((void *)slot,sizeof *slot,PAGE_EXECUTE_READWRITE,&old)) {
    LONG previous=InterlockedCompareExchange(slot,(LONG)((Addr)relay-game),SCORE_INPUT_I);
    VirtualProtect((void *)slot,sizeof *slot,old,&discard);
    if (previous==SCORE_INPUT_I) return true;
  }
  VirtualFree(relay,0,MEM_RELEASE);
  return false;
}

static DWORD WINAPI conquest_score_after_unpack(void *module) {
  for (unsigned i=0;i<600 && !combat_engine_ready((Addr)module,spot_game);i++) Sleep(250);
  plog("conquest_score target=%u installed=%u",conquest_target,install_conquest_score(spot_game));
  return 0;
}

static void configure_conquest_score(Addr mod) {
  conquest_target=profile_uint_setting(g_tweakpath,L"conquest",L"target_score",0,100000);
  if (!conquest_target || !spot_host_is_bf1offline()) return;
  if (combat_engine_ready(mod,spot_game)) {
    plog("conquest_score target=%u installed=%u",conquest_target,install_conquest_score(spot_game));
  } else {
    HANDLE job=CreateThread(NULL,0,conquest_score_after_unpack,(void *)mod,0,NULL);
    if (job) CloseHandle(job);
    plog("conquest_score target=%u waiting_for_unpack=%u",conquest_target,job!=NULL);
  }
}
