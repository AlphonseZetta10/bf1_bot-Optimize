/* L30 Seat 1: join physics candidates to the server blast, not the nearest timestamp. */
typedef struct { LONG active; Addr entity,data; unsigned generation,id; } BombMark;
static BombMark bomb_marks[CO_QUOTA];
static LONG bomb_used;
static bool bomb_room(unsigned lane) {
  return __atomic_load_n(&combat_log->used[CO_BOMB][lane],__ATOMIC_RELAXED)<CO_QUOTA;
}
static unsigned bomb_generation(void) {
  return __atomic_load_n((unsigned *)(p1_mod+MOD_GENERATION),__ATOMIC_RELAXED);
}
static unsigned bomb_lookup(Addr entity,bool retire) {
  unsigned n=(unsigned)__atomic_load_n(&bomb_used,__ATOMIC_ACQUIRE);
  for (unsigned i=n<CO_QUOTA?n:CO_QUOTA;i;i--) {
    BombMark *m=&bomb_marks[i-1];
    if (!__atomic_load_n(&m->active,__ATOMIC_ACQUIRE) || m->entity!=entity) continue;
    if (retire) { __atomic_store_n(&m->active,0,__ATOMIC_RELEASE); continue; }
    return m->generation==bomb_generation() && spot_ptr(entity+0x28)==m->data ? m->id:0;
  }
  return 0;
}
static Addr bomb_weak(Addr field) {
  Addr p=spot_ptr(spot_ptr(field));
  return p?p-8:0;
}
static float bomb_float(Addr a) {
  float v;
  return spot_read(a,&v,sizeof v)?v:NAN;
}
static int bomb_kind(Addr target) {
  Addr vt=spot_ptr(target);
  return vt==spot_game+SOLDIER_VT?1:vt==spot_game+VEHICLE_VT?2:0;
}
static const char *bomb_kind_name(int k) { return k==1?"soldier":k==2?"vehicle":"other"; }
static float bomb_hp(Addr target,int k) {
  Addr hp=spot_ptr(target+0x210),vt=spot_ptr(hp);
  if (k==1 && vt==spot_game+SOLDIER_HP_VT) return bomb_float(hp+0x20);
  if (k==2 && vt==spot_game+VEHICLE_HP_VT && spot_ptr(hp+0x78))
    return ((float (*)(Addr))(spot_game+VEHICLE_HP))(hp); /* Original read-only parts aggregate. */
  return NAN;
}
static void bomb_detonation(Addr entity) {
  bomb_lookup(entity,true); /* A pool address may now belong to a different detonation. */
  if (__atomic_load_n(&bomb_used,__ATOMIC_RELAXED)>=CO_QUOTA) return;
  Addr data=spot_ptr(entity+0x28);
  float p[10]; /* ExplosionEntityData +98: max ray, inner, damage, outer, impulse, shock, ... camera. */
  if (!spot_read(data+0x98,p,sizeof p) || p[1]!=6 || p[3]!=12 || p[2]<80) return;
  Addr owner=bomb_weak(entity+0x80);
  bool valid=owner && spot_ptr(owner)==spot_game+PLAYER_VT;
  Addr mount=valid?spot_ptr(owner+0x1d38):0;
  int seat=mount?(int)spot_int(owner+0x1d30):-1;
  char model[144],effect[112];
  bool l30=mount && read_game_string(spot_ptr(spot_ptr(mount+0x30)+0x1d8),model,sizeof model) &&
           !_stricmp(model,"Gameplay/Vehicles/GER_Zeppelin_L30/GER_Zeppelin_L30");
  bool signature=p[0]==2 && p[2]==100 && p[4]==5000 && p[5]==1 && p[6]==30 && p[7]==500 &&
                 p[8]==.5f && p[9]==3 && spot_int(data+0x80)==946503680 &&
                 elite_read_name(spot_ptr(data+0x60),effect,sizeof effect) &&
                 !_stricmp(effect,"Sound/Core/Explosions/SFX_Explosion_Extra_Large");
  if (!signature && !(l30 && seat==0)) return;
  unsigned i=(unsigned)InterlockedIncrement(&bomb_used)-1;
  if (i>=CO_QUOTA) return;
  BombMark *m=&bomb_marks[i];
  m->entity=entity;m->data=data;m->generation=bomb_generation();m->id=combat_id();
  __atomic_store_n(&m->active,1,__ATOMIC_RELEASE);
  SpotVec origin=*(const SpotVec *)(entity+0x40);
  combat_emit(CO_BOMB,0,"detonation",
    "blast=%u entity=%p data=%p match=%s signature=%u origin=%.5g,%.5g,%.5g attacker=%p attacker_slot=%d mount_now=%p seat_now=%d blast_damage=%.5g inner=%.5g outer=%.5g",
    m->id,(void *)entity,(void *)data,l30 && seat==0?"l30_seat0":"stock_signature",(unsigned)signature,
    origin.x,origin.y,origin.z,(void *)owner,valid?(int)spot_int(owner+0x1d08):-1,(void *)mount,seat,p[2],p[1],p[3]);
}
static void bomb_broadphase(const CombatFrame *f) {
  unsigned id=bomb_lookup(f->rdi,false);
  if (id) combat_emit(CO_BOMB,7,"broadphase","blast=%u physics_handles=%llu",id,
      (unsigned long long)(f->r14>*(const Addr *)(f->rbp+0x20)?0:f->r13));
}

