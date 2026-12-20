/* Single-player Test 5 only. Keep the map's original deployment choices.
   Rank a vacancy once for all AI callers, never a human or passenger seat. */
enum { T5_CLAIM=1, T5_FIXED=2, T5_SPREAD=4, T5_HIT=8, T5_WAIT=16, T5_AA=32, T5_BL9=64, T5_AIR=128, T5_OPS=256, T5_SIGHT=512, T5_SMOKE=1024, T5_SOLO=2048 };
static unsigned t5_features, t5_air_range;
static Addr t5_world;
static unsigned t5_epoch;
static bool t5_global_driver, t5_reporting;
static volatile LONG t5_blocked;
static bool t5_operations;
static char t5_mode[32];
static bool t5_live_operations(void) {
  /* Read the live MSK mode, not the startup config or next map. */
  char mode[sizeof t5_mode];
  if (!read_game_string(repair_mod+MSK_SITE(0x74c9c00,0x75ebc08,0x75c13c0),mode,sizeof mode) ||
      !mode[0] || mode[strspn(mode,"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_")]) return false;
  if (strcmp(mode,t5_mode)) {
    strcpy(t5_mode,mode);
    plog("test5 elite mode=%s",mode);
  }
  return !_stricmp(mode,"Breakthrough0");
}
static unsigned t5_extra_ms,t5_grace;
static bool t5_events;
static volatile LONG t5_counts[4];
/* Each reader needs one complete multiplier. Publish the combined value
   once so a hit never mixes a new global setting with an old role setting. */
static unsigned t5_scale[4]={10000,10000,10000,10000};
static unsigned t5_aim_percent=100;
static bool t5_aim_boost,t5_damage_changed;
static volatile LONG t5_scaled[3],t5_hit_calls,t5_unknown,t5_aim_calls,t5_aim_adjusted;
static volatile LONG64 t5_latest_hit;
static volatile LONG t5_no_amount,t5_aim_ready,t5_firing,t5_aim_spread;
static SRWLOCK t5_hp_lock=SRWLOCK_INIT;
typedef struct { float raw,scaled,before,after; unsigned observed,lowered; } T5Health;
static T5Health t5_hp[2];
static volatile LONG t5_revision;
static _Thread_local struct { const BYTE *frame; float raw,scaled; LONG revision; unsigned role; } t5_pending_hit;
static void t5_read_cavalry(const WCHAR *file);
static void a5_reset_stats(void);

static void t5_reset_combat(void) {
  AcquireSRWLockExclusive(&t5_hp_lock);
  InterlockedIncrement(&t5_revision);
  memset(t5_hp,0,sizeof t5_hp);
  ReleaseSRWLockExclusive(&t5_hp_lock);
  InterlockedExchange(&t5_firing,0);
  InterlockedExchange(&t5_no_amount,0);
  InterlockedExchange(&t5_aim_ready,0);
  InterlockedExchange(&t5_aim_spread,0);
  for (unsigned i=0;i<3;i++) InterlockedExchange(t5_scaled+i,0);
  InterlockedExchange64(&t5_latest_hit,0);
  InterlockedExchange(&t5_hit_calls,0);
  InterlockedExchange(&t5_unknown,0);
  InterlockedExchange(&t5_aim_calls,0);
  InterlockedExchange(&t5_aim_adjusted,0);
  if (alpha5) a5_reset_stats();
}

static bool t5_read_combat(const WCHAR *file) {
  const WCHAR *s=L"OfflineAI";
  static const WCHAR *keys[]={L"player_damage_dealt_percent",L"player_damage_taken_percent",L"ai_damage_percent"};
  unsigned global=profile_uint_setting(file,s,L"soldier_damage_percent",100,200);
  if (global<50) global=100;
  unsigned pct[3];
  bool changed=global!=100;
  for (unsigned i=0;i<3;i++) {
    pct[i]=profile_uint_setting(file,s,keys[i],100,300);
    if (pct[i]<25) pct[i]=100;
    if (pct[i]!=100) changed=true;
    __atomic_store_n(t5_scale+i,global*pct[i],__ATOMIC_RELAXED);
  }
  __atomic_store_n(t5_scale+3,global*100,__ATOMIC_RELAXED);
  __atomic_store_n(&t5_damage_changed,changed,__ATOMIC_RELAXED);
  unsigned aim=profile_uint_setting(file,L"Bots",L"AimErrorPercent",100,400);
  bool boost=alpha_ai && GetPrivateProfileIntW(s,L"AimErrorBoost",0,file)==1;
  __atomic_store_n(&t5_aim_percent,aim,__ATOMIC_RELAXED);
  __atomic_store_n(&t5_aim_boost,boost,__ATOMIC_RELAXED);
  if (alpha_ai) {
    t5_reset_combat();
    plog("solo tuning global=%u dealt=%u taken=%u bots=%u aim=%u boost=%u",global,pct[0],pct[1],pct[2],aim,boost);
    t5_read_cavalry(file);
  }
  return changed;
}

/* Read the same scalar used by the verified Alpha aim producer. Never
   multiply its already-scaled offsets by the full requested value again. */
static float t5_native_error(void) {
  return *(const volatile float *)(repair_mod+(alpha5 ? 0x3cec54 : 0x346558));
}
static void t5_adjust_error(SightAim *aim,float native) {
  if (!(native>=0 && native<=4)) return;
  InterlockedIncrement(&t5_aim_calls);
  unsigned percent=__atomic_load_n(&t5_aim_percent,__ATOMIC_RELAXED);
  float goal=percent*0.01f;
  float yaw=aim->yaw,pitch=aim->pitch;
  if (native && fabsf(goal-native)>=0.0001f) {
    aim->yaw*=goal/native;
    aim->pitch*=goal/native;
  }
  if (aim->ready) InterlockedIncrement(&t5_aim_ready);
  if (aim->yaw!=yaw || aim->pitch!=pitch) InterlockedIncrement(&t5_aim_adjusted);
}

/* Apply the optional error once, after MSK has smoothed its aim and
   decided to fire. Leave the trigger, movement and non-firing frames alone. */
typedef struct { float movement[2],yaw,pitch; BYTE fire; } T5Command;
static void t5_spread_command(T5Command *command,unsigned bot,ULONGLONG now) {
  if (!command->fire || !t5_active() || bot>=254) return;
  InterlockedIncrement(&t5_firing);
  unsigned pct=__atomic_load_n(&t5_aim_percent,__ATOMIC_RELAXED);
  if (pct<=100 || !__atomic_load_n(&t5_aim_boost,__ATOMIC_RELAXED)) return;
  unsigned h=bot_choice_hash((unsigned)((now+bot*83u)/350)*257u+bot+1);
  float radius=fminf(alpha5 ? 0.15f : 0.10f,(pct-100)*0.0005f);
  float x=((float)(h&65535)-32767.5f)/32767.5f;
  float y=((float)(h>>16)-32767.5f)/32767.5f;
  float yaw=command->yaw+radius*x;
  const float turn=6.28318530718f;
  if (yaw<0) yaw+=turn;
  else if (yaw>=turn) yaw-=turn;
  command->yaw=yaw;
  command->pitch=fmaxf(-1.4f,fminf(1.4f,command->pitch+radius*0.5f*y));
  InterlockedIncrement(&t5_aim_spread);
}
static bool t5_grace_active(unsigned team,ULONGLONG since,ULONGLONG now) {
  return t5_grace && t5_human_team(team) && now-since<t5_grace;
}
static bool t5_allowed(enum ClaimKind kind,unsigned team,Addr entity,Addr seats,bool reserve) {
  if (kind==CLAIM_UNKNOWN || !entity || !playing_team(team)) return true;
  unsigned percent=claim_percent[kind];
  bool grace=t5_grace && reserve;
  if (percent==100 && !grace) return true;
  ULONGLONG since=0;
  unsigned rank=claim_vacancy(t5_world,t5_epoch,team,claim_types[kind].pool,entity,seats,&since);
  if (grace && t5_grace_active(team,since,GetTickCount64())) return false;
  if (rank<=percent) return true;
  if (!InterlockedExchange(&t5_blocked,1))
    plog("test5 vehicle stage=reserved kind=%u team=%u percent=%u",kind,team,percent);
  return false;
}

