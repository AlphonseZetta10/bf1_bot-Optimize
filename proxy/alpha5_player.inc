/* 5161504. The deploy list enumerates Default kits. The simulation also
   checks AllowedAsClientAuthorative when the player sends a selection.
   Keep the registered kit, its index, equipment and identity intact. */
static bool a5_player_enabled;
static Addr a5_player_vtable;
static SRWLOCK a5_player_lock=SRWLOCK_INIT;
static struct { Addr rows; unsigned ready,failed; } a5_cards_seen[2][2];

static bool a5_enable_card(Addr kit,unsigned kind) {
  char id[32];
  BYTE allowed;
  unsigned category=spot_int(kit+0x58);
  if (category>1 || !spot_read(kit+0x48,&allowed,1) || allowed>1 ||
      !read_game_string(spot_ptr(kit+0x60),id,sizeof id) || _stricmp(id,elite_names[kind]))
    return false;
  Addr visuals=elite_choices(kit,0x30),primary=elite_choices(kit,0x50);
  if (!visuals || spot_int(visuals-4)-1u>=128 || !spot_ptr(visuals) ||
      !primary || spot_int(primary-4)-1u>=256) return false;
  if (!category && allowed) return true;
  MEMORY_BASIC_INFORMATION mem;
  if (!VirtualQuery((void *)kit,&mem,sizeof mem) || mem.State!=MEM_COMMIT ||
      !(mem.Protect&(PAGE_READWRITE|PAGE_WRITECOPY)) || (mem.Protect&PAGE_GUARD) ||
      kit+0x5c>(Addr)mem.BaseAddress+mem.RegionSize) return false;
  if (!allowed) __atomic_store_n((BYTE *)(kit+0x48),1,__ATOMIC_RELEASE);
  if (category) __atomic_store_n((unsigned *)(kit+0x58),0,__ATOMIC_RELEASE);
  return spot_int(kit+0x58)==0 && spot_bytes(kit+0x48,"\x01",1);
}

/* The local UI and simulation can see the same team. Scan at menu build
   time and on the simulation thread, including maps with no AI soldiers. */
static void a5_player_cards(Addr team,unsigned side,bool menu) {
  Addr rows=spot_ptr(spot_ptr(team+0x18)+0x28);
  unsigned count=spot_int(rows-4);
  if (!rows || count-4u>28) return;
  unsigned ready=0,failed=0;
  AcquireSRWLockExclusive(&a5_player_lock);
  for (unsigned i=0;i<count;i++) {
    Addr kit=spot_ptr(rows+8*i);
    if (spot_ptr(kit)!=a5_player_vtable) continue;
    bool variant=false;
    unsigned kind=elite_type(kit,&variant);
    /* Villar Perosa is an option on the Sentry card. */
    if (kind>=ELITE_KIND_SENTRY_SMG) continue;
    if (a5_enable_card(kit,kind)) ready|=1u<<kind;
    else failed|=1u<<kind;
  }
  __typeof__(*a5_cards_seen[0]) *seen=&a5_cards_seen[menu][side-1];
  if (seen->rows!=rows || seen->ready!=ready || seen->failed!=failed) {
    *seen=(__typeof__(*seen)){rows,ready,failed};
    plog("alpha5 player_elite stage=%s team=%u ready=0x%x rejected=0x%x",
         menu ? "menu" : "simulation",side,ready,failed);
  }
  ReleaseSRWLockExclusive(&a5_player_lock);
}

static Addr a5_menu_team(Addr teams,unsigned side) {
  /* The original ce32f0 returns teams[(uint32_t)side]. */
  Addr team=((const Addr *)teams)[side];
  if (team && playing_team(side)) a5_player_cards(team,side,true);
  return team;
}

static void a5_player_world(Addr context,ULONGLONG now) {
  static Addr level;
  static ULONGLONG next;
  Addr link=spot_ptr(context+0x30);
  if (link==level && now<next) return;
  level=link;
  next=now+1000;
  /* d216a0 derives level = link - f0, then dcae4d reads level+110. */
  Addr teams=spot_ptr(link+0x20);
  if (teams) for (unsigned side=1;side<=2;side++) {
    Addr team=spot_ptr(teams+8*side);
    if (team) a5_player_cards(team,side,false);
  }
}

static bool a5_player_start(Addr host,bool menu,bool simulation) {
  if (!spot_bytes(host+0x2916570,"\x48\x8d\x05\xd9\x06\x5e\x01\xc3",8) ||
      !spot_bytes(host+0xce32f0,"\x8b\xc2\x48\x8b\x04\xc1\xc3",7)) return false;
  if (simulation &&
      (!spot_bytes(host+0xd216a0,"\x48\x8b\x41\x30\x48\x85\xc0\x74\x07\x48\x05\x10\xff\xff\xff",15) ||
       !spot_bytes(host+0xdcae3f,"\x48\x8b\x0d\x9a\xb4\xbf\x02\xe8\x55\x68\xf5\xff\x8b\xd7\x48\x8b\x88\x10\x01\x00\x00\xe8\x97\x84\xf1\xff",26) ||
       !spot_bytes(host+0xdc459c,"\x80\x7a\x48\x00\x74\x19\x49\x8b\xcf\xe8\xe6\x3e\xf3\xff",14) ||
       !spot_bytes(host+0x1582614,"\x83\x7b\x58\x00\x75\xed\xb8\x01\x00\x00\x00",11))) return false;
  a5_player_vtable=host+0x2d8f838;
  if (menu) {
    if (!spot_bytes(host+0x18bf862,"\x33\xed\x48\x85\xc0\x0f\x84\x23\x01\x00\x00\x48\x8b\x40\x18",15) ||
        !spot_bytes(host+0x18bf8d2,"\x83\x7e\x58\x00\x0f\x85\xa7\x00\x00\x00",10) ||
        !spot_bytes(host+0x18bf92d,"\x48\x8b\xd6\x48\x8b\xcf\xe8\xc8\xdd\xf4\xff",11)) return false;
    GameplayHook hook={0x18bf85d,5,1,"\xe8\x8e\x3a\x42\xff",R2_VENEER(p1_call),
                       (Addr)a5_menu_team,{0x18bf862},{0}};
    Addr previous=repair_mod;
    bool installed=gameplay_install(host,1,&hook,1,"alpha5 deploy menu");
    repair_mod=previous;
    if (!installed) return false;
  }
  a5_player_enabled=true;
  plog("alpha5 player_elite stage=ready menu=%u simulation=%u",menu,simulation);
  return true;
}
