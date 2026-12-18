/* MSK 5161504 Test 5 and Alpha solo. The verified MSK server owns the roster, the team
   request and the seat input. Never reuse the v0.3 world or player offsets. */
enum { T5_SEATS=1, T5_TEAMS=2, T5_NAMES=4, T5_WORLD=8 };
#define T5_BOT_BASE UINT64_C(0x4246314400000000)
static unsigned t5_priority;
static Addr t5_host;
static Addr t5_human;
static unsigned t5_local_slot;
static NativeSeatEnter t5_enter;
static NativeTeam t5_change;
static unsigned (*t5_squad)(Addr);
static BYTE (*t5_set_squad)(Addr,Addr,unsigned,unsigned);
static struct { Addr player; unsigned target; ULONGLONG due; } t5_pending_team;
static void (*t5_assign)(Addr,unsigned);
static void (*t5_leave)(unsigned,unsigned);
static SeatRequest t5_swap;
static unsigned t5_driver_delay;
static bool t5_fixed_yield,t5_drive=true;
static BYTE t5_claim_enter(Addr player,Addr entity,unsigned seat);
static bool t5_mounted(Addr player) {
  Addr vehicle=spot_ptr(player+0x1d38);
  return vehicle && vehicle!=spot_ptr(player+0x1d18);
}
static struct {
  Addr player, vehicle;
  unsigned seat;
  ULONGLONG due;
} t5_driver;

static unsigned t5_bot_index(Addr id) {
  return (id&~(Addr)255)==T5_BOT_BASE ? (unsigned)(id&255)-1 : UINT32_MAX;
}

/* Validate both the server slot and MSK's own identity/index mapping. */
static int t5_owned(Addr player) {
  if (!player || player==UINTPTR_MAX) return -1;
  unsigned i=t5_bot_index(spot_ptr(player+0x38));
  if (i>=254 || i>=spot_int(repair_mod+MSK_SITE(0x749b910,0x74af338)) ||
      spot_ptr(repair_mod+MSK_SITE(0x74c0840,0x75e3df0)+8*i)!=player) return -1;
  return (int)i;
}

typedef struct {
  Addr local, candidate;
  unsigned members[3],local_slot;
} T5Match;

/* The periodic observer consumes this stack snapshot before returning.
   Interactive requests always take the fresh, non-snapshot path. */
typedef struct {
  Addr player,body,vehicle;
  unsigned team,slot,seat;
} T5BotView;
typedef struct {
  T5BotView bots[254];
  unsigned n;
} T5Roster;

/* Read co-located fields together. This is a fresh read on each call, never
   a cached deployment, seat or ownership decision from a previous tick. */
static bool t5_player_view(Addr p,T5BotView *b) {
  BYTE fields[0x1d40-0x1c34];
  if (!spot_read(p+0x1c34,fields,sizeof fields)) return false;
  b->player=p;
  memcpy(&b->team,fields,sizeof b->team);
  memcpy(&b->slot,fields+(0x1d08-0x1c34),sizeof b->slot);
  memcpy(&b->body,fields+(0x1d18-0x1c34),sizeof b->body);
  memcpy(&b->seat,fields+(0x1d30-0x1c34),sizeof b->seat);
  memcpy(&b->vehicle,fields+(0x1d38-0x1c34),sizeof b->vehicle);
  return true;
}