static bool t5_point(const ClaimDeployRow *row,const char *model) {
  enum ClaimKind kind=model ? claim_deploy_kind(model) : CLAIM_HORSE;
  return t5_allowed(kind,row->team,row->point,0,true);
}

static enum ClaimKind t5_model(Addr entity) {
  if (alpha5 && spot_ptr(spot_ptr(entity+0x210))==t5_host+0x2cd8758) return CLAIM_HORSE;
  char model[192];
  if (!read_game_string(spot_ptr(spot_ptr(entity+0x30)+0x1d8),model,sizeof model)) return CLAIM_UNKNOWN;
  return classify_hull(model,repair_mod+MSK_SITE(0x614b0,0x61520,0x7e3e0));
}

#include "test5_cavalry.inc"
#include "alpha5_sight.inc"

/* Only the vehicle-candidate pass reaches here. Both the player roster
   and the live occupant must agree before the extra score is awarded. */
static bool t5_air_target(unsigned team,Addr entity,unsigned range,float distance) {
  if (!playing_team(team) || !(distance>=0 && distance<=range)) return false;
  CrewSnapshot target={0};
  if (!t5_vehicle(entity,&target)) return false;
  Addr other=seat_occupant(&target,0);
  return other && other!=UINTPTR_MAX && spot_int(other+0x1c34)==3-team && spot_ptr(other+0x1d38)==entity;
}
static bool t5_air(const CrewSnapshot *source,Addr entity,unsigned team,float distance) {
  if (!t5_active() || !source || source->entity==entity || !(distance<=t5_air_range)) return false;
  enum ClaimKind plane=classify_hull(source->model,repair_mod+MSK_SITE(0x614b0,0x61520,0x7e3e0));
  if (plane<CLAIM_FIGHTER || plane>CLAIM_HEAVY_BOMBER || !t5_air_target(team,entity,t5_air_range,distance))
    return false;
  return t5_model(entity)==CLAIM_AA;
}

static BYTE t5_claim_enter(Addr player,Addr entity,unsigned seat) {
  if (!seat && t5_owned(player)>=0) {
    if (!claim_active && t5_drive) return t5_enter(player,entity,seat);
    enum ClaimKind kind=t5_model(entity);
    if (!t5_drive && kind<CLAIM_MG) return 0;
    if (claim_active && ((kind>=CLAIM_MG && !fixed_frequency) ||
        !t5_allowed(kind,spot_int(player+0x1c34),entity,spot_ptr(entity+0x1c0),false))) return 0;
  }
  return t5_enter(player,entity,seat);
}

static bool t5_interest(const CrewSnapshot *v,unsigned kind,unsigned team,unsigned bot) {
  const unsigned *counts=(const unsigned *)((const BYTE *)v-(alpha5 ? 0x50 : 0x40));
  if (!kind || kind>3 || !fixed_frequency) return false;
  if (fixed_frequency<100 && bot_choice_hash((unsigned)(GetTickCount64()/4000)*257u+bot)%100>=fixed_frequency)
    return false;
  unsigned total=2+(fixed_frequency>100)+(fixed_frequency>=175);
  unsigned same=1+(fixed_frequency>=(kind==1 ? 200u : 150u));
  if (counts[0]>=total || counts[kind==1 ? 1 : 2]>=same) return false;
  return t5_allowed(kind==1 ? CLAIM_AA : kind==2 ? CLAIM_GUN : CLAIM_MG,team,v->entity,v->seats,false);
}

static uint64_t t5_spread(unsigned bot,unsigned rounds) {
  return mortar_spread(bot,rounds,t5_epoch);
}

static bool t5_position(Addr body,SpotVec *point) {
  return body && ((BYTE (*)(Addr,SpotVec *))(repair_mod+MSK_SITE(0xb3060,0xb3540,0xed7c0)))(body,point);
}

static bool t5_reaction(Addr target,float distance,float seen) {
  return sight_reaction_ms && target && t5_is_human(target,0) && distance>=0 && distance<=8.0f &&
         seen>=0 && seen<sight_reaction_ms*0.001f;
}

/* MSK supplies one ready flag for the native infantry aim result. Keep
   its own misses, aim timing and visibility rejection intact. */
static void t5_aim(SightAim *aim,const BYTE *state,unsigned bot,const BYTE *frame) {
  if (!t5_active() || bot>=254) return;
  if (alpha_ai) t5_adjust_error(aim,t5_native_error());
  if (!aim->ready || !frame[0x28]) return;
  Addr target,body;
  float distance,seen;
  memcpy(&target,state+0x4d8,8);
  memcpy(&body,state+0x4e0,8);
  memcpy(&distance,frame+0x30,4);
  memcpy(&seen,state+0x598+0x14,4);
  bool reaction=t5_reaction(target,distance,seen);
  ULONGLONG now=sight_smoke ? GetTickCount64() : 0;
  bool smoke=sight_smoke && now<__atomic_load_n(&sight_live_until,__ATOMIC_RELAXED);
  if ((!reaction && !smoke) || !body || spot_ptr(target+0x1d18)!=body) return;
  Addr p=spot_ptr(repair_mod+MSK_SITE(0x74c0840,0x75e3df0,0x75bfb00)+bot*8);
  T5BotView live;
  if (!t5_player_view(p,&live) || !live.body || (live.vehicle && live.vehicle!=live.body) ||
      t5_owned(p)!=(int)bot) return;
  Addr soldier=live.body;
  if (reaction && sight_asset_contains(t5_primary[bot],"/Shotguns/")) {
    Addr component=spot_ptr(soldier+0x8e0);
    Addr primary=spot_ptr(spot_ptr(component+0x7c0));
    if (primary && spot_ptr(component)==t5_host+0x2c69858 && spot_ptr(primary)==t5_host+0x2c6e6b8 &&
        primary==((Addr (*)(Addr))(repair_mod+MSK_SITE(0xef0b0,0xef590,0x12a800)))(soldier)) {
      aim->ready=0;
      return;
    }
  }
  if (smoke) {
    SpotVec a,b;
    if (t5_position(soldier,&a) && t5_position(body,&b)) {
      a.y++; b.y++;
      if (sight_obscured(a,b,now)) sight_blind_fire(aim,distance,bot,now);
    }
  }
}

static void t5_smoke_cloud(const BYTE *row,unsigned kind) {
  if (kind!=5 || !t5_active()) return;
  SpotVec land;
  memcpy(&land,row+0x3c,sizeof land);
  if (isfinite(land.x) && isfinite(land.y) && isfinite(land.z)) sight_add_cloud(land,GetTickCount64());
}

