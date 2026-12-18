/* Inside the native grenade tick, after the soldier, slot 6 and ammunition
   have been read. Both callers share this row and the native throw input. */
typedef struct {
  Addr player, body;
  SpotVec pos;
  unsigned team;
  BYTE alive, rest[31];
} CombatRow;
typedef struct {
  Addr body, weapon, contact;
  unsigned phase, pad;
  uint64_t cooldown, started;
  int clip, reserve;
  BYTE discharged, pad2[3];
  SpotVec land;
} ThrowRow;
_Static_assert(sizeof(CombatRow)==64 && sizeof(ThrowRow)==72 &&
               offsetof(ThrowRow,land)==0x3c,"native combat rows");
static bool ai_grenades,tactical_smoke;
static float grenade_range,grenade_age[2];
static unsigned grenade_min_targets;
static struct ThrowPlan {
  Addr body, weapon;
  unsigned generation;
  uint64_t next, hurt;
  float health;
  SpotVec last;
  bool active, sampled;
} throw_plans[255];

static bool grenade_near(SpotVec a,SpotVec b,float radius) {
  return fabsf(a.y-b.y)<=3.5f && distance_xz2(a,b)<=radius*radius;
}

static unsigned grenade_neighbors(const CombatRow *rows,unsigned count,unsigned team,SpotVec p,float radius) {
  unsigned n=0;
  for (unsigned i=0;i<count;i++)
    if (rows[i].alive && rows[i].team==team) {
      float dy=rows[i].pos.y-p.y;
      if (distance_xz2(rows[i].pos,p)+dy*dy<=radius*radius) ++n;
    }
  return n;
}

/* Only search around a known contact or the bot's own contested objective. */
static bool grenade_cluster(const CombatRow *rows,unsigned count,unsigned team,SpotVec from,
                            const SpotVec *contact,float age,const SpotVec *goal,float radius,SpotVec *land) {
  unsigned best=0;
  float nearest=grenade_range*grenade_range;
  for (unsigned i=0;i<count;i++) {
    SpotVec p=rows[i].pos;
    bool at_goal=goal && grenade_near(p,*goal,16);
    bool contacted=contact && grenade_near(p,*contact,12);
    if (!rows[i].alive || rows[i].team!=3-team || (!at_goal && !contacted)) continue;
    float d=distance_xz2(p,from);
    if (!(d>=14*14 && d<=grenade_range*grenade_range)) continue;
    unsigned n=grenade_neighbors(rows,count,3-team,p,radius);
    if (n<grenade_min_targets || (!at_goal && n<2) || (contacted && !(age>=grenade_age[n>=2])) ||
        n<best || (n==best && d>=nearest) ||
        grenade_neighbors(rows,count,team,p,radius)) continue;
    best=n; nearest=d; *land=p;
  }
  if (best) land->y+=.2f;
  return best!=0;
}

static bool screen_point(SpotVec from,SpotVec toward,float minimum,SpotVec *land) {
  float d=sqrtf(distance_xz2(from,toward));
  if (!(d>=minimum && fabsf(toward.y-from.y)<=6)) return false;
  float f=fminf(d,14)/d;
  *land=(SpotVec){from.x+f*(toward.x-from.x),from.y+.2f+f*(toward.y-from.y),
                  from.z+f*(toward.z-from.z)};
  return true;
}

static bool open_advance(SpotVec from,SpotVec last,SpotVec goal,SpotVec *land) {
  float d=distance_xz2(from,goal);
  if (d>55*55 || sqrtf(distance_xz2(last,goal))-sqrtf(d)<.2f || !screen_point(from,goal,9,land)) return false;
  SpotVec eye=from,end=*land,hit;
  eye.y+=1.45f;end.y+=1.25f;
  return !((int (*)(const SpotVec *,const SpotVec *,SpotVec *,Addr,BYTE,BYTE,BYTE))
        (repair_mod+0xb0a20))(&eye,&end,&hit,0,0,0,0);
}

static bool grenade_objective(unsigned bot,unsigned team,SpotVec *out) {
  unsigned index=*(unsigned *)(repair_mod+0x330018+0x15a8*bot);
  if (index>=64 || index>=*(unsigned *)(repair_mod+0x7f3898) ||
      !*(unsigned *)(repair_mod+0x8f0750+4*(3*index+team))) return false;
  Addr row=repair_mod+0x3145a0+56*index, point=*(Addr *)row;
  BYTE flags;
  if (!point || !spot_read(point+0x2fc,&flags,1) || (flags&0x12)!=0x12) return false;
  memcpy(out,(void *)(row+8),sizeof(*out));
  return true;
}