static bool t5_scan(Addr slots,unsigned count,unsigned target,T5Match *match,T5Roster *view) {
  Addr roster[255],id=spot_ptr(repair_mod+MSK_SITE(0x74c1038,0x7a52d98));
  if (!id || (id&~(Addr)255)==T5_BOT_BASE || !slots || !count || count>255 ||
      !spot_read(slots,roster,count*sizeof(Addr))) return false;
  Addr owners[254];
  if (view) {
    view->n=spot_int(repair_mod+MSK_SITE(0x749b910,0x74af338));
    if (view->n>ARRAYSIZE(owners) || (view->n &&
        !spot_read(repair_mod+MSK_SITE(0x74c0840,0x75e3df0),owners,view->n*sizeof(Addr)))) return false;
  }
  unsigned best=0;
  for (unsigned i=0;i<count;i++) {
    Addr p=roster[i];
    if (!p) continue;
    if (view) {
      T5BotView row;
      if (!t5_player_view(p,&row) || row.slot!=i || row.team>2) return false;
      Addr identity=spot_ptr(p+0x38);
      if (identity==id) {
        if (match->local) return false;
        match->local=p;
        match->local_slot=i;
      } else {
        unsigned bot=t5_bot_index(identity);
        if (bot>=view->n || owners[bot]!=p || view->bots[bot].player) return false;
        view->bots[bot]=row;
      }
      ++match->members[row.team];
      continue;
    }
    if (spot_int(p+0x1d08)!=i) return false;
    unsigned team=spot_int(p+0x1c34);
    if (team>2) return false;
    match->members[team]++;
    if (spot_ptr(p+0x38)==id) {
      if (match->local) return false;
      match->local=p;
      continue;
    }
    int bot=t5_owned(p);
    if (bot<0) return false;  /* another human or a changing roster */
    if (!target || team!=target || t5_mounted(p) ||
        spot_int(repair_mod+MSK_SITE(0x74bfc20,0x75d3bc0)+4*bot)!=team) continue;
    unsigned rank=spot_ptr(p+0x1d18) ? 1 : 2;
    if (rank>=best) { best=rank; match->candidate=p; }
  }
  return match->local!=0;
}

static bool t5_match(Addr slots,unsigned count,unsigned target,T5Match *match) {
  return t5_scan(slots,count,target,match,NULL);
}

static bool t5_transfer(Addr bot,unsigned from,unsigned to) {
  int i=t5_owned(bot);
  if (i<0 || spot_int(bot+0x1c34)!=from || t5_mounted(bot) ||
      spot_int(repair_mod+MSK_SITE(0x74bfc20,0x75d3bc0)+4*i)!=from) return false;
  t5_assign(bot,to);
  if (spot_int(bot+0x1c34)!=to) return false;
  *(unsigned *)(repair_mod+MSK_SITE(0x74bfc20,0x75d3bc0)+4*i)=to;
  return true;
}

/* Operations can reject a second request even with a free slot. Only
   reconcile an undeployed local player after checking the new roster. */
static bool t5_open(Addr manager,Addr player,unsigned from,unsigned expected) {
  T5Match check={0};
  return manager==spot_ptr(spot_ptr(t5_host+0x39c62e0)+0x68) &&
    t5_match(spot_ptr(manager+0x2c0),spot_int(manager+0x10),0,&check) &&
    check.local==player && spot_int(player+0x1c34)==from &&
    !spot_ptr(player+0x1d18) && !spot_ptr(player+0x1d38) &&
    check.members[3-from]==expected && expected<check.members[from];
}