static bool t5_ground(enum ClaimKind kind) {
  return kind>=CLAIM_HEAVY && kind<=CLAIM_GROUND_TRANSPORT;
}

/* A held E requests one release. MSK retains the actual player entry check. */
static void t5_request_fixed(Addr player,Addr body,unsigned team,ULONGLONG now) {
  static ULONGLONG start;
  static bool issued;
  if (!t5_fixed_yield || !body || !seat_input_focused() || !(key_state('E')&0x8000) ||
      (key_state(VK_MENU)&0x8000) || (key_state(VK_CONTROL)&0x8000)) {
    start=0; issued=false; return;
  }
  if (!start) start=now;
  if (issued || now-start<180) return;
  issued=true;
  t5_yield_fixed(player,body,team);
}
static void t5_yield_fixed(Addr player,Addr body,unsigned team) {
  SpotVec foot;
  if (!t5_position(body,&foot)) return;
  int match=-1;
  unsigned n=spot_int(repair_mod+MSK_SITE(0x749b910,0x74af338,0x75b66dc));
  if (n>254) return;
  for (unsigned i=0;i<n;i++) {
    Addr p=spot_ptr(repair_mod+MSK_SITE(0x74c0840,0x75e3df0,0x75bfb00)+8*i);
    T5BotView row;
    if (!p || !t5_player_view(p,&row) || row.team!=team || row.seat!=0) continue;
    Addr vehicle=row.vehicle;
    if (!vehicle || vehicle==row.body || t5_owned(p)!=(int)i) continue;
    union { CrewSnapshot v; BYTE native[0x170]; } live={0};
    if (!((BYTE (*)(Addr,void *))(repair_mod+MSK_SITE(0xb3910,0xb3df0,0xee070)))(vehicle,&live) ||
        live.v.entity!=vehicle || !live.v.count || !live.v.seats || seat_occupant(&live.v,0)!=p ||
        !(distance_xz2(foot,live.v.pos)<9 && fabsf(foot.y-live.v.pos.y)<2) ||
        t5_model(vehicle)<CLAIM_MG) continue;
    if (match>=0) return;
    match=(int)i;
  }
  if (match>=0 && spot_ptr(player+0x1d18)==body) {
    t5_leave((unsigned)match,0x5bdca916);
    plog("test5 fixed stage=yield_requested");
  }
}

typedef struct {
  Addr player,vehicle;
  ULONGLONG vacant;
  SpotVec last;
  Addr body;
  unsigned team;
  ULONGLONG ready;
  bool detached;
  bool measured;
} T5Sample;
static T5Sample t5_samples[255];

/* The server must grant a fresh spawn first. Initial spawns and revivals
   have no delay. A detached body may be replaced before permission arrives. */
static void t5_track_body(T5Sample *s,Addr p,unsigned team,Addr body) {
  if (s->player!=p || s->team!=team) *s=(T5Sample){.player=p,.team=team};
  if (body) { s->detached=false; s->ready=0; }
  else if (s->body) s->detached=true;
  s->body=body;
}
static bool t5_deploy_ready(T5Sample *s,Addr player,unsigned team,ULONGLONG now) {
  if (!s->detached || s->player!=player || team!=s->team) return true;
  if (!s->ready) s->ready=now+t5_extra_ms;
  return now>=s->ready;
}
/* MSK caches equipment across lives. Clean up an old assignment at the
   first permission check, but allocate only at a bound infantry point. */
static bool t5_rebuild(Addr player,unsigned bot,unsigned side,ULONGLONG now,bool at_point) {
  BYTE *built=(BYTE *)(repair_mod+MSK_SITE(0x7b291a0,0x7b7c7f0,0x7d021e0)+bot);
  if (*built!=1 || t5_plan[bot].player!=player || (!at_point && !t5_plan[bot].assigned_elite) ||
      t5_for_bot(player,bot,side)) return false;
  unsigned cls=spot_int(repair_mod+MSK_SITE(0x78db5a0,0x78f0db0,0x78d29e0)+4*bot);
  if (cls!=t5_plan[bot].cls) return false;
  if (cls>=6 && cls<=11 && t5_plan[bot].assigned_elite) {
    t5_plan[bot].assigned_elite=false;
    *built=0; /* Never recycle the previous elite's kit into an ordinary life. */
    return true;
  }
  if (!at_point || cls>=4 || !elite_limit || t5_wait_body[bot]==player ||
      t5_requested[side] || now<t5_kit_retry[side]) return false;
  T5Elite *open=NULL;
  unsigned used=0;
  for (unsigned i=0;i<8;i++) {
    T5Elite *seat=&t5_elites[side][i];
    if (seat->player || now<seat->deadline) ++used;
    else if (!open) open=seat;
  }
  if (used>=elite_limit) return false;
  /* Spread new equipment builds over roster samples. Everyone else can
     deploy immediately with their regular MSK equipment. */
  t5_requested[side]=true;
  *open=(T5Elite){.player=player,.bot=bot,.deadline=now+30000};
  *built=0;
  return true;
}

static BYTE t5_permission(Addr controller,Addr player,BotSpawnPermission check) {
  BYTE allowed=check(controller,player);
  T5BotView live;
  if (!allowed || !t5_active() || (!t5_extra_ms && !t5_loadout_ready) ||
      !t5_player_view(player,&live) || live.body) return allowed;
  int bot=t5_owned(player);
  if (bot<0) return allowed;
  unsigned team=live.team;
  ULONGLONG now=GetTickCount64();
  if (t5_extra_ms && !t5_deploy_ready(t5_samples+bot,player,team,now)) return 0;
  if (!t5_loadout_ready || !playing_team(team) || live.vehicle ||
      spot_int(repair_mod+MSK_SITE(0x74bfc20,0x75d3bc0,0x75bd2d0)+4*bot)!=team) return allowed;
  AcquireSRWLockExclusive(&elite_lock);
  bool prepare=t5_rebuild(player,bot,team-1,now,false);
  ReleaseSRWLockExclusive(&elite_lock);
  return prepare ? 0 : allowed;
}

/* MSK has finished applying the equipment. Restore just the deployment
   role, outside the lock. v0.5 reaches this step at the host wave check. */
static BYTE t5_finish_kit(T5KitBuild build,BYTE ok) {
  if (!build.kit) return ok;
  Addr player=build.player;
  unsigned bot=build.bot;
  T5BotView live;
  bool owner=t5_owned(player)==(int)bot && t5_player_view(player,&live) &&
             live.team==build.side+1 && !live.body && !live.vehicle &&
             spot_int(repair_mod+MSK_SITE(0x74bfc20,0x75d3bc0,0x75bd2d0)+4*bot)==live.team;
  bool restored=!build.role;
  if (owner && build.role && spot_ptr(build.row)==build.role) {
    if (spot_ptr(player+0x11a8)==build.kit) t5_set_role(player,build.role);
    restored=spot_ptr(player+0x11a8)==build.role;
  }
  AcquireSRWLockExclusive(&elite_lock);
  if (alpha_ai) log_batch=&t5_build_log;
  T5Elite *seat=t5_for_bot(player,bot,build.side);
  if (seat && seat->kit==build.kit && !seat->spawned) {
    if (!owner || !restored || !ok || !seat->primary) {
      t5_release(seat,GetTickCount64(),!owner ? "owner_changed" :
                 !restored ? "role_restore_failed" : "build_rejected");
      ok=0; /* MSK must rebuild ordinary infantry, not retry this elite. */
    } else if (build.role) {
      plog("test5 elite team=%u bot=%u stage=role_restored",build.side+1,bot);
    }
  }
  if (alpha_ai) log_batch=NULL;
  ReleaseSRWLockExclusive(&elite_lock);
  return ok;
}

