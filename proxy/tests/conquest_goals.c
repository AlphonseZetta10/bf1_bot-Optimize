/* Run with the unpacked mod RVA image. The squad and capture entities are fixture data. */
#include "proxy.c"
#include <assert.h>

#define AT(t,p,off) (*(t *)((BYTE *)(p)+(off)))
enum { HOME=0, FRONT=1, SQUAD=3 };
enum { AX,CX,DX,R8,R9,R10,R11,SI,DI,BP,R12,R13,R14,R15,BX };
Addr frame_gpr[15],frame_entry,frame_roster,frame_manager;
float frame_xmm[16];
BYTE frame_branch;
extern void run_game_frame(void),frame_yes(void),frame_no(void);

static Addr game, members[1], teams[3], slots[3], native_order;
static BYTE player[0x2200],squads[33*120],objects[2][0x300],binding[2][16];
static BYTE world[0x80],route[0x1600],stack[0x180];
static unsigned team;

static void stop(unsigned rva,Addr destination) {
  BYTE *p=(BYTE *)repair_mod+rva;
  memcpy(p,"\xff\x25\0\0\0\0",6);
  memcpy(p+6,&destination,8);
}

static void prepare(const char *image) {
  repair_mod=(Addr)VirtualAlloc(NULL,0x1000000,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE);
  game=(Addr)VirtualAlloc(NULL,0x3a10000,MEM_RESERVE|MEM_COMMIT,PAGE_READWRITE);
  FILE *f=fopen(image,"rb");
  assert(f && repair_mod && game && fread((void *)repair_mod,1,0x305000,f)==0x305000);
  fclose(f);
  assert(AT(BYTE,repair_mod,0x141534)==0x0f && AT(BYTE,repair_mod,0x141535)==0x84);
  /* Capture the native writer's skip, route reset/retain, and defender owner check. */
  stop(0x14160f,(Addr)frame_no);
  stop(0xe4b97,(Addr)frame_yes);
  stop(0xe4bde,(Addr)frame_no);
  stop(0xd109c,(Addr)frame_yes);
  stop(0xd18d3,(Addr)frame_no);
  AT(Addr,repair_mod,0xeca360)=game;
  AT(Addr,game,0x39c92e8)=AT(Addr,repair_mod,0xbadbf0)=AT(Addr,repair_mod,0xbadbe8)=(Addr)world;
  AT(unsigned,world,0x70)=AT(unsigned,repair_mod,0x8f58dc)=5;
  AT(unsigned,game,0x3482988)=0x1e00;
  AT(unsigned,player,0x1e00+52)=SQUAD;
  AT(BYTE,player,0x1e00+56)=1;
  members[0]=(Addr)player;
  AT(Addr,squads+SQUAD*120,0x18)=(Addr)members;
  AT(Addr,squads+SQUAD*120,0x20)=(Addr)(members+1);
  AT(Addr,squads+SQUAD*120,0x68)=(Addr)&native_order;
  slots[1]=slots[2]=(Addr)squads;
  teams[1]=(Addr)&slots[1];
  teams[2]=(Addr)&slots[2];
  AT(Addr,game,0x3a09848)=(Addr)teams;
  AT(Addr,game,0x3a09850)=(Addr)teams+48;
  AT(Addr,game,0x3a09988)=(Addr)teams;
  AT(unsigned,repair_mod,0x7f3898)=2;
  for (unsigned i=0;i<2;++i) {
    Addr row=repair_mod+0x3145a0+i*56;
    AT(Addr,row,0)=(Addr)objects[i];
    AT(BYTE,row,0x34)=1;
    AT(BYTE,objects[i],0x2fc)=0x12;
  }
  AT(Addr,repair_mod,0x8f5550)=(Addr)binding[HOME];
  native_order=(Addr)binding[HOME]+8;
  AT(int,route,0x28)=HOME;
}