static BYTE t5_team(Addr service,Addr player,unsigned to,BYTE flag,BYTE notify) {
  Addr manager=spot_ptr(spot_ptr(t5_host+0x39c62e0)+0x68);
  unsigned from=spot_int(player+0x1c34);
  T5Match match={0};
  if (service!=t5_host+0x3a06cf0 || !playing_team(from) || to!=3-from ||
      !t5_match(spot_ptr(manager+0x2c0),spot_int(manager+0x10),to,&match) ||
      player!=match.local || spot_ptr(player+0x1d38) || spot_ptr(player+0x1d18))
    return t5_change(service,player,to,flag,notify);
  Addr bot=match.candidate;
  bool moved=bot && match.members[to]>=match.members[from] && t5_transfer(bot,to,from);
  unsigned expected=match.members[to]-moved;
  t5_change(service,player,to,flag,notify);
  unsigned squad=0,step=0;
  if (t5_open(manager,player,from,expected)) {
    squad=t5_squad(player);
    if (squad && squad<=32) {
      t5_set_squad(service,player,0,0);
      if (t5_open(manager,player,from,expected) && !t5_squad(player)) {
        step=1;
        t5_change(service,player,to,flag,notify);
      }
    }
    if (squad<=32 && t5_open(manager,player,from,expected) && !t5_squad(player)) {
      step=2;
      t5_assign(player,to);
    }
  }
  bool changed=spot_int(player+0x1c34)==to;
  if (!changed) {
    if (squad && squad<=32 && t5_open(manager,player,from,expected) && !t5_squad(player))
      t5_set_squad(service,player,squad,0);
    if (moved && !t5_transfer(bot,from,to)) plog("test5 priority: bot team rollback failed");
  }
  t5_pending_team.player=changed ? player : 0;
  t5_pending_team.target=to;
  t5_pending_team.due=GetTickCount64()+750;
  plog("test5 team from=%u to=%u before=%u/%u swap=%u confirmed=%u step=%u squad=%u",from,to,
       match.members[1],match.members[2],moved,changed,step,squad);
  return changed;
}

static void t5_check_team(Addr slots,unsigned count,ULONGLONG now) {
  if (!t5_pending_team.player || now<t5_pending_team.due) return;
  T5Match m={0};
  if (t5_match(slots,count,0,&m) && m.local==t5_pending_team.player) {
    unsigned actual=spot_int(m.local+0x1c34);
    plog("test5 team check target=%u actual=%u teams=%u/%u confirmed=%u",
         t5_pending_team.target,actual,m.members[1],m.members[2],actual==t5_pending_team.target);
  } else plog("test5 team check unavailable");
  t5_pending_team.player=0;
}

static bool t5_vehicle(Addr vehicle,CrewSnapshot *v) {
  Addr bounds[2];
  if (!spot_read(vehicle+0x1c0,bounds,sizeof bounds) || !bounds[0] || bounds[1]<=bounds[0] ||
      bounds[1]-bounds[0]>64*sizeof(Addr) || (bounds[1]-bounds[0])%sizeof(Addr)) return false;
  v->seats=bounds[0];
  v->count=(unsigned)((bounds[1]-bounds[0])/sizeof(Addr));
  return true;
}

/* A move may take multiple ticks. Do not retry a dismount or steal a seat
   that became occupied. Only the original bot may take the player's place. */