typedef BYTE (*T5BuildKit)(Addr,unsigned,Addr);
static BYTE t5_build_kit(Addr player,unsigned bot,Addr context,T5BuildKit native) {
  T5KitBuild build={.player=player,.bot=bot};
  T5KitBuild *outer=t5_building;
  t5_building=&build;
  BYTE ok=native(player,bot,context);
  t5_building=outer;
  return t5_finish_kit(build,ok);
}

/* This call is reached only after MSK has checked the wave, skipped vehicle
   deployment and verified the bound point. Bit 32 asks MSK to return to its
   normal build loop. All actual submission results stay 32-bit and unchanged. */
typedef unsigned (*T5Submit)(Addr,BYTE);
#define T5_REBUILD (UINT64_C(1)<<32)
static uint64_t t5_infantry(Addr service,Addr player,unsigned bot,T5Submit submit) {
  T5BotView live;
  if (!t5_loadout_ready || !t5_active() || bot>=254 || t5_owned(player)!=(int)bot ||
      !t5_player_view(player,&live) || live.body || live.vehicle || !playing_team(live.team) ||
      spot_int(repair_mod+MSK_SITE(0x74bfc20,0x75d3bc0,0x75bd2d0)+4*bot)!=live.team) return submit(service,1);
  unsigned side=live.team-1;
  AcquireSRWLockExclusive(&elite_lock);
  bool rebuild=t5_rebuild(player,bot,side,GetTickCount64(),true);
  T5Elite *seat=t5_for_bot(player,bot,side);
  bool verify=seat && seat->primary && !seat->spawned && !seat->submitted;
  ReleaseSRWLockExclusive(&elite_lock);
  if (rebuild) return T5_REBUILD;
  unsigned result=submit(service,1);
  if (verify) {
    AcquireSRWLockExclusive(&elite_lock);
    seat=t5_for_bot(player,bot,side);
    if (seat && !seat->spawned && !seat->submitted) {
      ULONGLONG now=GetTickCount64();
      if (alpha_ai) log_batch=&t5_build_log;
      plog("test5 elite team=%u bot=%u stage=submit result=%u",side+1,bot,result);
      if (!result) {
        seat->submitted=true;
        seat->deadline=now+30000;
      } else {
        /* No cooldown on rejection. The next MSK build must be ordinary. */
        t5_release(seat,now,"submit_rejected");
        t5_rebuild(player,bot,side,now,false);
      }
      if (alpha_ai) log_batch=NULL;
    }
    ReleaseSRWLockExclusive(&elite_lock);
  }
  return result;
}

/* Verify the actual soldier, the equipped kit visual and a live primary
   linked to the selected asset. A pre-spawn equipment row alone is insufficient. */
static bool t5_live_elite(const T5Elite *seat,bool *visual,bool *bound) {
  Addr hp=spot_ptr(seat->body+0x210);
  float health;
  if (!hp || !spot_read(hp+0x20,&health,sizeof health) || !isfinite(health) || health<=0) return false;
  unsigned offset=spot_int(t5_host+0x3494f10);
  if (offset>=0x1de0 && offset<=0x4000) {
    Addr first=spot_ptr(seat->player+offset+8),end=spot_ptr(seat->player+offset+16);
    *visual=first && end>first && end-first<=128*8 &&
      elite_contains(elite_choices(seat->kit,0x30),spot_ptr(first));
  }
  Addr component=spot_ptr(seat->body+0x8e0);
  if (spot_ptr(component)!=t5_host+0x2c69858) return false;
  Addr begin=spot_ptr(component+0x7c0),end=spot_ptr(component+0x7c8);
  if (!begin || end<=begin || (end-begin)%8 || end-begin>0x200) return false;
  Addr weapon=spot_ptr(begin);
  if (spot_ptr(weapon)!=t5_host+0x2c6e6b8) return false;
  Addr bp=spot_ptr(seat->primary+0xc8);
  *bound=elite_bound_reference(weapon,0x2b0,seat->primary,bp,bp ? spot_ptr(bp+0x40) : 0)!=0;
  return *visual && *bound;
}

/* Reuse the validated snapshot for observations on the same tick. Players
   missing from the server list can still be registered during deployment. */
static void t5_observe_elites(ULONGLONG now,const T5Roster *view) {
  unsigned alive[2]={0},pending=0,accepted=0;
  LogBatch batch;
  batch.used=0;
  log_batch=&batch;
  AcquireSRWLockExclusive(&elite_lock);
  if (t5_build_log.used) {
    batch.used=t5_build_log.used;
    memcpy(batch.text,t5_build_log.text,batch.used+1);
    t5_build_log.used=0;
  }
  t5_refresh(now);
  memset(t5_requested,0,sizeof t5_requested);
  for (unsigned i=0;i<ARRAYSIZE(t5_wait_body);++i) {
    Addr p=t5_wait_body[i];
    if (!p) continue;
    const T5BotView *row=i<view->n ? view->bots+i : NULL;
    if (row && row->player==p) {
      if (row->body) t5_wait_body[i]=0;
    } else if (t5_owned(p)!=(int)i || spot_ptr(p+0x1d18)) t5_wait_body[i]=0;
  }
  for (unsigned side=0;side<2;side++) for (unsigned i=0;i<8;i++) {
    T5Elite *seat=&t5_elites[side][i];
    if (!seat->player) continue;
    Addr p=seat->player;
    const T5BotView *row=seat->bot<view->n ? view->bots+seat->bot : NULL;
    bool known=row && row->player==p;
    if (known ? row->team!=side+1 : (t5_owned(p)!=(int)seat->bot || spot_int(p+0x1c34)!=side+1)) {
      t5_release(seat,now,"owner_changed");
      continue;
    }
    Addr body=known ? row->body : spot_ptr(p+0x1d18);
    if (seat->body && seat->body!=body) {
      t5_release(seat,now,"left");
      continue;
    }
    if (!seat->spawned) {
      if (!seat->body && body) {
        seat->body=body;
        seat->deadline=now+5000;
      }
      bool visual=false,bound=false;
      if (body && seat->primary && t5_live_elite(seat,&visual,&bound)) {
        seat->spawned=true;
        ++t5_total[side];
        plog("test5 elite team=%u bot=%u kit=%s stage=spawned",side+1,seat->bot,elite_names[seat->kind]);
      } else if (now>=seat->deadline) {
        unsigned bot=seat->bot;
        plog("test5 elite bot=%u body=%u visual=%u primary=%u submitted=%u",bot,!!body,visual,bound,seat->submitted);
        t5_release(seat,now,body ? "spawn_unverified" : "not_deployed");
        /* A failed class can prevent another permission callback entirely. */
        if (!body && t5_owned(p)==(int)bot) t5_rebuild(p,bot,side,now,false);
        continue;
      }
    }
    if (seat->spawned) ++alive[side];
    else {
      ++pending;
      if (seat->submitted) ++accepted;
    }
  }
  unsigned state=alive[0]+16*alive[1]+256*pending+65536*accepted;
  if (state!=t5_last_count) {
    plog("test5 elite count active=%u/%u pending=%u total=%u/%u accepted=%u",
         alive[0],alive[1],pending,t5_total[0],t5_total[1],accepted);
    t5_last_count=state;
  }
  ReleaseSRWLockExclusive(&elite_lock);
  log_batch=NULL;
  if (batch.used) log_write(batch.text,batch.used);
}