static void planner_selects_front(void) {
  /* Real writer records FRONT but skips native submission for its missing order entity. */
  AT(int,repair_mod,0x8f5750+4*(33*team+SQUAD))=HOME;
  frame_entry=repair_mod+0x1414da;
  memset(frame_gpr,0,sizeof frame_gpr);
  frame_gpr[R14]=team; frame_gpr[BX]=SQUAD;
  frame_gpr[SI]=FRONT; frame_gpr[DI]=33*team+SQUAD;
  frame_branch=2;
  run_game_frame();
  assert(frame_branch==0 && AT(int,repair_mod,0x8f5750+4*(33*team+SQUAD))==FRONT);
  assert(native_order==(Addr)binding[HOME]+8);
}

static void movement(bool resets,int goal) {
  frame_entry=repair_mod+0xe4b4c;
  memset(frame_gpr,0,sizeof frame_gpr);
  frame_gpr[CX]=(Addr)player; frame_gpr[DI]=(Addr)route; frame_gpr[BP]=(Addr)(stack+0x90);
  frame_branch=2;
  run_game_frame();
  assert(frame_branch==(BYTE)resets && (int)frame_gpr[R12]==goal);
}

static void assault_defense(bool stays) {
  frame_entry=repair_mod+0xd0e46;
  memset(frame_gpr,0,sizeof frame_gpr);
  frame_gpr[SI]=(Addr)player; frame_gpr[R15]=team; frame_gpr[BP]=(Addr)(stack+0x90);
  frame_branch=2;
  run_game_frame();
  assert(frame_branch==(BYTE)stays && frame_gpr[R13]==(stays ? HOME : FRONT));
}

int main(int argc,char **argv) {
  assert(argc==2);
  prepare(argv[1]);
  BYTE (*defender)(unsigned)=(void *)(repair_mod+0xd0be0);
  const char *assault[]={"MP_Beachhead","MP_Harbor","MP_Naval","MP_Offensive","MP_River"};
  strcpy((char *)repair_mod+0xbadc60,"Conquest0");
  AT(unsigned,repair_mod,0x7edff8)=1;
  strcpy((char *)repair_mod+0xbadc20,"MP_Amiens");
  assert(!defender(2));
  for (unsigned map=0;map<sizeof(assault)/sizeof(*assault);++map) {
    strcpy((char *)repair_mod+0xbadc20,assault[map]);
    assert(!defender(1) && defender(2));
  }

  team=AT(unsigned,player,0x1c34)=2;
  AT(Addr,player,0x38)=UINT64_C(0x4246314400000001);
  AT(unsigned,objects[HOME],0x180)=2;
  AT(float,objects[HOME],0x2ec)=100;
  AT(unsigned,objects[FRONT],0x180)=1;
  planner_selects_front();
  assault_defense(true);
  movement(false,HOME); /* Stock ignores the new automatic assignment. */

  unsigned i=0,n=sizeof(conquest_hooks)/sizeof(*conquest_hooks);
  while (i<n && conquest_hooks[i].rva!=0x9b5b6) ++i;
  assert(i<n && gameplay_install(repair_mod,1,conquest_hooks+i,1,"conquest_goals"));
  movement(true,FRONT);
  assault_defense(false);
  AT(Addr,player,0x38)=123; /* Same cached plan after the human becomes leader. */
  movement(false,HOME);
  AT(Addr,player,0x38)=UINT64_C(0x4246314400000001);
  AT(Addr,repair_mod,0x8f5550+8*FRONT)=(Addr)binding[FRONT];
  movement(false,HOME);
  AT(Addr,repair_mod,0x8f5550+8*FRONT)=0;
  AT(BYTE,objects[FRONT],0x2fc)=2;
  movement(false,HOME);
  AT(BYTE,objects[FRONT],0x2fc)=0x12;
  AT(int,repair_mod,0x8f5750+4*(33*team+SQUAD))=-1;
  movement(false,HOME);
  team=AT(unsigned,player,0x1c34)=1;
  AT(unsigned,objects[HOME],0x180)=1;
  AT(unsigned,objects[FRONT],0x180)=0;
  planner_selects_front();
  movement(true,FRONT);
  AT(unsigned,repair_mod,0x7edff8)=2;
  movement(false,HOME);
  AT(unsigned,repair_mod,0x7edff8)=0;
  movement(false,HOME);
  assert(AT(int,repair_mod,0x8f5750+4*(33*team+SQUAD))==FRONT);
  puts("PASS Conquest: stale versus planned automatic order, infantry reset, Assault defense and human leader");
}
