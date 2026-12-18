/* Only the local soldier's server damage and the local HUD/controller are relevant. */
typedef struct {
  Addr frame;
  unsigned id,victim;
  int attacker,bot,ai;
  float raw,applied;
  unsigned before;
  int after;
  SpotVec dir;
} CombatHit;
static _Thread_local CombatHit combat_hits[4];
static uint64_t hit_recent;
static unsigned hit_recent_gen;
static Addr hit_controller;

/* A time neighbor is not a network hit ID. A round change invalidates cached actors. */
static unsigned hit_nearby(void) {
  uint64_t last=__atomic_load_n(&hit_recent,__ATOMIC_RELAXED);
  return __atomic_load_n(&hit_recent_gen,__ATOMIC_RELAXED)==*(unsigned *)(p1_mod+MOD_GENERATION) &&
         (DWORD)(GetTickCount()-(DWORD)(last>>32))<=1000 ? (unsigned)last : 0;
}
static void hit_server_before(const CombatFrame *f) {
  const BYTE *stack=(const BYTE *)f->rsp;
  if (*(const int *)(stack+0x98)!=-1) return;
  Addr raw=*(const Addr *)(stack+0x90),applied=f->r8;
  float amount;
  if (!spot_read(raw+0x88,&amount,sizeof amount)) amount=NAN;
  if (amount<0) return; /* Healing ticks share this callback; they are not incoming hits. */
  Addr player=observer_damage_player(-1,*(const Addr *)(stack+0xe0));
  if (!player || spot_ptr(player)!=spot_game+PLAYER_VT ||
      (spot_ptr(player+0x38)>>8)==(UINT64_C(0x4246314400000000)>>8)) return;
  unsigned i=0;
  while (i<4 && combat_hits[i].frame && combat_hits[i].frame!=f->rsp) ++i;
  if (i==4) return;
  Addr attacker=*(const Addr *)(stack+0xc8);
  int bot=*(const int *)(stack+0xc0);
  bool resolved=attacker && spot_ptr(attacker)==spot_game+PLAYER_VT;
  bool owned=resolved && (unsigned)bot<255 && spot_ptr(p1_mod+0xbb1c00+8*(unsigned)bot)==attacker;
  Addr identity=resolved && bot<0 ? spot_ptr(attacker+0x38) : 0;
  bool human=identity && (identity>>8)!=(UINT64_C(0x4246314400000000)>>8);
  unsigned id=combat_id();
  CombatHit s={.frame=f->rsp,.id=id,.victim=spot_int(player+0x1d08),
    .attacker=resolved?(int)spot_int(attacker+0x1d08):-1,.bot=owned?bot:-1,
    .ai=owned?1:human?0:-1,.before=*(const unsigned *)(stack+0xc4),.raw=amount};
  /* The stock wrapper itself uses fault-tolerant reads on the incoming record. */
  BYTE flags;
  s.after=spot_read(applied+0xa4,&flags,1)?(int)flags:-1;
  if (raw==applied) s.applied=s.raw;
  else if (!spot_read(applied+0x88,&s.applied,4)) s.applied=NAN;
  if (!spot_read(applied+0x20,&s.dir,sizeof s.dir)) s.dir=(SpotVec){NAN,NAN,NAN};
  combat_hits[i]=s;
  __atomic_store_n(&hit_recent,((uint64_t)GetTickCount()<<32)|id,__ATOMIC_RELAXED);
  __atomic_store_n(&hit_recent_gen,*(unsigned *)(p1_mod+MOD_GENERATION),__ATOMIC_RELAXED);
}
static void hit_server_after(const CombatFrame *f) {
  for (unsigned i=0;i<4;i++) if (combat_hits[i].frame==f->rsp) {
    CombatHit s=combat_hits[i]; combat_hits[i].frame=0;
    combat_emit(CO_HIT,s.ai==1?0:1,"server_damage",
      "hit=%u victim=local victim_slot=%u attacker_slot=%d attacker_bot=%d is_ai=%d dmg_raw=%.4g dmg_applied=%.4g flags_before=%u flags_after=%d dir_vec=%.4g,%.4g,%.4g hp_before=%.4g hp_after=%.4g",
      s.id,s.victim,s.attacker,s.bot,s.ai,s.raw,s.applied,s.before,s.after,
      s.dir.x,s.dir.y,s.dir.z,f->xmm[7][0],f->xmm[0][0]);
    return;
  }
}