/* Use the roster only to find a candidate. Revalidate ownership of the
   actual body before changing a hit, including after a transfer or revive. */
static bool t5_bot_victim(Addr body,bool outgoing) {
  unsigned n=spot_int(repair_mod+MSK_SITE(0x749b910,0x74af338,0x75b66dc));
  if (n>254) return false;
  for (unsigned i=0;i<n;i++) {
    T5Sample *s=t5_samples+i;
    if (s->body==body && t5_owned(s->player)==(int)i && spot_ptr(s->player+0x1d18)==body) return true;
  }
  /* A new soldier can take a hit before the next 400 ms roster poll.
     Revalidate the live owner even for a bot-to-bot hit on v0.5. */
  if ((!alpha5 && !outgoing) || !n) return false;
  Addr bots[254];
  if (!spot_read(repair_mod+MSK_SITE(0x74c0840,0x75e3df0,0x75bfb00),bots,n*sizeof(Addr))) return false;
  for (unsigned i=0;i<n;i++)
    if (bots[i] && spot_ptr(bots[i]+0x1d18)==body && t5_owned(bots[i])==(int)i) return true;
  return false;
}
/* The MSK soldier callback has already resolved the source and victim.
   Never treat a raw damage-source handle as a player or use team alone. */
static const BYTE *t5_damage(const BYTE *hit,BYTE *local,Addr attacker,Addr body) {
  if (alpha_ai) t5_pending_hit.frame=NULL;
  if (!t5_events && !__atomic_load_n(&t5_damage_changed,__ATOMIC_RELAXED)) return hit;
  if (!t5_active() || !body) return hit;
  if (alpha_ai) InterlockedIncrement(&t5_hit_calls);
  bool incoming,outgoing;
  if (alpha_server) {
    /* Only scale verified human/bot and bot/bot hits. Leave PvP, unknown
       damage sources and stale slots alone, even with a global multiplier. */
    incoming=t5_is_human(0,body);
    outgoing=attacker && t5_is_human(attacker,0);
    if ((incoming && outgoing) || (!outgoing && t5_owned(attacker)<0)) return hit;
  } else {
    Addr player=t5_human;
    Addr id=spot_ptr(repair_mod+MSK_SITE(0x74c1038,0x7a52d98,0x7c196d8));
    if (!id || spot_ptr(player+0x38)!=id) return hit;
    incoming=spot_ptr(player+0x1d18)==body;
    outgoing=!incoming && (attacker==player || (attacker && spot_ptr(attacker+0x38)==id));
  }
  if (!t5_events && !incoming && !outgoing &&
      __atomic_load_n(t5_scale+2,__ATOMIC_RELAXED)==10000 &&
      __atomic_load_n(t5_scale+3,__ATOMIC_RELAXED)==10000) return hit;
  if (!incoming && !t5_bot_victim(body,outgoing)) {
    if (outgoing) InterlockedIncrement(&t5_unknown);
    return hit;
  }
  unsigned role=incoming ? 1 : outgoing ? 0 : t5_owned(attacker)>=0 ? 2 : 3;
  if (t5_events) InterlockedIncrement(&t5_counts[role]);
  unsigned factor=__atomic_load_n(t5_scale+role,__ATOMIC_RELAXED);
  if (factor==10000) return hit;
  float amount;
  if (!hit || !spot_read((Addr)hit+0x88,&amount,sizeof amount) || !isfinite(amount) || amount<=0) {
    if (alpha_ai && outgoing) InterlockedIncrement(&t5_no_amount);
    return hit;
  }
  const BYTE *result=scaled_hit_copy(hit,local,factor/10000.0f);
  if (alpha_ai && role<3 && result==local) {
    float pair[2]={amount,0};
    memcpy(pair+1,result+0x88,sizeof(float));
    if (pair[0]!=pair[1]) {
      InterlockedIncrement(t5_scaled+role);
      if (outgoing) {
        LONG64 value;
        memcpy(&value,pair,sizeof value);
        InterlockedExchange64(&t5_latest_hit,value);
      }
      if (outgoing || (incoming && t5_owned(attacker)>=0)) {
        t5_pending_hit.frame=local;
        t5_pending_hit.raw=amount;
        t5_pending_hit.scaled=pair[1];
        t5_pending_hit.revision=InterlockedCompareExchange(&t5_revision,0,0);
        t5_pending_hit.role=role;
      }
    }
  }
  return result;
}

/* Match the native before/after values to the same soldier call. MSK
   supplies -1 when it could not validate the health component. */
static void t5_damage_result(const BYTE *frame,float before,float after) {
  if (t5_pending_hit.frame!=frame) return;
  t5_pending_hit.frame=NULL;
  if (!isfinite(before) || !isfinite(after) || before<=0) return;
  AcquireSRWLockExclusive(&t5_hp_lock);
  if (t5_pending_hit.revision==t5_revision) {
    T5Health *hp=t5_hp+t5_pending_hit.role;
    ++hp->observed;
    if (before>after) {
      ++hp->lowered;
      hp->raw=t5_pending_hit.raw;
      hp->scaled=t5_pending_hit.scaled;
      hp->before=before;
      hp->after=after;
    }
  }
  ReleaseSRWLockExclusive(&t5_hp_lock);
}

static void t5_report_combat(void) {
  LONG64 value=InterlockedCompareExchange64(&t5_latest_hit,0,0);
  float pair[2];
  memcpy(pair,&value,sizeof pair);
  AcquireSRWLockShared(&t5_hp_lock);
  T5Health out=t5_hp[0],in=t5_hp[1];
  ReleaseSRWLockShared(&t5_hp_lock);
  plog("solo applied outgoing=%ld incoming=%ld bots=%ld unmatched=%ld last=%.3f/%.3f aim_native=%.2f aim_calls=%ld adjusted=%ld hit_calls=%ld"
       " soldier=1 invalid=%ld ready=%ld firing=%ld spread=%ld hp_samples=%u hp_down=%u hit=%.3f/%.3f hp=%.3f/%.3f"
       " taken_samples=%u taken_down=%u taken_hit=%.3f/%.3f taken_hp=%.3f/%.3f",
       InterlockedCompareExchange(t5_scaled,0,0),InterlockedCompareExchange(t5_scaled+1,0,0),
       InterlockedCompareExchange(t5_scaled+2,0,0),InterlockedCompareExchange(&t5_unknown,0,0),
       pair[0],pair[1],t5_native_error(),InterlockedCompareExchange(&t5_aim_calls,0,0),
       InterlockedCompareExchange(&t5_aim_adjusted,0,0),InterlockedCompareExchange(&t5_hit_calls,0,0),
       InterlockedCompareExchange(&t5_no_amount,0,0),InterlockedCompareExchange(&t5_aim_ready,0,0),
       InterlockedCompareExchange(&t5_firing,0,0),InterlockedCompareExchange(&t5_aim_spread,0,0),
       out.observed,out.lowered,out.raw,out.scaled,out.before,out.after,
       in.observed,in.lowered,in.raw,in.scaled,in.before,in.after);
  t5_report_cavalry();
  if (alpha5 && (t5_features&T5_SIGHT)) a5_report_sight();
}

