/* Stock door registration, movement and vault branches; both real server door commands. */
#include "proxy.c"
#include "engine_fixture.h"

enum { AX,CX,DX,R8,R9,R10,R11,SI,DI,BP,R12,R13,R14,R15,BX };
Addr frame_gpr[15],frame_entry,frame_roster,frame_manager;
float frame_xmm[16];
BYTE frame_branch;
extern void run_game_frame(void),frame_yes(void),frame_no(void);
#define AT(t,p,n) (*(t *)((BYTE *)(p)+(n)))
static BYTE local[0x500],entities[2][0x160],player[0x1d80],input[20];
static Addr bp,game;
static Door *doors;
static DoorTransit transit[2];
static unsigned floors,links,commands,events;
static bool solid,nofloor,offcentre;
static SpotVec node[2],pos;
static uint64_t *tick;

static void jump(Addr at,Addr fn) {
  memcpy((void *)at,"\xff\x25\0\0\0\0",6); memcpy((void *)(at+6),&fn,8);
}
#define MOD(rva,fn) jump(repair_mod+(rva),(Addr)(fn))
static bool frame(unsigned start) {
  frame_entry=repair_mod+start; frame_branch=2; run_game_frame();
  assert(frame_branch<2); return frame_branch;
}
static void reset(void) {
  memset(local,0,sizeof(local)); memset(frame_xmm,0,sizeof(frame_xmm));
  memset(frame_gpr,0,sizeof(frame_gpr)); frame_gpr[BP]=bp;
}
static unsigned read_u(Addr p) { return *(const unsigned *)p; }
static BYTE read_b(Addr p) { return *(const BYTE *)p; }
static void quiet(const char *fmt,...) { (void)fmt; }
static unsigned floor_ray(const SpotVec *top,const SpotVec *bottom,SpotVec *hit,SpotVec *normal) {
  assert(top->y>bottom->y && top->x==bottom->x && top->z==bottom->z);
  ++floors; *hit=(SpotVec){top->x,0,top->z}; *normal=(SpotVec){0,1,0};
  return !nofloor && (!offcentre || top->x>.20f);
}
static BYTE body_clear(const SpotVec *a,const SpotVec *b) { (void)a; (void)b; return !solid; }
static unsigned node_at(Addr nav,Addr finder,float x,float y,float z) {
  (void)nav; (void)finder; unsigned i=z>0; node[i]=(SpotVec){x,y,z}; return i;
}
static void node_pos(Addr nav,unsigned i,SpotVec *p) { (void)nav; *p=node[i]; }
static int link_nodes(Addr nav,unsigned a,unsigned b,const SpotVec *p,const SpotVec *q,float cost) {
  (void)nav; assert(a!=b && p->z==node[a].z && q->z==node[b].z && cost>0);
  return links++;
}
static bool registration(bool castle) {
  reset(); ++*tick; floors=links=0;
  const float samples[]={.65f,1.05f,1.6f,2.6f,3.6f,4.6f};
  if (castle) {
    memcpy((void *)(bp-0x28),samples,sizeof samples);
    AT(unsigned,frame_xmm,9*4)=0x7fffffff;
    frame_xmm[6]=.65f; frame_xmm[7]=1.1f; frame_xmm[8]=.7f; frame_xmm[10]=2; frame_xmm[12]=.15f; frame_xmm[13]=-.15f;
    frame_gpr[SI]=(Addr)doors; frame_gpr[R14]=bp-0x28; frame_gpr[R12]=bp+0x90; frame_gpr[R15]=repair_mod+CASTLE_LINKS;
    AT(Addr,repair_mod,CASTLE_DOORS)=doors->entity; AT(uint64_t,repair_mod,CASTLE_LINKS)=UINT64_MAX;
    return frame(0x10c780);
  }
  memcpy((void *)(bp+0x70),samples,sizeof samples);
  AT(unsigned,frame_xmm,12*4)=0x7fffffff;
  frame_xmm[6]=.65f; frame_xmm[8]=-.15f; frame_xmm[13]=1.1f; frame_xmm[14]=.7f; frame_xmm[15]=2;
  frame_gpr[DI]=(Addr)doors; frame_gpr[R12]=(Addr)doors->link; frame_gpr[R15]=bp+0x70;
  doors->link[0]=doors->link[1]=-1;
  return frame(0x108050);
}
/* Keep the genuine game decision, lock gate, state and event choice; stub its
   animation/state writer and event bus, which require a loaded game world. */
