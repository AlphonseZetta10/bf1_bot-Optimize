/* BF1BOT v0.3 door registry. Registration and transit both hold its native lock. */
typedef struct {
  Addr entity, mesh, world;
  SpotVec centre, normal;
  BYTE bounds[72];
  float floor, width, height;
  unsigned grid, state, locked;
  int link[2];
  uint64_t next_probe, next_use;
  BYTE geometry, usable, sampled, pad[5];
} Door;
typedef struct {
  Addr life, entity, world;
  unsigned slot, phase, detours;
  SpotVec enter, exit;
  float side;
  uint64_t begin, retry, probe, report;
} DoorTransit;
_Static_assert(sizeof(Door)==0xb0 && offsetof(Door,geometry)==0xa8 &&
               sizeof(DoorTransit)==0x60 && offsetof(DoorTransit,exit)==0x30,"door record layout");
enum { DOOR_ROWS=0x66e710, DOOR_COUNT=0xde7704, CASTLE_LINKS=0x519230, CASTLE_DOORS=0x51a230, CASTLE_RETRY=0x51b230 };
typedef struct {
  Addr entity, world, mesh;
  unsigned grid, state, lane;
  uint64_t attempt;
} DoorLane;
typedef struct {
  DoorLane paths[2];
  DoorTransit *owner;
  uint64_t last_owner_tick;
  float owner_depth;
} DoorSlot;
static DoorSlot door_slots[512];

static unsigned door_index(const Door *door) {
  return (unsigned)(door-(const Door *)(repair_mod+DOOR_ROWS));
}

static void door_state_changed(Door *d) {
  unsigned i=door_index(d);
  if (d->link[0]<0) d->next_probe=0;
  if (*(const Addr *)(repair_mod+CASTLE_DOORS+8*i)==d->entity && *(const int *)(repair_mod+CASTLE_LINKS+8*i)<0)
    *(uint64_t *)(repair_mod+CASTLE_RETRY+8*i)=0;
}

static void door_shift(const Door *d,SpotVec *a,SpotVec *b,const DoorLane *s) {
  if (!s->lane || s->entity!=d->entity || s->mesh!=d->mesh || s->world!=d->world || s->grid!=d->grid) return;
  float shift=fminf(.30f,fmaxf(0,d->width*.5f-.35f))*(s->lane==1 ? 1 : -1);
  a->x+=shift*d->normal.z; b->x+=shift*d->normal.z;
  a->z-=shift*d->normal.x; b->z-=shift*d->normal.x;
}

static void door_probe_lane(const Door *d,SpotVec *a,SpotVec *b,unsigned castle) {
  DoorLane *s=&door_slots[door_index(d)].paths[castle];
  uint64_t now=*(const uint64_t *)(repair_mod+MOD_TICK);
  if (s->entity!=d->entity || s->mesh!=d->mesh || s->world!=d->world || s->grid!=d->grid || s->state!=d->state)
    *s=(DoorLane){.entity=d->entity,.mesh=d->mesh,.world=d->world,.grid=d->grid,.state=d->state,.attempt=now};
  else if (s->attempt!=now) {
    s->attempt=now;
    s->lane=(s->lane+1)%3;
  }
  door_shift(d,a,b,s); /* All six stock floor, body and nav-node tests use this same lane. */
}

static BYTE door_entry_floor(SpotVec *a,const Door *d,SpotVec *b,unsigned bot) {
  unsigned i=door_index(d);
  const int *local=(const int *)(repair_mod+CASTLE_LINKS+8*i);
  bool main=d->link[0]>=0 && d->link[1]>=0;
  Addr castle=*(const Addr *)(repair_mod+0x515208);
  if (castle && *(const Addr *)(repair_mod+CASTLE_DOORS+8*i)==d->entity && local[0]>=0 && local[1]>=0 &&
      (!main || *(const Addr *)(repair_mod+0x330000+0x15a8*bot)==castle))
    door_shift(d,a,b,&door_slots[i].paths[1]);
  else if (main)
    door_shift(d,a,b,&door_slots[i].paths[0]);
  return ((BYTE (*)(SpotVec *))(repair_mod+0xa0da0))(a);
}

static Addr door_retry(Addr address,Door *d,unsigned failure,Addr blocker) {
  if (failure==1 && !blocker && door_slots[door_index(d)].paths[0].lane==2) d->next_probe+=360;
  return ((Addr (*)(Addr))(repair_mod+0x413e0))(address);
}

static bool door_admit(Door *d,DoorTransit *t,const SpotVec *from,void *input) {
  DoorSlot *s=door_slots+door_index(d);
  uint64_t now=*(const uint64_t *)(repair_mod+MOD_TICK);
  float depth=((from->x-d->centre.x)*d->normal.x+(from->z-d->centre.z)*d->normal.z)*t->side;
  if (s->owner && s->owner!=t && s->owner->world==t->world && s->owner->entity==d->entity &&
      now-s->last_owner_tick<=8 && !(s->owner->side==t->side && depth+.35f<s->owner_depth) &&
      !(depth<0 && s->owner_depth>.35f)) {
    memset(input,0,20); /* Native transit owns movement this tick: no walk, strafe or jump. */
    return false;
  }
  s->owner=t;
  s->owner_depth=depth;
  s->last_owner_tick=now;
  /* A crowd can stop the leader short of the original 22 cm arrival point. */
  if (!t->phase && distance_xz2(*from,t->enter)<=.65f*.65f && distance_xz2(*from,d->centre)<=2.12f*2.12f &&
      fabsf(from->y-t->enter.y)<=.5f && spot_int(d->entity+0xf0)==1)
    t->phase=1;
  return true;
}