/* 0: native decision, 1: native aim/arc/input, 2: do not throw this tick. */
static unsigned grenade_decision(unsigned bot,const BYTE *frame) {
  const int *gear=(const int *)(frame-0x50);
  unsigned kind=(unsigned)gear[10];
  if (bot>=255 || frame[0x108] || (kind==5 ? !tactical_smoke :
      !ai_grenades || (kind!=0 && kind!=1 && kind!=4))) return 0;
  ThrowRow *row=(ThrowRow *)(repair_mod+0x684710)+bot;
  uint64_t tick=*(uint64_t *)(repair_mod+MOD_TICK);
  unsigned generation=*(unsigned *)(repair_mod+MOD_GENERATION);
  struct ThrowPlan *s=throw_plans+bot;
  if (s->generation!=generation || s->body!=row->body || s->weapon!=row->weapon)
    *s=(struct ThrowPlan){.generation=generation,.body=row->body,.weapon=row->weapon};
  if (!row->phase) s->active=false;
  if (row->phase && !s->active && (kind==5 || row->discharged)) return 0;
  if (!row->phase && (tick<row->cooldown || tick<s->next || (row->clip<=0 && row->reserve<=0))) return 0;
  const BYTE *cmd=*(BYTE *const *)(frame+0x100);
  const SpotVec from=**(SpotVec *const *)(frame+0xe0);
  Addr player=*(Addr *)(repair_mod+0xbb1c00+8*bot);
  unsigned team=spot_int(player+0x1c34), count=*(unsigned *)(repair_mod+MOD_SOLDIER_COUNT);
  const CombatRow *rows=(const CombatRow *)(repair_mod+MOD_SOLDIER_ROWS);
  float radius=7; /* Stock frag/impact/incendiary blast radii: 6.3 / 5.4 / 6 m. */
  if (row->phase && !s->active) {
    if (playing_team(team) && count && count<=255 &&
        !grenade_neighbors(rows,count,team,row->land,radius)) return 0;
    row->phase=0; row->cooldown=tick+*(BYTE *)(repair_mod+0x11cf0b);
    return 2;
  }
  if (s->active) {
    if (row->discharged) return 1;
    if (playing_team(team) && count<=255 && !cmd[17] &&
        (kind==5 || (count && !grenade_neighbors(rows,count,team,row->land,radius) &&
                     grenade_neighbors(rows,count,3-team,row->land,radius)))) return 1;
    s->active=false; row->phase=0; row->cooldown=tick+*(BYTE *)(repair_mod+0x11cf0b);
    return 2;
  }
  s->next=tick+12+(bot&7);
  if (!playing_team(team) || !count || count>255 || cmd[17] ||
      *(BYTE *)(repair_mod+MOD_COMBAT+504*bot+0x1f1)) return 0;
  SpotVec goal,land;
  bool contested=grenade_objective(bot,team,&goal);
  const SpotVec *contact=frame[0xf0] ? *(SpotVec *const *)(frame+0xf8) : NULL;
  if (kind==5) {
    SpotVec last=s->last; bool sampled=s->sampled;
    s->last=from; s->sampled=true;
    Addr hp=spot_ptr(row->body+0x210);
    float health=0;
    if (spot_read(hp+0x20,&health,4) && health>0) {
      if (s->health>health) s->hurt=tick;
      s->health=health;
    }
    bool found=false;
    for (unsigned i=0;i<count && !found;i++)
      if (rows[i].team==team && !rows[i].alive && rows[i].body &&
          grenade_near(from,rows[i].pos,20) &&
          ((BYTE (*)(Addr,Addr))(repair_mod+0xa8880))(rows[i].player,rows[i].body))
        found=screen_point(from,rows[i].pos,1.5f,&land);
    if (!found && s->hurt && tick-s->hurt<=90 && contact) found=screen_point(from,*contact,1.5f,&land);
    if (!found && contested && sampled) found=open_advance(from,last,goal,&land);
    if (!found) return 0;
  } else if (cmd[16] || !grenade_cluster(rows,count,team,from,contact,
              *(float *)(repair_mod+MOD_COMBAT+504*bot+0xb4),contested?&goal:NULL,radius,&land)) {
    return 0;
  }
  row->land=land; row->contact=0; row->started=tick; row->phase=1; row->discharged=0;
  s->active=true;
  return 1;
}