/* Only measure the patch's periodic work, never report it as frame time. */
static struct {
  unsigned n,samples;
  LONG64 ticks,peak;
  ULONGLONG due;
} t5_cost;

static void t5_record_cost(ULONGLONG now,unsigned n,unsigned registered,LONG64 start) {
  LONG64 dt=spot_enter()-start;
  if (t5_cost.n!=n) {
    t5_cost.n=n;
    t5_cost.samples=0;
    t5_cost.ticks=t5_cost.peak=0;
    memset(&t5_native_roster,0,sizeof t5_native_roster);
  }
  ++t5_cost.samples;
  t5_cost.ticks+=dt;
  if (dt>t5_cost.peak) t5_cost.peak=dt;
  if (now<t5_cost.due) return;
  LARGE_INTEGER hz;
  QueryPerformanceFrequency(&hz);
  double us=1e6/hz.QuadPart;
  plog("test5 perf roster bots=%u registered=%u samples=%u avg_us=%.1f peak_us=%.1f native_calls=%u native_avg_us=%.1f native_peak_us=%.1f"
       " callback_tid=%lu tid_changes=%u callback_max_ms=%.2f callback_over_50ms=%u sim_sets=%lu",
       n,registered,t5_cost.samples,t5_cost.ticks*us/t5_cost.samples,t5_cost.peak*us,
       t5_native_roster.calls,t5_native_roster.calls ? t5_native_roster.sum*us/t5_native_roster.calls : 0.,
       t5_native_roster.peak*us,t5_cadence.tid,t5_cadence.changes,t5_cadence.peak*us/1000.,
       t5_cadence.over50,sim.owner ? sim.count : 0UL);
  t5_cadence.peak=0;
  if (alpha_ai && (t5_features&(T5_HIT|T5_SIGHT))) t5_report_combat();
  t5_cadence.over50=t5_cadence.changes=0;
  memset(&t5_native_roster,0,sizeof t5_native_roster);
  t5_cost.samples=0;
  t5_cost.ticks=t5_cost.peak=0;
  t5_cost.due=now+5000;
}

static void t5_poll_roster(Addr manager,Addr slots,unsigned count,ULONGLONG now);
static unsigned t5_spawns,t5_losses;
static ULONGLONG t5_report;
/* Sample on the simulation thread at a bounded cadence. No player names,
   identities, coordinates, handles or account information leave this routine. */
static void t5_update_world(Addr manager,Addr slots,unsigned count,ULONGLONG now) {
  static ULONGLONG next;
  Addr world=spot_ptr(t5_host+0x39c62e8);
  if (world!=t5_world) {
    if (sim.count) sim_reset();
    t5_world=world;
    if (alpha_ai) t5_reset_cavalry();
    if (alpha_server) t5_server_reset();
    AcquireSRWLockExclusive(&elite_lock);
    if (t5_build_log.used) {
      log_write(t5_build_log.text,t5_build_log.used);
      t5_build_log.used=0;
    }
    __atomic_add_fetch(&t5_list_epoch,1,__ATOMIC_RELAXED);
    memset(t5_elites,0,sizeof t5_elites);
    memset(t5_wait_body,0,sizeof t5_wait_body);
    memset(t5_requested,0,sizeof t5_requested);
    memset(t5_kit_retry,0,sizeof t5_kit_retry);
    t5_mode[0]=0;
    memset(t5_total,0,sizeof t5_total);
    memset(t5_plan,0,sizeof t5_plan);
    memset(t5_primary,0,sizeof t5_primary);
    t5_logged=0;
    t5_filtered=t5_tripwire=0;
    t5_last_count=UINT32_MAX;
    plog("test5 elite stage=world_reset");
    ReleaseSRWLockExclusive(&elite_lock);
    if (sight_smoke || alpha5) {
      AcquireSRWLockExclusive(&sight_lock);
      a5_type_count=0;
      memset(sight_clouds,0,sizeof sight_clouds);
      __atomic_store_n(&sight_live_until,0,__ATOMIC_RELAXED);
      ReleaseSRWLockExclusive(&sight_lock);
      sight_local.soldier=0;
      sight_poll_at=0;
      if (alpha5) t5_reset_combat();
    }
    t5_operations=false;
    t5_human=0;
    for (unsigned i=0;i<4;i++) InterlockedExchange(t5_counts+i,0);
    ++t5_epoch;
    t5_spawns=t5_losses=0;
    memset(&t5_cost,0,sizeof t5_cost);
    memset(&t5_cadence,0,sizeof t5_cadence);
    memset(&t5_native_roster,0,sizeof t5_native_roster);
    memset(t5_samples,0,sizeof t5_samples);
    next=t5_report=0;
  }
  if (sight_smoke && !alpha5 && !alpha_server && t5_human && now>=sight_poll_at) {
    sight_poll_at=now+100;
    sight_poll_soldier(&sight_local,now,t5_human,t5_host+0x2c69858,t5_host+0x2c6e6b8,t5_host+0x2dfbcc8,
                       repair_mod+MSK_SITE(0xafb70,0xb0050,0xea2b0),repair_mod+MSK_SITE(0xb3060,0xb3540,0xed7c0));
  }
  if (claim_active) observe_claim_world(now,world,t5_epoch);
  if (now<next || (!sim.count && !t5_global_driver && !t5_reporting && !t5_grace && !t5_fixed_yield &&
      !(t5_priority&(T5_SEATS|T5_TEAMS)) && !(t5_features&(T5_WAIT|T5_HIT|T5_AIR|T5_OPS|T5_SIGHT)))) return;
  next=now+400;
  t5_poll_roster(manager,slots,count,now);
}

