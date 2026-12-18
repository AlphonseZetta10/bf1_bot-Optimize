#include "combat_frame.h"

static BYTE players[5][0x1e00],bodies[5][32],vehicles[2][0x220],health[2][0x90];
static BYTE seats[2][0xc0],context[0x70],manager[0x2d0],task[0x478],locals[0x240],command[20];
static Addr roster[5],seat_table[2][2],game;
static SpotVec pos[2]={{0,0,5},{0,0,12}},from;
static BYTE *fp=locals+0xa0;
static const char *wrench="Gameplay/Weapons/Gadgets/Wrench/U_Wrench";
static bool ready=true;
static Addr blocked;
static BYTE can_use(Addr weapon) { assert(weapon==(Addr)wrench); return ready; }
static float current(Addr h) { return AT(float,h,0x20); }
static float capacity(Addr h) { (void)h;return 1000; }
static BYTE snapshot(Addr hull,CrewSnapshot *v) {
  unsigned i=hull==(Addr)vehicles[1];
  *v=(CrewSnapshot){.entity=hull,.seats=(Addr)seat_table[i],.count=2,.team=1,.pos=pos[i]};
  strcpy(v->model,"Gameplay/Vehicles/GER_A7V/GER_A7V");
  return 1;
}
static bool hull_ray(const SpotVec *eye,const SpotVec *end,Addr self,Addr hull,float tolerance) {
  assert(self && eye->y==1.1f && !tolerance);
  SpotVec face=*end;face.z-=1.6f;
  if (blocked!=hull) wrench_surface(&face,hull);
  return blocked!=hull;
}
static void go(unsigned rva) { frame_entry=repair_mod+rva;run_game_frame(); }
static void wrench_slots_and_surface(void) {
  BYTE kits[0x30]={0},kit[0x58]={0},group[0x18]={0},slot[0x28]={0},asset[0x18]={0};
  Addr classes[]={0,0,(Addr)kit};
  struct { unsigned pad,count; Addr v[6]; } slots={.count=6},choices={.count=1,.v={(Addr)asset}};
  AT(Addr,kits,0x28)=(Addr)classes; AT(Addr,kit,0x50)=(Addr)group; AT(Addr,group,0x10)=(Addr)slots.v;
  AT(Addr,slot,0x20)=(Addr)choices.v; AT(Addr,asset,0x10)=(Addr)wrench;
  slots.v[5]=(Addr)slot; assert(kit_wrench_slot((Addr)kits)==5);
  slots.v[2]=(Addr)slot; assert(kit_wrench_slot((Addr)kits)==2);
  choices.count=0; assert(!kit_wrench_slot((Addr)kits));

  redirect(repair_mod+0xf690e,(Addr)frame_no); redirect(repair_mod+0xf6a33,(Addr)frame_yes);
  AT(unsigned,repair_mod,0xde771c)=20;
  plan_mechanic=false; go(0xf68f9); assert(!frame_branch && frame_gpr[0]==20);
  plan_mechanic=true; go(0xf68f9); assert(frame_branch);
  plan_mechanic=false;

  redirect(repair_mod+0x80a35,(Addr)frame_no); redirect(repair_mod+0x80ac4,(Addr)frame_yes);
  SpotVec hit={0}; requested_hull=(Addr)vehicles[0]; requested_surface=&hit;
  AT(SpotVec,fp,-0x40)=(SpotVec){1,2,3}; frame_gpr[9]=(Addr)fp; frame_gpr[13]=requested_hull;
  frame_gpr[0]=(Addr)vehicles[1]; go(0x80a27); assert(!frame_branch && requested_surface==&hit);
  frame_gpr[0]=requested_hull; go(0x80a27); assert(frame_branch && !requested_surface && hit.z==3);
}
static void regs(void) {
  memset(frame_gpr,0,sizeof frame_gpr);
  frame_gpr[9]=(Addr)fp;frame_gpr[10]=(Addr)command;frame_gpr[11]=(Addr)&from;
  frame_gpr[12]=(Addr)task;
}
static void prepare_hull(unsigned i,unsigned seat) {
  Addr p=(Addr)players[3+i],h=(Addr)vehicles[i],hp=(Addr)health[i];
  AT(Addr,p,0x1d38)=h;AT(unsigned,p,0x1d30)=seat;
  seat_table[i][seat]=(Addr)seats[i];AT(Addr,seats[i],0xa8)=p;
  AT(Addr,h,0)=game+VEHICLE_VT;AT(Addr,h,0x210)=hp;
  AT(Addr,hp,0)=game+VEHICLE_HP_VT;AT(Addr,hp,0x78)=h;AT(float,hp,0x20)=450;
}
int main(int argc,char **argv) {
  assert(argc==2);stock_frame(argv[1]);
  game=(Addr)VirtualAlloc(NULL,0x8c00000,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE);
  assert(game); AT(Addr,repair_mod,0xeca360)=game;
  AT(Addr,game,GAME_CONTEXT)=(Addr)context;AT(Addr,context,0x68)=(Addr)manager;
  AT(unsigned,manager,0x10)=5;AT(Addr,manager,0x2c0)=(Addr)roster;
  AT(Addr,game+VEHICLE_HP_VT,0xf0)=game+VEHICLE_HP;
  AT(Addr,game+VEHICLE_HP_VT,0xf8)=game+0xd32590;
  redirect(game+VEHICLE_HP,(Addr)current);redirect(game+0xd32590,(Addr)capacity);
  redirect(game+0x8beaac0,(Addr)can_use); redirect(repair_mod+MOD_VEHICLE,(Addr)snapshot);
  redirect(repair_mod+MOD_RAY,(Addr)hull_ray);
  for (unsigned i=0;i<5;i++) {
    roster[i]=(Addr)players[i];AT(unsigned,players[i],0x1c34)=1;
    AT(Addr,players[i],0x1d18)=(Addr)bodies[i];AT(Addr,repair_mod,0xbb1c00+i*8)=roster[i];
  }
  repair_limit=2;
  assert(mechanic_slot(roster[0],0,1,2) && mechanic_slot(roster[1],1,1,2));
  assert(!mechanic_slot(roster[2],2,1,2));
  assert(!mechanic_slot(roster[0],0,1,1) && mechanic_slot(roster[2],2,1,2));
  assert(mechanic_slot(roster[0],0,2,2));
  repair_limit=3;assert(mechanic_slot(roster[0],0,1,2));
  plan_is_bot=plan_mechanic=true;wrench_slot=2;
  assert(preferred_asset(wrench,2,2) && preferred_asset("Gadgets/Ammo/U_AmmoPouch",5,2));
  gadget_count=1;strcpy(banned_gadgets[0],"U_Wrench");assert(bot_weapon_blocked(wrench,2,2));
  gadget_count=0;plan_mechanic=false;assert(bot_weapon_blocked(wrench,2,2));
  assert(!prefer_slot(5,2) && prefer_slot(2,2) && !bot_weapon_blocked("Gadgets/Ammo/U_AmmoPouch",2,2));
  assert(gameplay_install(repair_mod,1,wrench_hooks,WRENCH_NHOOK,"field_repair"));
  wrench_slots_and_surface();
  /* Native classification's last (tripwire) test and nonmatching continuation. */
  assert(is_wrench(wrench) && !is_wrench("Gadgets/Wrench/U_WrenchSkin"));
  /* Supply the actual classifier's stack-local asset path in its own Win64 frame. */
  extern unsigned classify_wrench(Addr,const char *);
  assert(classify_wrench(repair_mod+0xa9185,wrench)==4);
  assert(classify_wrench(repair_mod+0xa9185,"Gadgets/Fake/U_Fake")==0);
  prepare_hull(0,0);prepare_hull(1,1);
  AT(Addr,repair_mod,MOD_LOCAL_ID)=73;AT(Addr,players[4],0x38)=73;
  AT(uint64_t,repair_mod,MOD_TICK)=100;
  /* Native cooldown, then candidate commit: no charges needed for a wrench. */
  redirect(repair_mod+0x11f1ba,(Addr)frame_yes);redirect(repair_mod+0x11f0fb,(Addr)frame_no);
  AT(unsigned,fp-0x60,0)=2;AT(unsigned,fp-0x60,4)=4;
  AT(Addr,fp-0x20,0)=(Addr)command;
  regs(); frame_gpr[14]=4;go(0x11ed7d);
  assert(frame_branch && AT(unsigned,task,0x18)==4 && AT(unsigned,task,0x1c)==2);
  assert(!AT(Addr,task,8) && !AT(Addr,task,0x10) && AT(SpotVec,task,0xac).z==pos[1].z-1.6f);
  assert(wrench_jobs[0].hull==(Addr)vehicles[1] && wrench_pick(1,&from)->hull==(Addr)vehicles[1]);
  assert(wrench_pick(2,&from)->hull==(Addr)vehicles[0]); /* third mechanic may not join */
  AT(Addr,task,0)=(Addr)bodies[0];AT(unsigned,task,0x20)=2;
  AT(uint64_t,repair_mod,MOD_TICK)=112; AT(uint64_t,task,0x38)=100;
  redirect(repair_mod+0x11f245,(Addr)frame_yes);
  regs();go(0x11f240);assert(AT(unsigned,task,0x20)==2);
  AT(Addr,fp,-0x68)=(Addr)wrench;
  redirect(repair_mod+0x120217,(Addr)frame_yes);
  regs();frame_gpr[0]=4;frame_gpr[2]=112;go(0x1201aa);assert(command[16] && !command[17]);
  ready=false;regs();frame_gpr[0]=4;frame_gpr[2]=113;go(0x1201aa);assert(!command[16]);
  AT(float,health[1],0x20)=990;AT(uint64_t,repair_mod,MOD_TICK)=124;
  regs();go(0x11f240);assert(AT(unsigned,task,0x20)==3 && !wrench_jobs[0].hull);
  redirect(repair_mod+0x11f731,(Addr)frame_yes);
  regs();go(0x11f6f0);assert(AT(uint64_t,task,0x88)==124+180);
  AT(uint64_t,repair_mod,MOD_TICK)=310;AT(unsigned,players[3],0x1c34)=2;
  assert(!wrench_pick(0,&from)); /* full friendly, damaged enemy */
  AT(float,health[1],0x20)=400;AT(uint64_t,repair_mod,MOD_TICK)=350;blocked=(Addr)vehicles[1];
  assert(!wrench_pick(0,&from)); /* the requested hull must actually be hit */
  AT(unsigned,players[3],0x1c34)=1;seat_table[0][0]=0;prepare_hull(0,1);
  AT(uint64_t,repair_mod,MOD_TICK)=400;
  assert(wrench_pick(0,&from)->hull==(Addr)vehicles[0]); /* reachable AI passenger, no driver */
  puts("PASS native wrench kind/commit/input/cooldown, loadout bans, local passenger priority, cap and release");
}

/* Redirect classification exits to a private epilogue for the classifier's stack. */
unsigned classify_wrench(Addr entry,const char *path) {
  extern unsigned run_wrench_class(Addr,const char *);
  extern void classified(void),unclassified(void);
  redirect(repair_mod+0xa91a1,(Addr)classified);redirect(repair_mod+0xa92b0,(Addr)unclassified);
  return run_wrench_class(entry,path);
}
__asm__(".intel_syntax noprefix\n.global run_wrench_class,classified,unclassified\n"
  "run_wrench_class:\npush rdi\nsub rsp,0x1a0\nmov r8,rcx\nlea rdi,[rsp+0xe0]\n"
  "1: mov al,[rdx]\ninc rdx\nstosb\ntest al,al\njnz 1b\nxor eax,eax\njmp r8\n"
  "classified: mov eax,edi\njmp 2f\nunclassified: xor eax,eax\n2: add rsp,0x1a0\npop rdi\nret\n.att_syntax prefix");