static void t5_seat(Addr player,Addr vehicle,unsigned keys,ULONGLONG now) {
  SeatRequest *r=&t5_swap;
  CrewSnapshot v={0};
  unsigned team=spot_int(player+0x1c34),from=spot_int(player+0x1d30);
  if (!vehicle || !playing_team(team) || !t5_vehicle(vehicle,&v) || from>=v.count ||
      spot_ptr(player+0x1d38)!=vehicle || seat_occupant(&v,from)!=player) {
    *r=(SeatRequest){0};
    return;
  }
  if (!r->vehicle && keys) {
    unsigned to=(unsigned)__builtin_ctz(keys);
    if (to==from || to>=v.count) return;
    Addr bot=seat_occupant(&v,to);
    int i=t5_owned(bot);
    if (i<0 || spot_int(bot+0x1c34)!=team || spot_ptr(bot+0x1d38)!=vehicle ||
        spot_int(bot+0x1d30)!=to) return;
    *r=(SeatRequest){player,vehicle,v.seats,bot,from,to,team,now+2200,0};
    bool accepted=false;
    for (unsigned j=1;j<v.count;j++) if (!seat_occupant(&v,j)) {
      accepted=t5_enter(bot,vehicle,j)!=0 || seat_occupant(&v,j)==bot;
      break;
    }
    if (!accepted && seat_occupant(&v,to)==bot) t5_leave((unsigned)i,0x5bdca916);
    plog("test5 seat from=%u to=%u pending=1",from,to);
  }
  if (!r->vehicle) return;
  Addr bot=r->bot;
  if (now>=r->expires || r->player!=player || r->vehicle!=vehicle || r->seats!=v.seats ||
      r->team!=team || r->to>=v.count || r->from>=v.count || (from!=r->from && from!=r->to) ||
      t5_owned(bot)<0 || spot_int(bot+0x1c34)!=team) goto cancel;
  Addr other=spot_ptr(bot+0x1d38);
  if (other && other!=vehicle) goto cancel;
  if (from==r->from) {
    Addr current=seat_occupant(&v,r->to);
    if (current==bot || now<r->retry_at) return;
    if (current) goto cancel;
    r->retry_at=now+120;
    t5_enter(player,vehicle,r->to);
    if (seat_occupant(&v,r->to)!=player || spot_int(player+0x1d30)!=r->to) return;
    r->retry_at=0;
  }
  if (!seat_occupant(&v,r->from) && now>=r->retry_at) {
    r->retry_at=now+150;
    t5_claim_enter(bot,vehicle,r->from);
  }
  if (seat_occupant(&v,r->from)==bot && spot_ptr(bot+0x1d38)==vehicle && spot_int(bot+0x1d30)==r->from) {
    plog("test5 seat from=%u to=%u confirmed=1 refill=1",r->from,r->to);
    *r=(SeatRequest){0};
  }
  return;
cancel:
  plog("test5 seat from=%u to=%u cancelled=1",r->from,r->to);
  *r=(SeatRequest){0};
}

/* Empty destinations are handled by MSK. If the local driver has moved
   into a vacant passenger seat, yield to stock takeover for a short grace
   period before asking one already mounted friendly passenger to drive. */
static void t5_vacancy(Addr player,Addr vehicle,ULONGLONG now) {
  unsigned seat=vehicle ? spot_int(player+0x1d30) : UINT32_MAX;
  if (!vehicle || !seat || t5_swap.vehicle || player!=t5_driver.player || vehicle!=t5_driver.vehicle)
    t5_driver.due=0;
  else if (!t5_driver.seat)
    t5_driver.due=now+t5_driver_delay;
  t5_driver.player=player;
  t5_driver.vehicle=vehicle;
  t5_driver.seat=seat;
}

static void t5_takeover(Addr player,Addr vehicle) {
  CrewSnapshot v={0};
  unsigned team=spot_int(player+0x1c34),seat=spot_int(player+0x1d30);
  if (!playing_team(team) || !seat || !t5_vehicle(vehicle,&v) || seat>=v.count ||
      seat_occupant(&v,seat)!=player || seat_occupant(&v,0)!=0) return;
  for (unsigned j=1;j<v.count;++j) {
    Addr p=seat_occupant(&v,j);
    if (p==player || t5_owned(p)<0 || spot_ptr(p+0x1d38)!=vehicle ||
        spot_int(p+0x1d30)!=j || spot_int(p+0x1c34)!=team) continue;
    t5_claim_enter(p,vehicle,0);
    plog("test5 takeover seat=%u confirmed=%u",j,seat_occupant(&v,0)==p);
    break;
  }
}

static void t5_request_fixed(Addr player,Addr body,unsigned team,ULONGLONG now);
static void t5_update_world(Addr manager,Addr slots,unsigned count,ULONGLONG now);
/* The upstream roster callback and our periodic scan are separate costs.
   Neither is the whole simulation nor the render frame. */