typedef struct { Addr frame,target; unsigned id; int kind; const char *gate; } BombCandidate;
static _Thread_local BombCandidate bomb_candidates[4];
static void bomb_candidate(const CombatFrame *f) {
  unsigned id=bomb_lookup(f->rdi,false);
  if (!id) return;
  int k=bomb_kind(f->rbx);
  if (!k || !bomb_room(k)) return;
  for (unsigned i=0;i<4;i++) if (!bomb_candidates[i].frame) {
    const char *gate=bomb_weak(f->rdi+0x128)==f->rbx?"ignored_entity":!f->r15?"no_physics_component":"data_type_gate";
    bomb_candidates[i]=(BombCandidate){f->rsp,f->rbx,id,k,gate};return;
  }
}
static void bomb_candidate_pass(const CombatFrame *f) {
  for (unsigned i=0;i<4;i++) if (bomb_candidates[i].frame==f->rsp)
    bomb_candidates[i].gate="forwarded";
}
static void bomb_candidate_end(const CombatFrame *f) {
  for (unsigned i=0;i<4;i++) if (bomb_candidates[i].frame==f->rsp) {
    BombCandidate c=bomb_candidates[i];bomb_candidates[i].frame=0;
    combat_emit(CO_BOMB,c.kind,"candidate","blast=%u target=%p kind=%s broadphase=%s",
                c.id,(void *)c.target,bomb_kind_name(c.kind),c.gate);return;
  }
}
/* Both exits of the virtual +0x30 interface. Sample XMM0 after the real multiply. */
typedef struct { Addr frame,target; unsigned id; } BombScale;
static _Thread_local BombScale bomb_scales[4];
static void bomb_scale_begin(const CombatFrame *f) {
  if (!bomb_room(3)) return;
  unsigned id=bomb_lookup(f->rcx-0x30,false);
  if (id) for (unsigned i=0;i<4;i++) if (!bomb_scales[i].frame) {
    bomb_scales[i]=(BombScale){f->rsp,f->r8,id};return;
  }
}
static void bomb_scale_end(const CombatFrame *f,bool character) {
  for (unsigned i=0;i<4;i++) if (bomb_scales[i].frame==f->rsp+0x28) {
    BombScale s=bomb_scales[i];bomb_scales[i].frame=0;
    int k=bomb_kind(s.target);
    if (k) combat_emit(CO_BOMB,3,"scale",
      "blast=%u target=%p kind=%s character_branch=%d multiplier=%.5g computed_base=%.5g",
      s.id,(void *)s.target,bomb_kind_name(k),character,character?bomb_float(s.target+0x268):1.,f->xmm[0][0]);
    return;
  }
}
static void bomb_scale_character(const CombatFrame *f) { bomb_scale_end(f,true); }
static void bomb_scale_other(const CombatFrame *f) { bomb_scale_end(f,false); }