static void set_state(Addr entity,unsigned state) {
  assert(state==2 || state==3); AT(unsigned,entity,0xf0)=state; ++commands;
}
static void door_event(Addr entity,Addr bus,Addr data,unsigned event) {
  (void)entity; (void)bus; (void)data; assert(event); ++events;
}
static BYTE choose_side(const Door *d,float side,const SpotVec *from) {
  assert(d->entity && fabsf(side)==1.f && from->z==pos.z); return side<0;
}
static void engine_code(BYTE *image,unsigned rva,size_t len) {
  assert(VirtualAlloc((void *)(game+(rva&~4095u)),4096,MEM_COMMIT,PAGE_EXECUTE_READWRITE));
  memcpy((void *)(game+rva),image+rva,len);
}
static void setup(const char *stock,const char *engine) {
  repair_mod=(Addr)VirtualAlloc(NULL,0x1000000,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE);
  FILE *f=fopen(stock,"rb"); assert(f && repair_mod && fread((void *)repair_mod,1,0x305000,f)==0x305000); fclose(f);
  BYTE *image=map_engine(engine);
  game=(Addr)VirtualAlloc(NULL,0x7c40000,MEM_RESERVE,PAGE_NOACCESS); assert(game);
  engine_code(image,0x7c37880,0xb2); engine_code(image,0x7c37b40,0xba);
  engine_code(image,0x160e4a0,14); jump(game+0x160e4a0,(Addr)set_state);
  engine_code(image,0xafbc30,14); jump(game+0xafbc30,(Addr)door_event);
  UnmapViewOfFile(image);
  AT(Addr,repair_mod,0xeca360)=game;
  bp=(Addr)local+0x120; doors=(Door *)(repair_mod+DOOR_ROWS); tick=(uint64_t *)(repair_mod+MOD_TICK);
  AT(unsigned,repair_mod,DOOR_COUNT)=2;
  for (int i=0;i<2;i++) {
    doors[i]=(Door){.entity=(Addr)entities[i],.mesh=(Addr)entities[i]+8,.world=1,.geometry=1,
                    .normal={0,0,1},.width=1.30f,.height=2.35f,.centre={1.30f*i,0,0}};
    AT(Addr,entities[i],0)=game+0x2cdf600; AT(unsigned,entities[i],0xf0)=1; AT(BYTE,entities[i],0x151)=1;
  }
  MOD(0xb0a20,floor_ray); MOD(0xa17a0,body_clear); MOD(0x132e0,node_at);
  MOD(0x11090,node_pos); MOD(0x5d90,link_nodes);
  MOD(0x1083fc,frame_yes); MOD(0x1084f4,frame_no); MOD(0x108182,frame_no); /* body rejection, before TLS diagnostics */
  MOD(0x10ca94,frame_yes); MOD(0x10cad5,frame_no);
  MOD(0x413e0,spot_ptr); MOD(0x108543,frame_yes);
  MOD(0x107d8d,frame_yes); MOD(0x1086fd,frame_no);
  MOD(0x1d10a0,hypotf); MOD(0x1ea160,atan2f); MOD(0x40dd0,read_u); MOD(0x40c50,read_b);
  MOD(0xa0e80,choose_side); MOD(0xc57e0,quiet);
  MOD(0x146f25,frame_yes); MOD(0x147316,frame_no);
  MOD(0x146756,frame_yes); MOD(0x1468fe,frame_no);
  MOD(0xf62df,frame_yes); MOD(0xf625b,frame_no); MOD(0xf6025,frame_no);
  MOD(0x146fdd,frame_yes);
}

static bool turn(unsigned i) {
  DoorTransit *t=transit+i;
  reset(); memset(input,0xaa,sizeof input);
  frame_gpr[DI]=(Addr)doors; frame_gpr[R14]=(Addr)t; frame_gpr[R13]=(Addr)&pos; frame_gpr[R12]=(Addr)input;
  frame_xmm[12]=-0.0f; frame_xmm[15]=0; frame_gpr[R15]=0;
  t->probe=*tick+1;
  return frame(0x146cfb);
}
static void mate(Addr hit) {
  reset(); frame_gpr[BX]=hit; frame_gpr[DI]=(Addr)doors; frame_gpr[R13]=(Addr)&pos;
  assert(frame(0x146fd8));
}
static bool vault(BYTE stock_clear,SpotVec land) {
  reset(); AT(SpotVec,bp,-0x40)=land; frame_gpr[AX]=stock_clear;
  frame_gpr[R15]=(Addr)&pos;
  return frame(0xf601d);
}

static float entry_lane(void) {
  reset();
  AT(SpotVec,bp,0xe0)=(SpotVec){0,0,-1.65f}; AT(SpotVec,bp,-0x38)=(SpotVec){0,0,1.1f};
  frame_gpr[DI]=(Addr)doors; frame_gpr[CX]=bp+0xe0;
  assert(frame(0x146738) && AT(SpotVec,bp,0xe0).x==AT(SpotVec,bp,-0x38).x);
  return AT(SpotVec,bp,0xe0).x;
}