/* Don't allocate the full roster on every simulation tick. */
static __attribute__((noinline)) void t5_poll_roster(Addr manager,Addr slots,unsigned count,ULONGLONG now) {
  LONG64 start=spot_enter();
  T5Match match={0};
  T5Roster view={0};
  bool first_local=!t5_active();
  t5_human=0;
  t5_operations=false;
  if (!t5_scan(slots,count,0,&match,&view) || manager!=spot_ptr(spot_ptr(t5_host+0x39c62e0)+0x68)) {
    if (alpha_server) t5_server_reset();
    if (sim.count) sim_reset();
    return;
  }
  if (alpha_server) t5_server_roster(&view.guests,now);
  unsigned registered=match.members[0]+match.members[1]+match.members[2]-(alpha_server ? view.guests.count : 1);
  sim_sample(registered,now);
  if (first_local && !alpha_server) plog("test5 roster local=1 teams=%u/%u",match.members[1],match.members[2]);
  bool sample=(t5_reporting || t5_events) && now>=t5_report;
  unsigned n=view.n,alive=0,mounted=0,walking=0,still=0;
  t5_human=match.local;
  t5_local_slot=match.local_slot;
  if (alpha5 && sight_smoke) {
    if (t5_human) a5_inventory(t5_human,spot_ptr(t5_human+0x1d18),-1);
    for (unsigned i=0;i<view.guests.count;i++) {
      const T5Guest *g=view.guests.players+i;
      if (t5_guest_live(g,view.guests.slots)) a5_inventory(g->player,g->body,-1);
    }
  }
  if (t5_loadout_ready || (t5_features&T5_OPS))
    t5_operations=t5_live_operations() && (t5_features&T5_OPS);
  if (t5_loadout_ready) t5_observe_elites(now,&view);
  bool track=t5_global_driver || t5_reporting || t5_extra_ms || (t5_features&T5_HIT) || (alpha5 && sight_smoke);
  if (n<t5_cost.n) memset(t5_samples+n,0,(t5_cost.n-n)*sizeof *t5_samples);
  for (unsigned i=0;track && i<n;i++) {
    const T5BotView *row=view.bots+i;
    Addr p=row->player;
    if (!p) { t5_samples[i]=(T5Sample){0}; continue; }
    unsigned team=row->team;
    Addr body=row->body,vehicle=row->vehicle;
    if (body==vehicle) vehicle=0;
    T5Sample *s=&t5_samples[i];
    Addr last=s->player==p ? s->body : 0;
    t5_track_body(s,p,team,body);
    if (alpha5 && sight_smoke && body && !vehicle) a5_inventory(p,body,(int)i);
    if (s->vehicle!=vehicle) { s->vehicle=vehicle; s->vacant=0; s->measured=false; }
    if (body) ++alive;
    if (vehicle) ++mounted;
    if (last && !body) ++t5_losses;
    if (!last && body) ++t5_spawns;
    if (!body) s->measured=false;
    if (sample && t5_reporting && body && !vehicle) {
      SpotVec pos;
      if (t5_position(body,&pos)) {
        if (s->measured) {
          if (distance_xz2(pos,s->last)>=1) walking++; else still++;
        }
        s->last=pos; s->measured=true;
      }
    }
    if (!t5_global_driver || !vehicle || !body || !playing_team(team) || t5_swap.vehicle==vehicle ||
        t5_driver.vehicle==vehicle) continue;
    unsigned seat=row->seat;
    CrewSnapshot v={0};
    if (!seat || !t5_vehicle(vehicle,&v) || seat>=v.count || seat_occupant(&v,seat)!=p ||
        seat_occupant(&v,0)!=0) { s->vacant=0; continue; }
    if (!s->vacant) s->vacant=now;
    if (now<s->vacant+t5_driver_delay) continue;
    s->vacant=now+1500;
    enum ClaimKind kind=t5_model(vehicle);
    if (!t5_ground(kind) || !t5_allowed(kind,team,vehicle,v.seats,false)) continue;
    bool first=true;
    for (unsigned j=1;j<seat;j++) if (t5_owned(seat_occupant(&v,j))>=0) { first=false; break; }
    if (first && t5_owned(p)==(int)i && spot_ptr(p+0x1d38)==vehicle && spot_ptr(p+0x1d18)==body &&
        spot_int(p+0x1c34)==team && spot_int(p+0x1d30)==seat &&
        seat_occupant(&v,seat)==p && !seat_occupant(&v,0)) {
      t5_enter(p,vehicle,0);
      plog("test5 takeover seat=%u confirmed=%u",seat,seat_occupant(&v,0)==p);
    }
  }
  if (sample) {
    if (t5_events) plog("test5 combat outgoing=%ld incoming=%ld bots=%ld other=%ld",
        InterlockedExchange(t5_counts,0),InterlockedExchange(t5_counts+1,0),
        InterlockedExchange(t5_counts+2,0),InterlockedExchange(t5_counts+3,0));
    if (t5_reporting) plog("test5 sample bots=%u alive=%u mounted=%u moving=%u still=%u appeared=%u disappeared=%u",
         n,alive,mounted,walking,still,t5_spawns,t5_losses);
    t5_spawns=t5_losses=0;
    t5_report=now+5000;
  }
  t5_record_cost(now,n,registered,start);
}

R2_DECL(t5_horse); R2_DECL(t5_plane); R2_DECL(t5_tank); R2_DECL(t5_marine);
R2_DECL(t5_correction); R2_DECL(t5_spread); R2_DECL(t5_interest);
static void t5_bl9(const CrewSnapshot *seat,unsigned bot,const SpotVec *direction,float pitch) {
  if (bot<spot_int(repair_mod+MSK_SITE(0x749b910,0x74af338,0x75b66dc)) && bot<254 &&
      t5_owned(spot_ptr(repair_mod+MSK_SITE(0x74c0840,0x75e3df0,0x75bfb00)+8*bot))==(int)bot)
    bl9_axes(repair_mod+MSK_SITE(0x74f5c10,0x764c520,0x776f360),seat,bot,direction,pitch);
}