static _Thread_local struct {
  LONG64 sum,peak;
  unsigned calls;
} t5_native_roster;
/* Gaps between simulation callbacks, not render frame times. */
static struct {
  LONG64 last,peak;
  unsigned over50,changes;
  DWORD tid;
} t5_cadence;
static void t5_measure_gap(LONG64 start,DWORD tid) {
  static LONG64 threshold;
  if (!threshold) {
    LARGE_INTEGER hz;
    QueryPerformanceFrequency(&hz);
    threshold=hz.QuadPart/20;
  }
  if (t5_cadence.last) {
    LONG64 gap=start-t5_cadence.last;
    if (gap>t5_cadence.peak) t5_cadence.peak=gap;
    if (gap>threshold) ++t5_cadence.over50;
    if (t5_cadence.tid!=tid) ++t5_cadence.changes;
  }
  t5_cadence.tid=tid;
  t5_cadence.last=start;
}
static void t5_roster(Addr manager,Addr slots,unsigned count) {
  if (alpha_solo) __atomic_add_fetch(&t5_list_epoch,1,__ATOMIC_RELAXED);
  LONG64 start=spot_enter();
  ((void (*)(Addr,Addr,unsigned))(repair_mod+MSK_SITE(0xa5b60,0xa6040)))(manager,slots,count);
  LONG64 elapsed=spot_enter()-start;
  if (alpha_solo) t5_measure_gap(start,GetCurrentThreadId());
  ++t5_native_roster.calls;
  t5_native_roster.sum+=elapsed;
  if (elapsed>t5_native_roster.peak) t5_native_roster.peak=elapsed;
  static bool held;
  ULONGLONG now=GetTickCount64();
  if (spot_ptr(repair_mod+MSK_SITE(0x3e6be8,0x3f66b0))!=t5_host) return;
  t5_check_team(slots,count,now);
  t5_update_world(manager,slots,count,now);
  if (!(t5_priority&(T5_SEATS|T5_TEAMS)) && !t5_fixed_yield) return;
  Addr local=t5_human;
  unsigned slot=t5_local_slot;
  T5BotView live;
  if (!local || slot>=count || spot_ptr(slots+8*slot)!=local ||
      spot_ptr(local+0x38)!=spot_ptr(repair_mod+MSK_SITE(0x74c1038,0x7a52d98)) ||
      !t5_player_view(local,&live) || live.slot!=slot) {
    t5_swap=(SeatRequest){0};
    Addr none=0;
    t5_vacancy(0,0,now);
    seat_keys(&none);
    return;
  }
  Addr vehicle=live.vehicle,body=live.body;
  if (vehicle==body) vehicle=0;
  t5_request_fixed(local,vehicle ? 0 : body,live.team,now);
  bool down=(t5_priority&T5_TEAMS) && seat_input_focused() && (key_state(VK_F10)&0x8000);
  if (down && !held && !vehicle && !spot_ptr(local+0x1d18)) {
    unsigned team=spot_int(local+0x1c34);
    T5Match m={0};
    if (playing_team(team) && t5_match(slots,count,0,&m) && m.local==local)
      t5_team(t5_host+0x3a06cf0,local,3-team,1,1);
  }
  held=down;
  if (!(t5_priority&T5_SEATS)) return;
  unsigned keys=seat_keys(&vehicle);
  t5_vacancy(local,vehicle,now);
  bool takeover=t5_driver.due && now>=t5_driver.due;
  if (!keys && !t5_swap.vehicle && !takeover) return;
  T5Match m={0};
  if (!vehicle || !t5_match(slots,count,0,&m) || m.local!=local) {
    t5_swap=(SeatRequest){0};
    t5_driver.due=0;
    return;
  }
  if (keys || t5_swap.vehicle) t5_seat(local,vehicle,keys,now);
  if (takeover && !t5_swap.vehicle) {
    t5_driver.due=0;
    t5_takeover(local,vehicle);
  }
}

static int t5_name(char *out,size_t size,const char *format,unsigned number) {
  if (!number || number>255 || size!=24)
    return ((int (*)(char *,size_t,const char *,unsigned))(repair_mod+MSK_SITE(0x38460,0x38510)))(out,size,format,number);
  unsigned slot=number<=name_count ? name_slot(number-1,name_count,0) :
    name_count+name_slot(number-1-name_count,255-name_count,0);
  return snprintf(out,size,"%s",bot_names[slot]);
}