static LONG bomb_clear_rays;
static void bomb_ray(const CombatFrame *f,bool part) {
  if (!bomb_room(4)) return;
  unsigned id=bomb_lookup(f->rsi,false);
  if (!id) return;
  int k=bomb_kind(f->r14);
  if (!k) return;
  bool hit=part?(BYTE)f->rbp!=0:f->rax && *(const BYTE *)(f->rax+0x14);
  unsigned mask=!part && hit?*(const unsigned *)(f->rax+0x10):0;
  bool veto=hit && (part?!*(const BYTE *)(f->rbx+0x9c):(!(BYTE)f->r15 || !(mask&0x8000)));
  if (!veto && (__atomic_load_n(&bomb_clear_rays,__ATOMIC_RELAXED)>=8 ||
                InterlockedIncrement(&bomb_clear_rays)>8)) return;
  combat_emit(CO_BOMB,4,"ray_result","blast=%u target=%p kind=%s path=%s ray_hit=%d mask=%x veto=%s",
    id,(void *)f->r14,bomb_kind_name(k),part?"part":"dynamic",hit,mask,veto?"occlusion":"none");
}
static void bomb_ray_dynamic(const CombatFrame *f) { bomb_ray(f,false); }
static void bomb_ray_part(const CombatFrame *f) { bomb_ray(f,true); }

static void bomb_radius_removed(const CombatFrame *f) {
  unsigned id=bomb_lookup(f->rsi,false);int k;
  if (id && (k=bomb_kind(f->r14)))
    combat_emit(CO_BOMB,4,"filter","blast=%u target=%p kind=%s veto=radius distance=%.5g outer=%.5g wave_limit=%.5g",
      id,(void *)f->r14,bomb_kind_name(k),f->xmm[11][0],f->xmm[12][0],f->xmm[13][0]);
}
static void bomb_owner_gate(const CombatFrame *f,bool vehicle) {
  unsigned id=bomb_lookup(f->rsi,false);
  if (id && f->rbx==spot_ptr(vehicle?f->rdx+0xa8:f->rdi+0x288))
    combat_emit(CO_BOMB,4,"filter","blast=%u target=%p kind=%s veto=owner",id,(void *)f->rdi,
                vehicle?"vehicle":"character");
}
static void bomb_owner_seat(const CombatFrame *f) { bomb_owner_gate(f,true); }
static void bomb_owner_body(const CombatFrame *f) { bomb_owner_gate(f,false); }