int main(int argc,char **argv) {
  assert(argc==3); setup(argv[1],argv[2]);
  assert(registration(false) && floors==2 && links==2);
  offcentre=true; assert(!registration(false) && floors==6 && !links);
  assert(!registration(true) && floors==6 && !links);
  pos=(SpotVec){0,0,-2.05f};
  for (unsigned i=0;i<2;i++) transit[i]=(DoorTransit){.life=i+1,.entity=doors->entity,.world=1,
      .enter={0,0,-1.65f},.exit={0,0,1.1f},.side=-1};
  assert(!turn(0) && !commands); /* Stock can't enter phase 1 from 40 cm short of its waypoint. */
  assert(gameplay_install(repair_mod,1,door_hooks,DOOR_NHOOK,"doorways"));
  assert(!registration(false) && floors==6);
  assert(registration(false) && links==2 && node[0].x>.20f && node[1].x==node[0].x);
  assert(entry_lane()==node[0].x);
  offcentre=false;
  AT(Addr,repair_mod,0x515208)=0x515208;
  assert(registration(true) && node[0].x==0);
  AT(Addr,repair_mod,0x330000)=AT(Addr,repair_mod,0x515208);
  assert(entry_lane()==0); /* both graphs have links; this bot's plan uses the local graph */
  nofloor=true; assert(!registration(false) && !links); nofloor=false; offcentre=true;
  assert(registration(true) && links==2);
  assert(doors->link[0]<0 && entry_lane()>.20f); /* only local links */
  offcentre=false;
  reset(); frame_gpr[DI]=(Addr)doors; frame_gpr[R14]=1; doors->next_probe=*tick+120;
  assert(frame(0x10853a) && doors->next_probe==*tick+480); /* all three lanes failed, no recorded body hit */
  reset(); frame_gpr[DI]=(Addr)doors; frame_gpr[R13]=doors->state; frame_gpr[R14]=1; frame_gpr[CX]=*tick;
  assert(!frame(0x107d33)); /* unchanged unlinked door waits */
  frame_gpr[R13]=2; frame_gpr[CX]=*tick; assert(frame(0x107d33) && !doors->next_probe);
  solid=true; assert(!registration(false) && !links); assert(!registration(true) && !links); solid=false;
  assert(turn(0) && commands==1 && events==1 && AT(unsigned,entities[0],0xf0)==3);
  assert(turn(1) && !transit[1].phase && !memcmp(input,(BYTE[20]){0},20));
  pos.z=-1.50f; assert(turn(1) && transit[1].phase==1); /* physically ahead despite being scheduled second */
  pos.z=-2.05f; assert(turn(0) && !memcmp(input,(BYTE[20]){0},20));
  transit[1].entity=0; transit[0].phase=0; AT(unsigned,entities[0],0xf0)=1; *tick+=45;
  assert(turn(0) && commands==2 && transit[0].phase==1);
  pos.z=-1.1f;
  mate(0xabc); assert(commands==2); /* static wall: no interaction */
  AT(unsigned,entities[1],0x154)=1; mate(doors[1].mesh); assert(commands==2);
  AT(unsigned,entities[1],0x154)=0; doors[1].world=2; mate(doors[1].mesh); assert(commands==2);
  doors[1].world=1; mate(doors[1].mesh); assert(commands==3 && events==3 && AT(unsigned,entities[1],0xf0)==3);
  AT(unsigned,entities[1],0xf0)=1; mate(doors[0].mesh); assert(commands==3); /* 45-tick debounce */
  *tick+=45; pos.z=1.1f; mate(doors[0].mesh); assert(commands==4 && AT(unsigned,entities[1],0xf0)==2);

  AT(Addr,repair_mod,0xbb1c00)=(Addr)player; AT(unsigned,player,0x1c34)=1;
  AT(unsigned,repair_mod,MOD_SOLDIER_COUNT)=1;
  CombatRow *r=(CombatRow *)(repair_mod+MOD_SOLDIER_ROWS); SpotVec land={0,1.7f,1}; pos=(SpotVec){0};
  *r=(CombatRow){.player=42,.body=43,.pos={0,0,1},.team=1,.alive=1};
  assert(!vault(1,land)); r->pos.x=1; assert(vault(1,land) && !vault(0,land));
  r->pos=(SpotVec){0,0,.5f}; assert(!vault(1,(SpotVec){0,1,2})); /* no vault over a teammate toward a clear landing */
  r->pos.z=-.5f; assert(vault(1,(SpotVec){0,1,2}));
  r->pos.z=1;
  r->pos.x=0; r->pos.y=-3; assert(vault(1,land)); r->pos.y=0; r->alive=0; assert(vault(1,land));
  r->alive=1; r->team=2; assert(vault(1,land)); r->team=1; r->player=(Addr)player; assert(vault(1,land));
  puts("PASS native doorway: side-lane floor/body/link gates, paired server open commands, single-file and occupied vault landing");
  return 0;
}