typedef struct { Addr frame,controller; SpotVec dir,old; unsigned bits; bool local; } HitPacket;
static _Thread_local HitPacket hit_packets_pending[4];
static unsigned hit_controller_gen;
static void hit_set_controller(Addr controller) {
  __atomic_store_n(&hit_controller,controller,__ATOMIC_RELAXED);
  __atomic_store_n(&hit_controller_gen,*(unsigned *)(p1_mod+MOD_GENERATION),__ATOMIC_RELEASE);
}
static bool hit_is_controller(Addr controller) {
  return controller && __atomic_load_n(&hit_controller_gen,__ATOMIC_ACQUIRE)==*(unsigned *)(p1_mod+MOD_GENERATION) &&
         __atomic_load_n(&hit_controller,__ATOMIC_RELAXED)==controller;
}
static void hit_packet_row(const HitPacket *p,unsigned lane,unsigned neighbor) {
  SpotVec now=lane==4?p->old:*(const SpotVec *)(p->controller+0x130);
  combat_emit(CO_HIT,lane,"client_packet",
    "near_server=%u controller=%p update_bits=0x%x path=%s packet_dir=%.4g,%.4g,%.4g controller_before=%.4g,%.4g,%.4g controller_after=%.4g,%.4g,%.4g ui_hit_sent=%u gameplay_hit_sent=%u origin_only_sent=%u",
    neighbor,(void *)p->controller,p->bits,lane==2?"standard":lane==3?"origin_only":"no_update",
    p->dir.x,p->dir.y,p->dir.z,p->old.x,p->old.y,p->old.z,now.x,now.y,now.z,lane==2,lane==2,lane==3);
}
static void hit_packet_start(const CombatFrame *f) {
  const BYTE *packet=(const BYTE *)f->rdx;
  unsigned bits=packet[0];
  if (!(bits&1)) {
    static _Thread_local unsigned last_clean;
    unsigned neighbor=hit_nearby();
    if (!neighbor || neighbor==last_clean) return;
    Addr controller=spot_ptr(f->rcx+0x50);
    HitPacket p={.controller=controller,.bits=bits};
    if (!hit_is_controller(controller) || !spot_read(f->rdx+0x20,&p.dir,sizeof p.dir) ||
        !spot_read(controller+0x130,&p.old,sizeof p.old)) return;
    last_clean=neighbor;
    hit_packet_row(&p,4,neighbor);
    return;
  }
  Addr controller=*(const Addr *)(f->rcx+0x50);
  if (!controller) return;
  /* Standard calls the setter; origin-only tail-jumps after undoing its frame. */
  Addr inner=f->rsp-(packet[0x38]?0x20:0x130);
  for (unsigned i=0;i<4;i++) if (!hit_packets_pending[i].frame || hit_packets_pending[i].frame==inner) {
    hit_packets_pending[i]=(HitPacket){inner,controller,*(const SpotVec *)(packet+0x20),
        *(const SpotVec *)(controller+0x130),bits,false};
    return;
  }
}
static void hit_packet_owner(const CombatFrame *f) {
  for (unsigned i=0;i<4;i++) {
    HitPacket *p=hit_packets_pending+i;
    if (p->frame!=f->rsp || p->controller!=f->rbx) continue;
    /* Both stock senders compare the resolved local player's controller here. */
    if (*(const Addr *)(f->rax+0x1da8)!=f->rbx) p->frame=0;
    else { p->local=true; hit_set_controller(f->rbx); }
    return;
  }
}
static void hit_packet_sent(const CombatFrame *f,unsigned lane) {
  for (unsigned i=0;i<4;i++) {
    HitPacket *p=hit_packets_pending+i;
    if (p->frame!=f->rsp || p->controller!=f->rbx) continue;
    p->frame=0;
    if (p->local || hit_is_controller(p->controller)) hit_packet_row(p,lane,hit_nearby());
    return;
  }
}
static void hit_standard(const CombatFrame *f) { hit_packet_sent(f,2); }
static void hit_origin_only(const CombatFrame *f) { hit_packet_sent(f,3); }