typedef struct {
  Addr frame,target;unsigned id;int kind;float damage,before,at_dispatch,material,weight;bool called,part;
} BombApply;
static _Thread_local BombApply bomb_applications[4];
static void bomb_apply_begin(const CombatFrame *f,bool part) {
  unsigned id=bomb_lookup(part?f->r15:f->rsi,false);
  if (!id) return;
  Addr target=part?*(const Addr *)(f->rbp+0xc8):f->r13;
  int k=bomb_kind(target);
  if (k && bomb_room(k==1?5:6)) for (unsigned i=0;i<4;i++) if (!bomb_applications[i].frame) {
    float before=bomb_hp(target,k),damage=f->xmm[part?7:8][0];
    bomb_applications[i]=(BombApply){f->rsp,target,id,k,damage,before,part?before:NAN,
      part?damage:f->xmm[0][0],part?NAN:bomb_float(f->rbp+0x1d8),part,part};return;
  }
}
static void bomb_dynamic_begin(const CombatFrame *f) { bomb_apply_begin(f,false); }
static void bomb_part_begin(const CombatFrame *f) { bomb_apply_begin(f,true); }
static void bomb_dynamic_dispatch(const CombatFrame *f) {
  for (unsigned i=0;i<4;i++) if (bomb_applications[i].frame==f->rsp) {
    BombApply *s=&bomb_applications[i];s->called=true;s->at_dispatch=bomb_hp(s->target,s->kind);return;
  }
}
static void bomb_apply_end(const CombatFrame *f) {
  for (unsigned i=0;i<4;i++) if (bomb_applications[i].frame==f->rsp) {
    BombApply a=bomb_applications[i];bomb_applications[i].frame=0;
    float after=bomb_hp(a.target,a.kind);
    combat_emit(CO_BOMB,a.kind==1?5:6,"application",
      "blast=%u target=%p kind=%s path=%s computed_damage=%.5g dispatched=%d veto=%s hp_before=%.5g hp_after=%.5g hp_delta=%.5g hp_at_dispatch=%.5g radial_material_damage=%.5g ray_weight=%.5g",
      a.id,(void *)a.target,bomb_kind_name(a.kind),a.part?"part":"dynamic",a.damage,a.called,
      a.called?"none_at_dispatch":"target_predicate",a.before,after,after-a.before,a.at_dispatch,a.material,a.weight);return;
  }
}
static const CombatSite bomb_game_sites[]={
  {0xd2f207,8,"\x4c\x3b\x75\x20\x4c\x0f\x47\xee",bomb_broadphase,CO_COPY},
  {0xd2f2e0,7,"\x48\x8b\x87\x28\x01\0\0",bomb_candidate,CO_COPY},
  {0xd2f396,6,"\x4d\x8b\xc7\x48\x8b\xd3",bomb_candidate_pass,CO_COPY},
  {0xd2f3a5,7,"\x49\x83\xc6\x08\x49\xff\xc4",bomb_candidate_end,CO_COPY},
  {0xd268ea,7,"\x48\x39\x9a\xa8\0\0\0",bomb_owner_seat,CO_COPY},
  {0xd26920,7,"\x48\x3b\x9f\x88\x02\0\0",bomb_owner_body,CO_COPY},
  {0xd3dfd5,7,"\xc7\x47\x28\xff\xff\xff\xff",bomb_ray_dynamic,CO_COPY},
  {0xd3d58b,10,"\xc7\x83\x94\0\0\0\xff\xff\xff\xff",bomb_ray_part,CO_COPY},
  {0xd3e383,5,"\xe8\x28\x77\x5b\xff",bomb_radius_removed,CO_CALL},
  {0x62c5ec0,5,"\x48\x89\x5c\x24\x08",bomb_scale_begin,CO_COPY},
  {0x62c5f0a,5,"\x48\x8b\x5c\x24\x30",bomb_scale_character,CO_COPY},
  {0x62c5f2a,5,"\x48\x83\xc4\x20\x5f",bomb_scale_other,CO_COPY},
  {0x62c9beb,7,"\x48\x8b\x06\x41\x0f\x28\xd8",bomb_dynamic_begin,CO_COPY},
  {0x62c9db8,5,"\x48\x8d\x54\x24\x60",bomb_dynamic_dispatch,CO_COPY},
  {0x62c9dca,5,"\xe8\x21\x43\x54\xfc",bomb_apply_end,CO_CALL},
  {0x62c9e13,8,"\x4c\x8d\x9c\x24\x70\x02\0\0",bomb_apply_end,CO_COPY},
  {0x62c96e5,5,"\x48\x8d\x54\x24\x70",bomb_part_begin,CO_COPY},
  {0x62c96f4,8,"\x4c\x8d\x9c\x24\x80\x01\0\0",bomb_apply_end,CO_COPY}
};