R2_DECL(t5_aim); R2_DECL(t5_cloud); R2_DECL(t5_ops); R2_DECL(t5_air); R2_DECL(t5_aa); R2_DECL(t5_bl9);
R2_DECL(t5_damage); R2_DECL(t5_hp); R2_DECL(t5_fire); R2_DECL(t5_permission);
R2_DECL(t5_infantry); R2_DECL(t5_build_kit);
R2_DECL(t5_engage);
static GameplayHook t5_rule_hooks[]={
  {0xeb940,8,T5_SIGHT,"\x4a\x8b\x94\x36\xe0\x04\x00\x00",R2_VENEER(t5_aim),(Addr)t5_aim,{0xeb948},{0}},
  {0xf692f,5,T5_SMOKE,"\xc6\x44\xfe\x38\x01",R2_VENEER(t5_cloud),(Addr)t5_smoke_cloud,{0xf6934},{0}},
  {0x1313b6,8,T5_OPS,"\xf3\x0f\x5d\x0d\xb2\x61\x18\x00",R2_VENEER(t5_ops),(Addr)&t5_operations,{0x1313be,0x2b7570},{0}},
  {0x121303,9,T5_AIR,"\x0f\x2f\xf1\x0f\x87\xb3\x03\x00\x00",R2_VENEER(t5_air),(Addr)t5_air,{0x12130c,0x1216bf},{0}},
  {0x123dac,7,T5_AA,"\x48\x8b\x05\x35\x2e\x2c\x00",R2_VENEER(t5_aa),(Addr)&aa_pause_ticks,{0x7b229e8,0x3e6be8,0x123db3},{0}},
  {0x617d4,5,T5_BL9,"\x48\x85\xed\x74\x66",R2_VENEER(bl9_kind),(Addr)is_bl9,{0x617d9,0x61841},{0}},
  {0x121927,5,T5_BL9,"\x83\xff\x01\x75\x18",R2_VENEER(bl9_limits),(Addr)is_bl9,{0x12192c,0x121944,0x12195a},{0}},
  {0x123ba4,6,T5_BL9,"\xc6\x45\x95\x01\xeb\x06",R2_VENEER(t5_bl9),(Addr)t5_bl9,{0x123bb0},{0}},
  {0x109dfc,10,T5_HIT,"\x48\x8b\x05\x05\x12\x7f\x07\x4d\x8b\xc5",R2_VENEER(t5_damage),(Addr)t5_damage,{0x78fb008,0x109e06},{0}},
  {0x109e26,6,T5_SOLO,"\x41\xbc\x01\x00\x00\x00",R2_VENEER(t5_hp),(Addr)t5_damage_result,{0x109e2c},{0}},
  {0xec383,9,T5_SOLO,"\x42\x80\xbc\x36\x0b\x07\x00\x00\x00",R2_VENEER(t5_fire),(Addr)t5_fire,{0xec38c},{0}},
  {0xe9a48,6,T5_SOLO,"\x33\xc0\x48\x89\x45\xb7",R2_VENEER(t5_engage),(Addr)t5_engage,{0xe9a4e,0xe9b10},{0}},
  {0xacc4e,5,T5_WAIT,"\x41\xff\xd0\x84\xc0",R2_VENEER(t5_permission),(Addr)t5_permission,{0xacc53},{0}},
  {0xad336,5,T5_WAIT,"\xff\xd0\x44\x8b\xf0",R2_VENEER(t5_infantry),(Addr)t5_infantry,{0xad33b,0xad17b},{0}},
  {0xacac2,5,T5_WAIT,"\xe8\x79\xe2\xff\xff",R2_VENEER(t5_build_kit),(Addr)t5_build_kit,{0xaad40,0xacac7},{0}},
  {0xa8f44,5,T5_CLAIM,"\x4c\x8b\x7c\x24\x48",R2_VENEER(t5_horse),(Addr)t5_point,{0xa8f49,0xa8c52},{0}},
  {0xa9314,5,T5_CLAIM,"\x4c\x8b\x7c\x24\x48",R2_VENEER(t5_tank),(Addr)t5_point,{0xa9319,0xa90a1},{0}},
  {0xa9381,5,T5_CLAIM,"\x4c\x8b\x7c\x24\x48",R2_VENEER(t5_plane),(Addr)t5_point,{0xa9386,0xa928b},{0}},
  {0xa8070,5,T5_CLAIM,"\x44\x8b\x7c\x24\x30",R2_VENEER(t5_marine),(Addr)t5_point,{0xa8075,0xa8009},{0}},
  {0x149657,8,T5_CLAIM,"\x48\x05\x60\x8d\xd4\x00\xff\xd0",R2_VENEER(p1_call),(Addr)t5_claim_enter,{0x14965f},{0}},
  {0x14a89b,8,T5_CLAIM,"\x48\x05\x60\x8d\xd4\x00\xff\xd0",R2_VENEER(p1_call),(Addr)t5_claim_enter,{0x14a8a3},{0}},
  {0x15c4f7,8,T5_CLAIM,"\x48\x05\x60\x8d\xd4\x00\xff\xd0",R2_VENEER(p1_call),(Addr)t5_claim_enter,{0x15c4ff},{0}},
  {0x15db3f,11,T5_CLAIM,"\x48\x05\x60\x8d\xd4\x00\x45\x8b\xc6\xff\xd0",R2_VENEER(claim_coastal_entry),(Addr)t5_claim_enter,{0x15db4a},{0}},
  {0xaa294,9,T5_CLAIM,"\x44\x8b\x47\x20\x49\x8b\xcf\xff\xd0",R2_VENEER(t5_correction),(Addr)t5_claim_enter,{0xaa29d},{0}},
  {0x148684,10,T5_FIXED,"\x83\x7d\xc0\x02\x0f\x83\x9c\x0b\x00\x00",R2_VENEER(t5_interest),(Addr)t5_interest,{0x148b65,0x14922a},{0}},
  {0x14848d,9,T5_FIXED,"\xf3\x44\x0f\x10\x1d\x76\xf0\x16\x00",R2_VENEER(fixed_weight),(Addr)&fixed_score_weight,{0x148496},{0}},
  {0x14dce2,12,T5_SPREAD,"\xf3\x45\x0f\x5c\x56\x30\xf3\x45\x0f\x5c\x4e\x28",R2_VENEER(t5_spread),(Addr)t5_spread,{0x14dcee},{0}}
};

static bool test5_rules_start(Addr mod,const WCHAR *file) {
  const WCHAR *s=L"OfflineAI";
  t5_features=0;
  sight_smoke=GetPrivateProfileIntW(s,L"smoke_sight",0,file)==1;
  sight_reaction_ms=profile_uint_setting(file,s,L"shotgun_reaction_ms",0,800);
  if (sight_smoke) t5_features|=T5_SMOKE;
  if (sight_smoke || sight_reaction_ms) t5_features|=T5_SIGHT;
  aa_pause_ticks=profile_uint_setting(file,s,L"fixed_aa_pause_ticks",0,31);
  if (aa_pause_ticks) t5_features|=T5_AA;
  if (GetPrivateProfileIntW(s,L"OpsCrowding",0,file)==1) {
    if (!spot_bytes(mod+MSK_SITE(0x1313ac,0x13188c,0x16ec25),"\xf3\x41\x0f\x59\xce\xf3\x41\x0f\x59\xc7",10)) {
      t5_features=0;
      return false;
    }
    t5_features|=T5_OPS;
  }
  t5_air_range=profile_uint_setting(file,s,L"aa_acquisition_m",0,1500);
  if (t5_air_range) t5_features|=T5_AIR;
  if (GetPrivateProfileIntW(s,L"enable_bl9_howitzer",0,file)==1) t5_features|=T5_BL9;
  t5_grace=profile_uint_setting(file,s,L"vehicle_spawn_grace_ms",0,30000);
  if (t5_grace) t5_features|=T5_CLAIM;
  t5_extra_ms=profile_uint_setting(file,s,L"bot_extra_seconds",0,86400)*1000;
  if (t5_extra_ms || t5_loadout_ready) t5_features|=T5_WAIT;
  t5_events=GetPrivateProfileIntW(s,L"observe_combat",0,file)==1;
  if (t5_read_combat(file) || t5_events || alpha_ai) t5_features|=T5_HIT;
  if (alpha_ai) t5_features|=T5_SIGHT|T5_SOLO;
  for (unsigned i=1;i<CLAIM_KINDS;i++) {
    claim_percent[i]=profile_uint_setting(file,s,claim_types[i].key,100,100);
    if (claim_percent[i]!=100) t5_features|=T5_CLAIM;
    if (i>=CLAIM_MG && claim_percent[i]!=100) t5_features|=T5_FIXED;
  }
  mortar_accuracy=profile_uint_setting(file,s,L"aim_accuracy_pct",100,100);
  fixed_frequency=profile_uint_setting(file,s,L"use_frequency_pct",100,200);
  if (mortar_accuracy!=100) t5_features|=T5_SPREAD;
  if (fixed_frequency!=100) t5_features|=T5_FIXED;
  if (!fixed_frequency) t5_features|=T5_CLAIM;
  fixed_score_weight=fixed_frequency ? 600.0f/fixed_frequency : 6;
  if (t5_features && !gameplay_install(mod,t5_features,t5_rule_hooks,ARRAYSIZE(t5_rule_hooks),"test5_rules")) {
    t5_features=t5_grace=0;
    t5_events=sight_smoke=false;
    return false;
  }
  request_timer=GetPrivateProfileIntW(s,L"high_precision_timer",0,file)==1;
  apply_timer_request();
  apply_process_options(profile_uint_setting(file,s,L"boost_priority",0,2),
                        GetPrivateProfileIntW(s,L"disable_power_throttling",0,file)==1);
  claim_active=(t5_features&T5_CLAIM)!=0;
  t5_global_driver=t5_drive && GetPrivateProfileIntW(s,L"GlobalDriver",0,file)==1;
  t5_reporting=GetPrivateProfileIntW(s,L"SampleMovement",0,file)==1;
  t5_fixed_yield=GetPrivateProfileIntW(s,L"FixedYield",0,file)==1;
  plog("test5 rules active mask=%u global_driver=%u yield=%u samples=%u",t5_features,t5_global_driver,t5_fixed_yield,t5_reporting);
  return true;
}