R2_DECL(test5_team);
static GameplayHook t5_play_hooks[]={
  {0xaeb58,5,T5_SEATS|T5_TEAMS|T5_WORLD,"\xe8\x03\x70\xff\xff",R2_VENEER(p1_call),(Addr)t5_roster,{0xaeb5d},{0}},
  {0x9de2c,5,T5_TEAMS,"\x49\x8b\xd4\xff\xd0",R2_VENEER(test5_team),(Addr)t5_team,{0x9de31},{0}},
  {0xaf696,5,T5_NAMES,"\xe8\xc5\x8d\xf8\xff",R2_VENEER(p1_call),(Addr)t5_name,{0xaf69b},{0}}
};
static bool test5_priority_start(Addr mod,const WCHAR *config) {
  t5_priority=T5_WORLD;
  t5_drive=GetPrivateProfileIntW(L"Bots",L"VehicleDrive",1,config)!=0;
  t5_driver_delay=GetPrivateProfileIntW(L"OfflineAI",L"DriverDelay",1500,config);
  if (t5_driver_delay>5000) t5_driver_delay=1500;
  if (GetPrivateProfileIntW(L"OfflineAI",L"PreferFastCores",0,config)==1) {
    TopoInput in={0};
    TopoDecision d={0};
    if (topo_collect(&in)) {
      in.mode=TOPO_SOFT;
      d=topo_decide(&in);
    }
    bool ok=d.applied && apply_soft_sets(&d,&in);
    plog("test5 CPU soft applied=%u cores=%u",ok,d.phys);
  } else if (alpha_solo && GetPrivateProfileIntW(L"OfflineAI",L"SimulationCores",0,config)==1) {
    sim_init();
  }
  if (GetPrivateProfileIntW(L"OfflineAI",L"SeatPriority",1,config)==1) t5_priority|=T5_SEATS;
  if (GetPrivateProfileIntW(L"OfflineAI",L"TeamPriority",1,config)==1) t5_priority|=T5_TEAMS;
  if (GetPrivateProfileIntW(L"OfflineAI",L"RandomBotNames",1,config)==1) {
    LARGE_INTEGER counter;
    QueryPerformanceCounter(&counter);
    name_seed=counter.LowPart ^ GetCurrentProcessId();
    load_bot_names(g_namespath);
    t5_priority|=T5_NAMES;
  }
  plog("test5 priority v4: mask=%u squad=%u",t5_priority,GetPrivateProfileIntW(L"Bots",L"Squad",0,config));
  t5_host=(Addr)GetModuleHandleW(NULL);
  /* Same reference-counted kit selector used by MSK's special build. */
  if (spot_bytes(t5_host+0xcf8490,"\x48\x8b\xc1\x48\x8b\x89\xa8\x11\x00\x00\x48\x3b\xd1",13))
    t5_set_role=(void (*)(Addr,Addr))(t5_host+0xcf8490);
  else
    plog("test5 elite stage=role_selector_unavailable");
  t5_enter=(NativeSeatEnter)(t5_host+0xd48d60);
  t5_change=(NativeTeam)(t5_host+0x1580730);
  t5_squad=(unsigned (*)(Addr))(mod+MSK_SITE(0x99d30,0x99da0));
  t5_set_squad=(BYTE (*)(Addr,Addr,unsigned,unsigned))(t5_host+0x1580600);
  t5_assign=(void (*)(Addr,unsigned))(t5_host+0xd56200);
  t5_leave=(void (*)(unsigned,unsigned))(mod+MSK_SITE(0x14be30,0x14c310));
  return !t5_priority || gameplay_install(mod,t5_priority,t5_play_hooks,ARRAYSIZE(t5_play_hooks),"test5_priority");
}