/* Only an actual leaf hit, in a geometrically paired doorway, can open its mate. */
static void door_open_mate(const Door *d,const SpotVec *from,Addr blocker,unsigned bot) {
  if (!blocker) return;
  Door *rows=(Door *)(repair_mod+DOOR_ROWS), *mate=NULL;
  unsigned count=*(const unsigned *)(repair_mod+DOOR_COUNT);
  uint64_t now=*(const uint64_t *)(repair_mod+MOD_TICK);
  for (unsigned i=0;i<count;i++) {
    Door *b=rows+i;
    if (b==d || !b->entity || !b->geometry || b->world!=d->world || b->grid!=d->grid ||
        (blocker!=b->mesh && blocker!=d->mesh) || now<b->next_use) continue;
    if (fabsf(from->y-b->floor)>1.1f || distance_xz2(*from,b->centre)>2.12f*2.12f ||
        !((BYTE (*)(const Door *,const Door *))(repair_mod+0xa11b0))(d,b)) continue;
    Addr game=*(const Addr *)(repair_mod+0xeca360);
    if (spot_ptr(b->entity)!=game+0x2cdf600 || spot_int(b->entity+0xf0)!=1 ||
        spot_int(b->entity+0x154)==1 || !((BYTE (*)(Addr))(repair_mod+0x40c50))(b->entity+0x151)) continue;
    if (mate) return;
    mate=b;
  }
  if (mate) {
    float side=(from->x-mate->centre.x)*mate->normal.x+(from->z-mate->centre.z)*mate->normal.z;
    BYTE outward=((BYTE (*)(const Door *,float,const SpotVec *))(repair_mod+0xa0e80))(mate,side>0 ? 1.f : -1.f,from);
    Addr game=*(const Addr *)(repair_mod+0xeca360);
    ((void (*)(Addr))(game+(outward ? 0x7c37880 : 0x7c37b40)))(mate->entity);
    mate->next_use=now+45;
    ((void (*)(const char *,...))(repair_mod+0xc57e0))(
      "door_use index=%u entity=%p mesh=%p before=1 after=%u locked=0 distance=%.3f position=%.3f,%.3f,%.3f source=paired_leaf",
      bot,(void *)mate->entity,(void *)mate->mesh,spot_int(mate->entity+0xf0),
      sqrtf(distance_xz2(*from,mate->centre)),from->x,from->y,from->z);
    /* Only the next stock clearance probe can permit crossing. */
  }
}

static bool door_vault_clear(unsigned bot,const SpotVec *land,const SpotVec *from) {
  Addr player=*(const Addr *)(repair_mod+0xbb1c00+8*bot);
  unsigned team=spot_int(player+0x1c34), count=*(const unsigned *)(repair_mod+MOD_SOLDIER_COUNT);
  if (!playing_team(team) || count>255) return true;
  const CombatRow *rows=(const CombatRow *)(repair_mod+MOD_SOLDIER_ROWS);
  float dx=land->x-from->x, dz=land->z-from->z, length2=dx*dx+dz*dz;
  for (unsigned i=0;i<count;i++) {
    const CombatRow *s=rows+i;
    if (!s->alive || s->player==player || s->team!=team) continue;
    float dy=land->y-s->pos.y;
    if (dy>=-.2f && dy<=1.9f && distance_xz2(*land,s->pos)<.65f*.65f) return false;
    float x=s->pos.x-from->x, z=s->pos.z-from->z, along=x*dx+z*dz, across=x*dz-z*dx;
    if (fabsf(s->pos.y-from->y)<.6f && x*x+z*z<1.1f*1.1f && along>0 && along<length2 &&
        across*across<.4f*.4f*length2) return false;
  }
  return true;
}

R2_DECL(door_probe); R2_DECL(door_floor); R2_DECL(door_turn); R2_DECL(door_mate); R2_DECL(door_vault);
R2_DECL(door_retry); R2_DECL(door_state); R2_DECL(door_castle_probe);
static bool door_active;
static GameplayHook door_hooks[]={
  {0x107d33,7,1,"\x44\x89\xaf\x88\x00\x00\x00",R2_VENEER(door_state),(Addr)door_state_changed,{0x107d3a},{0}},
  {0x1080b2,5,1,"\xf3\x0f\x11\x5d\x38",R2_VENEER(door_probe),(Addr)door_probe_lane,{0x1080b7},{0}},
  {0x10c7e2,5,1,"\xf3\x0f\x11\x4d\xb0",R2_VENEER(door_castle_probe),(Addr)door_probe_lane,{0x10c7e7},{0}},
  {0x10853e,5,1,"\xe8\x9d\x8e\xf3\xff",R2_VENEER(door_retry),(Addr)door_retry,{0x108543},{0}},
  {0x146738,5,1,"\xe8\x63\xa6\xf5\xff",R2_VENEER(door_floor),(Addr)door_entry_floor,{0x14673d},{0}},
  {0x146cfb,7,1,"\x45\x33\xff\x49\x8d\x46\x30",R2_VENEER(door_turn),(Addr)door_admit,{0x146d02,0x146f25},{0}},
  {0x146fd8,5,1,"\xf2\x0f\x11\x45\xa0",R2_VENEER(door_mate),(Addr)door_open_mate,{0x146fdd},{0}},
  {0xf601d,8,1,"\x84\xc0\x0f\x85\xba\x02\x00\x00",R2_VENEER(door_vault),(Addr)door_vault_clear,{0xf62df,0xf6025,0xf625b},{0}},
};
enum { DOOR_NHOOK=sizeof(door_hooks)/sizeof(*door_hooks) };
