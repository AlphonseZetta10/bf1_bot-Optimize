/* Only the native kind-4 task gets a vehicle destination. Its two soldier
   recipient fields stay empty; the engine still owns all wrench use and HP. */
typedef struct {
  SpotVec approach, surface, center;
  Addr hull, occupant, body;
  unsigned generation;
  uint64_t next, seen;
} WrenchJob;
static WrenchJob wrench_jobs[255];
static _Thread_local SpotVec *requested_surface;
static _Thread_local Addr requested_hull;

static void wrench_surface(const SpotVec *hit,Addr hull) {
  if (requested_surface && hull==requested_hull) { *requested_surface=*hit; requested_surface=NULL; }
}

static bool wrench_contact(WrenchJob *job,SpotVec from,SpotVec center) {
  SpotVec eye=from,to=center;
  eye.y+=1.1f; to.y+=.7f;
  requested_surface=&job->surface;
  requested_hull=job->hull;
  ((bool (*)(const SpotVec *,const SpotVec *,Addr,Addr,float))(repair_mod+MOD_RAY))
    (&eye,&to,job->body,job->hull,0);
  bool hit=!requested_surface;
  requested_surface=NULL;
  if (!hit) return false;
  job->approach=job->surface;
  job->approach.y=from.y;
  job->center=center;
  return true;
}

static bool wrench_hull(Addr game,Addr occupant,unsigned team,CrewSnapshot *v,float max_ratio) {
  Addr hull=spot_ptr(occupant+0x1d38);
  if (!hull || spot_int(occupant+0x1c34)!=team || spot_ptr(hull)!=game+VEHICLE_VT) return false;
  Addr hp=spot_ptr(hull+0x210), vt=spot_ptr(hp);
  if (vt!=game+VEHICLE_HP_VT || spot_ptr(vt+0xf0)!=game+VEHICLE_HP ||
      spot_ptr(vt+0xf8)!=game+0xd32590 || !spot_ptr(hp+0x78)) return false;
  float current=((float (*)(Addr))(game+VEHICLE_HP))(hp);
  float max=((float (*)(Addr))(game+0xd32590))(hp);
  if (!(current>0 && current<max*max_ratio) ||
      !((BYTE (*)(Addr,void *))(repair_mod+MOD_VEHICLE))(hull,v) || v->entity!=hull ||
      (v->team && v->team!=team)) return false;
  unsigned seat=spot_int(occupant+0x1d30);
  if (seat>=v->count || v->count>64 || seat_occupant(v,seat)!=occupant) return false;
  enum ClaimKind kind=claim_hull_kind(v->model);
  return kind>=CLAIM_HEAVY && kind<=CLAIM_GROUND_TRANSPORT;
}

static bool wrench_available(Addr hull,unsigned bot,unsigned generation,uint64_t tick) {
  unsigned n=0;
  for (unsigned i=0;i<255;i++) {
    WrenchJob *j=wrench_jobs+i;
    if (i==bot || j->hull!=hull || j->generation!=generation) continue;
    const BYTE *task=(const BYTE *)(repair_mod+0xd9c010+0x478*i);
    if ((tick-j->seen<=24 || (*(const Addr *)task==j->body && *(const unsigned *)(task+0x18)==4 &&
        *(const unsigned *)(task+0x20)<3)) && ++n==2) return false;
  }
  return true;
}

typedef union { CrewSnapshot v; _Alignas(16) BYTE raw[0x160]; } RepairSnapshot;

