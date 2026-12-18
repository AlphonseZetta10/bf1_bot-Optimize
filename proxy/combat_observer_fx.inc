/* The HE firing snapshot names the exact BulletEntityData. Do not interpret
   the BulletEntityData-only DudExplosion offset on arbitrary projectiles. */
static void bomb_detonation(Addr entity);
enum { FX_SHOT,FX_S_CREATE,FX_S_TRIGGER,FX_C_CREATE,FX_C_TRIGGER,FX_C_SEND,FX_C_EFFECT,FX_OTHER };
typedef struct { Addr owner,normal,dud; DWORD ms; unsigned id; } FxShot;
typedef struct { Addr entity,data; SpotVec pos; DWORD ms; unsigned id; } FxInstance;
static SRWLOCK fx_lock=SRWLOCK_INIT;
static LONG64 fx_contention_skips;
static unsigned fx_controls[2]; /* Split the shared control lane between server and client. */
static struct {
  unsigned generation,shots,next[2][2];
  FxShot shot[16];
  FxInstance recent[2][2][16]; /* separate HE and control windows in each realm */
} fx_cache;

static bool fx_full(unsigned lane) {
  return __atomic_load_n(&combat_log->used[CO_FX][lane],__ATOMIC_RELAXED)>=CO_QUOTA;
}
static bool fx_lock_round(void) {
  if (!TryAcquireSRWLockExclusive(&fx_lock)) {
    InterlockedIncrement64(&fx_contention_skips);
    return false;
  }
  unsigned gen=__atomic_load_n((unsigned *)(p1_mod+MOD_GENERATION),__ATOMIC_RELAXED);
  if (fx_cache.generation!=gen) {
    memset(&fx_cache,0,sizeof fx_cache);
    fx_cache.generation=gen;
  }
  return true;
}
static void fx_mortar(const CombatFrame *f) {
  if (fx_full(FX_SHOT)) {
    unsigned i=FX_S_CREATE;
    while (i<=FX_C_EFFECT && fx_full(i)) ++i;
    if (i>FX_C_EFFECT) return;
  }
  char name[128];
  if (!read_game_string(f->rbp+0x340,name,sizeof name) ||
      _stricmp(name,"Gameplay/Gadgets/Support/Mortar/Mortar_Deployed_HE")) return;
  Addr weapon=spot_ptr(f->rbp+0x10),bullet=spot_ptr(f->rbp+0x18);
  Addr primary=spot_ptr(spot_ptr(weapon+0x130)+0x10),bp=spot_ptr(primary+0xf0);
  Addr normal=0,dud=0;
  if (bullet && elite_read_name(bp,name,sizeof name) &&
      !_stricmp(name,"Gameplay/Gadgets/Support/Mortar/Mortar_Projectile_Frag") && spot_ptr(bp+0x40)==bullet) {
    normal=spot_ptr(bullet+0xb8); dud=spot_ptr(bullet+0x138);
  }
  unsigned bot=(unsigned)f->r13,id=combat_id();
  Addr owner=bot<255?spot_ptr(p1_mod+0xbb1c00+8*bot):0;
  if (!fx_lock_round()) return;
  fx_cache.shot[fx_cache.shots++%16]=(FxShot){owner,normal,dud,GetTickCount(),id};
  ReleaseSRWLockExclusive(&fx_lock);
  combat_emit(CO_FX,FX_SHOT,"mortar_shot",
    "shot=%u bot=%u owner=%p mortar=%p rounds=%u projectile=%p normal_data=%p dud_data=%p contention_skips=%llu",
    id,bot,(void *)owner,(void *)spot_ptr(f->rbx+8),spot_int(f->rbx+0x64),(void *)bullet,(void *)normal,(void *)dud,
    (unsigned long long)__atomic_load_n(&fx_contention_skips,__ATOMIC_RELAXED));
}

/* Position on the client can be displaced 0.2 m along the impact normal.
   There is no replicated instance ID at these sites: report the number of
   compatible peers and only name one when unambiguous. */