typedef struct { Addr frame,widget; SpotVec origin; float strength,angle; } HitIndicator;
static _Thread_local HitIndicator hit_indicators[2];
static void hit_indicator_appended(const CombatFrame *f) {
  Addr ret=*(const Addr *)(f->rsp+0x1b8);
  bool vehicle=ret==spot_game+0x82e7f5d;
  if (!vehicle && ret!=spot_game+0x82e7fbc) return;
  hit_indicators[vehicle]=(HitIndicator){f->rsp+0x1c0,f->r15,*(const SpotVec *)(f->r14+0x20),
      *(const float *)(f->r14+0x14),*(const float *)(f->r14+0x38)};
}
static void hit_hud_hp(const CombatFrame *f,bool vehicle) {
  static _Thread_local unsigned sampled[2];
  float old=*(const float *)(f->rbx+(vehicle?0x64:0x60)),hp=f->xmm[vehicle?6:7][0];
  if (!hit_is_controller(f->rsi)) hit_set_controller(f->rsi);
  HitIndicator *ind=hit_indicators+vehicle;
  bool appended=ind->frame==f->rsp && ind->widget==f->rbx;
  ind->frame=0;
  unsigned neighbor=hit_nearby();
  bool drop=hp<old && old>0;
  if (!drop && !appended && (!neighbor || sampled[vehicle]==neighbor)) return;
  sampled[vehicle]=neighbor;
  SpotVec dir=*(const SpotVec *)(f->rsi+0x130);
  combat_emit(CO_HIT,drop||appended?(vehicle?6:5):7,"hud_hp",
    "near_server=%u controller=%p subject=%s hp_before=%.4g hp_after=%.4g hp_delta=%.4g controller_dir=%.4g,%.4g,%.4g indicator_appended=%u indicator_origin=%.4g,%.4g,%.4g strength=%.4g angle=%.4g",
    neighbor,(void *)f->rsi,vehicle?"vehicle":"soldier",old,hp,hp-old,dir.x,dir.y,dir.z,appended,
    appended?ind->origin.x:0,appended?ind->origin.y:0,appended?ind->origin.z:0,appended?ind->strength:0,appended?ind->angle:0);
}
static void hit_hud_soldier(const CombatFrame *f) { hit_hud_hp(f,false); }
static void hit_hud_vehicle(const CombatFrame *f) { hit_hud_hp(f,true); }

static const CombatSite hit_mod_sites[]={
  {0x6aa51,8,"\x48\x8b\x94\x24\x88\x00\x00\x00",hit_server_before,CO_COPY},
  {0x6aa72,8,"\x48\x8b\x84\x24\xb0\x00\x00\x00",hit_server_after,CO_COPY}
};
static const CombatSite hit_game_sites[]={
  {0x602b634,6,"\xf6\x02\x01\x49\x89\xd1",hit_packet_start,CO_COPY},
  {0x603544e,7,"\x48\x39\x98\xa8\x1d\x00\x00",hit_packet_owner,CO_COPY},
  {0x6035876,7,"\x48\x39\x98\xa8\x1d\x00\x00",hit_packet_owner,CO_COPY},
  {0x6035520,7,"\x48\x8b\x8b\x08\x01\x00\x00",hit_standard,CO_COPY},
  {0x60358ad,5,"\x48\x8d\x4c\x24\x30",hit_origin_only,CO_COPY},
  {0x183365c,8,"\x49\x8d\x4f\x58\x48\x83\x39\x00",hit_indicator_appended,CO_COPY},
  {0x82e7fc7,5,"\xf3\x0f\x11\x7b\x60",hit_hud_soldier,CO_COPY},
  {0x82e7f62,5,"\xf3\x0f\x11\x73\x64",hit_hud_vehicle,CO_COPY}
};