static WrenchJob *wrench_pick(unsigned bot,const SpotVec *from) {
  if (bot>=255) return NULL;
  Addr player=spot_ptr(repair_mod+0xbb1c00+8*bot), body=spot_ptr(player+0x1d18);
  unsigned team=spot_int(player+0x1c34), gen=*(unsigned *)(repair_mod+MOD_GENERATION);
  uint64_t tick=*(uint64_t *)(repair_mod+MOD_TICK);
  WrenchJob *j=wrench_jobs+bot;
  if (j->body!=body || j->generation!=gen) *j=(WrenchJob){.body=body,.generation=gen};
  if (!body || !playing_team(team) || tick<j->next) return NULL;
  j->next=tick+30+(bot%13); j->hull=0;
  bool assigned=false;
  AcquireSRWLockShared(&mechanic_lock);
  for (unsigned i=0;i<repair_limit;i++)
    if (mechanics[team-1][i].player==player && mechanics[team-1][i].bot==bot) assigned=true;
  ReleaseSRWLockShared(&mechanic_lock);
  if (!assigned) return NULL;
  Addr game=spot_ptr(repair_mod+0xeca360), local=spot_ptr(repair_mod+MOD_LOCAL_ID);
  Addr manager=spot_ptr(spot_ptr(game+GAME_CONTEXT)+0x68), roster[255];
  unsigned count=spot_int(manager+0x10);
  if (!count || count>255 || !spot_read(spot_ptr(manager+0x2c0),roster,count*sizeof(Addr))) return NULL;
  struct Candidate { Addr hull, occupant; SpotVec pos; float score; } best[2]={{.score=INFINITY},{.score=INFINITY}};
  RepairSnapshot snap;
  for (unsigned i=0;i<count;i++) {
    Addr p=roster[i];
    if (!p || !spot_ptr(p+0x1d38)) continue;
    bool human=local && spot_ptr(p+0x38)==local;
    if (!wrench_hull(game,p,team,&snap.v,.80f)) continue;
    float d=distance_xz2(*from,snap.v.pos);
    float score=d+(human ? 0 : 401);
    if (d>20*20 || fabsf(from->y-snap.v.pos.y)>3.5f || !(score<best[1].score) ||
        !wrench_available(snap.v.entity,bot,gen,tick)) continue;
    struct Candidate c={snap.v.entity,p,snap.v.pos,score};
    if (c.hull==best[0].hull) { if (score<best[0].score) best[0]=c; }
    else if (score<best[0].score) { best[1]=best[0]; best[0]=c; }
    else best[1]=c;
  }
  for (unsigned i=0;i<2 && best[i].hull;i++) {
    j->hull=best[i].hull;
    if (wrench_contact(j,*from,best[i].pos)) {
      j->occupant=best[i].occupant; j->seen=tick; j->next=tick+12;
      return j;
    }
    if (*(BYTE *)(repair_mod+MOD_SIGHT_DEFERRED)) break;
  }
  j->hull=0; return NULL;
}

static void wrench_tick(unsigned bot,BYTE *state,const SpotVec *from) {
  if (bot>=255 || *(unsigned *)(state+0x20)>=3) return;
  WrenchJob *j=wrench_jobs+bot;
  uint64_t tick=*(uint64_t *)(repair_mod+MOD_TICK);
  if (j->hull && j->body==*(Addr *)state && j->generation==*(unsigned *)(repair_mod+MOD_GENERATION)) {
    j->seen=tick;
    if (tick<j->next) return;
    Addr player=spot_ptr(repair_mod+0xbb1c00+8*bot);
    RepairSnapshot snap;
    if (spot_ptr(j->occupant+0x1d38)==j->hull &&
        wrench_hull(spot_ptr(repair_mod+0xeca360),j->occupant,spot_int(player+0x1c34),&snap.v,.98f) &&
        distance_xz2(snap.v.pos,j->center)<=2.25f && distance_xz2(snap.v.pos,*from)<=20*20 &&
        wrench_contact(j,*from,snap.v.pos)) {
      memcpy(state+0xa0,&j->approach,sizeof(SpotVec));
      memcpy(state+0xac,&j->surface,sizeof(SpotVec));
      j->next=tick+12; return;
    }
  }
  j->hull=0;
  *(unsigned *)(state+0x20)=3;
}