static void fx_stage(Addr entity,unsigned stage,Addr selected,unsigned handle) {
  static const char *const events[]={"","server_created","server_detonated","client_created",
    "client_trigger","client_collision_sent","client_effect"};
  if (fx_full(stage) && fx_full(FX_OTHER)) return;
  Addr data=*(const Addr *)(entity+0x28);
  SpotVec pos=*(const SpotVec *)(entity+0x40);
  bool client=stage>=FX_C_CREATE,ctor=stage==FX_S_CREATE || stage==FX_C_CREATE;
  Addr weak=ctor?0:spot_ptr(spot_ptr(entity+(client?0xb228:0x80)));
  Addr owner=weak?weak-8:0;
  unsigned matches=0,shot=0,peers=0,peer=0;
  bool normal=false,dud=false;
  if (!fx_lock_round()) return;
  DWORD now=GetTickCount();
  if (!fx_cache.shots) { ReleaseSRWLockExclusive(&fx_lock); return; }
  for (unsigned i=0;data && i<16;i++) {
    const FxShot *s=&fx_cache.shot[i];
    if (!s->id || (s->normal!=data && s->dud!=data)) continue;
    normal|=s->normal==data; dud|=s->dud==data;
    if (now-s->ms<=16000 && (client || !owner || owner==s->owner)) { shot=s->id; ++matches; }
  }
  unsigned he=normal||dud,lane=he?stage:FX_OTHER;
  if (fx_full(lane) || (!he && (fx_controls[client]>=CO_QUOTA/2 ||
      now-fx_cache.shot[(fx_cache.shots-1)%16].ms>16000))) {
    ReleaseSRWLockExclusive(&fx_lock); return;
  }
  if (!he) ++fx_controls[client];
  FxInstance *own=fx_cache.recent[client][he],*other=fx_cache.recent[!client][he],*record=NULL;
  for (unsigned i=0;i<16;i++) {
    if (own[i].entity==entity && own[i].data==data) record=own+i;
    if (!data || !other[i].id || other[i].data!=data || now-other[i].ms>2000) continue;
    float x=pos.x-other[i].pos.x,y=pos.y-other[i].pos.y,z=pos.z-other[i].pos.z;
    if (x*x+y*y+z*z<=0.75f*0.75f) { ++peers; peer=other[i].id; }
  }
  if (ctor || !record) {
    if (!record) record=own+(fx_cache.next[client][he]++%16);
    *record=(FxInstance){entity,data,pos,now,combat_id()};
  }
  unsigned id=record->id;
  ReleaseSRWLockExclusive(&fx_lock);
  Addr effect=spot_ptr(data+0x60),friendly=spot_ptr(data+0x68);
  float delay=0;
  bool have_delay=spot_read(data+0xc0,&delay,sizeof delay);
  int duplicate=stage==FX_C_TRIGGER?!!(*(const BYTE *)(entity+0xb428)&2):-1;
  combat_emit(CO_FX,lane,events[stage],
    "instance=%u entity=%p data=%p pos=%.5g,%.5g,%.5g owner=%p is_dud=%d spawn_delay=%.5g delay_read=%d fx=%p friendly_fx=%p shot_candidate=%u shot_choices=%u peer_candidate=%u peer_choices=%u already_triggered=%d collision_sent=%d selected_fx=%p submitted=%d handle=0x%x contention_skips=%llu",
    id,(void *)entity,(void *)data,pos.x,pos.y,pos.z,(void *)owner,normal!=dud?(int)dud:-1,delay,(int)have_delay,
    (void *)effect,(void *)friendly,matches==1?shot:0,matches,peers==1?peer:0,peers,duplicate,
    stage==FX_C_SEND?1:duplicate==1?0:-1,(void *)selected,stage==FX_C_EFFECT?!!selected:-1,selected?handle:0,
    (unsigned long long)__atomic_load_n(&fx_contention_skips,__ATOMIC_RELAXED));
}
static void fx_server_created(const CombatFrame *f) { fx_stage(f->r14,FX_S_CREATE,0,0); }
static void fx_server_trigger(const CombatFrame *f) {
  bomb_detonation(f->rcx); /* shared authoritative trigger, including zero-candidate bombs */
  fx_stage(f->rcx,FX_S_TRIGGER,0,0);
}
static void fx_client_created(const CombatFrame *f) { fx_stage(f->r14,FX_C_CREATE,0,0); }
static void fx_client_trigger(const CombatFrame *f) { fx_stage(f->rcx,FX_C_TRIGGER,0,0); }
static void fx_client_sent(const CombatFrame *f) { fx_stage(f->rbx,FX_C_SEND,0,0); }
static void fx_client_effect(const CombatFrame *f) { fx_stage(f->rdi,FX_C_EFFECT,f->rbp,(unsigned)f->rbx); }
static const CombatSite fx_mod_sites[]={
  {0x8e73e,5,"\xe8\x9d\x70\x03\x00",fx_mortar,CO_CALL}
};
static const CombatSite fx_game_sites[]={
  {0x62bc674,5,"\x48\x8b\x5c\x24\x48",fx_server_created,CO_COPY},
  {0xd2ecb0,6,"\x40\x55\x41\x54\x41\x55",fx_server_trigger,CO_COPY},
  {0x5e58944,5,"\x48\x8b\x5c\x24\x58",fx_client_created,CO_COPY},
  {0x5ea6864,7,"\x0f\xb6\x81\x28\xb4\x00\x00",fx_client_trigger,CO_COPY},
  {0x5ea699c,8,"\x48\x8d\x8c\x24\x80\x00\x00\x00",fx_client_sent,CO_COPY},
  {0xba3aef,8,"\x4c\x8d\x9c\x24\x10\x01\x00\x00",fx_client_effect,CO_COPY}
};
