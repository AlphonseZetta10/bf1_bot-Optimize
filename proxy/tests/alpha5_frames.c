/* Exercise the v0.5 assembly adapters with the MSK frame layout and mock
   handlers. No game or upstream code is executed by this fixture. */
#include "../proxy.c"
#include "../alpha5_layout.inc"
#include "engine_fixture.h"
#include <assert.h>

enum { AX,CX,DX,R8,R9,R10,R11,SI,DI,BP,R12,R13,R14,R15,BX };
Addr frame_gpr[15], frame_entry, frame_roster, frame_manager;
float frame_xmm[16];
BYTE frame_branch;
extern Addr frame_locals[];
extern void run_game_frame(void), frame_yes(void), frame_no(void);
static Addr stack[64], rows[36];
static unsigned calls;

static unsigned choose(Addr player,unsigned bot,Addr list,unsigned cls) {
  assert(player==42 && bot==9 && list==(Addr)rows && cls==2);
  ++calls;
  return 0x106;
}

static void filter(Addr player,unsigned cls,unsigned slot,T5Pool *pool) {
  assert(player==42 && pool->bot==9 && cls==2 && slot==5);
  assert(pool->count==3 && pool->entries==(Addr)rows);
  pool->count=1;
  pool->entries+=8;
  ++calls;
}

static BYTE confirm(Addr player,unsigned bot,Addr list,Addr end) {
  assert(player==42 && bot==9 && list==(Addr)rows && end==(Addr)(rows+36));
  ++calls;
  return 1;
}

static uint64_t infantry(Addr service,Addr player,unsigned bot,T5Submit submit) {
  assert(service==17 && player==42 && bot==9 && (Addr)submit==35);
  ++calls;
  return T5_REBUILD;
}

static bool interest(const CrewSnapshot *seat,unsigned kind,unsigned team,unsigned bot) {
  assert((Addr)seat==frame_gpr[BP]+0x10 && kind==3 && team==2 && bot==9);
  ++calls;
  return true;
}

static void axes(Addr seat,unsigned bot,Addr vector,float pitch) {
  assert(seat==17 && bot==9 && vector==frame_gpr[BP]+0x48 && pitch==1.25f);
  ++calls;
}

/* Model the host's stack at the post-entry sites. All
   continuations below are fixture code, including the two epilogues. */
Addr mock_site,mock_depth;
extern void mock_start(void),mock_yes(void),mock_no(void),mock_check(void),mock_submit(void);
__asm__(
  ".text\n"
  "mock_start:\n leaq frame_yes(%rip),%r9\n pushq %r9\n subq mock_depth(%rip),%rsp\n jmp *mock_site(%rip)\n"
  "mock_yes:\n addq mock_depth(%rip),%rsp\n addq $8,%rsp\n jmp frame_yes\n"
  "mock_no:\n addq mock_depth(%rip),%rsp\n addq $8,%rsp\n jmp frame_no\n"
  "mock_check:\n sete %al\n cmpq %rdx,%rbp\n jne 1f\n cmpq %rcx,%rsi\n jne 1f\n"
  "movq 0x40(%rsp),%rbp\n addq $0x20,%rsp\n popq %rsi\n ret\n"
  "mock_submit:\n leaq 0x16b0(%rbp),%r8\n cmpq %rsp,%r8\n jne 1f\n"
  "popq %r15\n popq %r14\n popq %r13\n popq %r12\n popq %rdi\n popq %rsi\n popq %rbp\n"
  "movl $37,%eax\n ret\n1: ud2\n");

static void run_at(const BYTE *code,const BYTE *end,const BYTE *slots,Addr fn,Addr first,Addr second,Addr third,int depth) {
  BYTE *entry=VirtualAlloc(NULL,256,MEM_RESERVE|MEM_COMMIT,PAGE_READWRITE);
  assert(entry && end-code<=256);
  memcpy(entry,code,end-code);
  Addr args[]={fn,first,second,third};
  memcpy(entry+(slots-code),args,end-slots);
  DWORD old;
  assert(VirtualProtect(entry,256,PAGE_EXECUTE_READ,&old));
  assert(FlushInstructionCache(GetCurrentProcess(),entry,256));
  mock_site=(Addr)entry;
  mock_depth=depth;
  frame_entry=depth<0 ? mock_site : (Addr)mock_start;
  run_game_frame();
  assert(VirtualFree(entry,0,MEM_RELEASE));
}

#define run(...) run_at(__VA_ARGS__,-1)
#define RUN(name,fn) run(R2_VENEER(name),(Addr)fn,(Addr)frame_yes,(Addr)frame_no,0)

static BYTE mock_player[0x1dc0];
static A5Selection *mock_kit(Addr player,Addr asset,Addr team,const Addr *entry) {
  assert(player==(Addr)mock_player && asset==17 && team==9 && *entry==(Addr)frame_yes);
  a5_selection=(A5Selection){.kit=42,.visual=73,.special=1};
  return &a5_selection;
}
static BYTE mock_permission(Addr controller,Addr player,Addr caller,BotSpawnPermission check) {
  assert(controller==(Addr)mock_player && player==17 && caller==(Addr)frame_yes);
  BYTE result=check(controller,player);
  return result+2;
}
static unsigned mock_deploy(Addr service,BYTE granted,Addr caller,T5Submit submit) {
  assert(service==(Addr)mock_player && granted==1 && caller==(Addr)frame_yes);
  return submit(service,granted)+1;
}
static BYTE mock_seat(Addr player,Addr vehicle,unsigned seat,Addr caller) {
  assert(player==42 && vehicle==17 && caller==(Addr)frame_yes);
  return seat==1;
}
static BYTE mock_menu(Addr service,Addr player,unsigned team,Addr caller) {
  assert(service==42 && player==17 && caller==(Addr)frame_yes);
  return team;
}
static void host_frames(void) {
  for (unsigned i=0;i<2;i++) {
    frame_gpr[AX]=(Addr)mock_player;
    frame_gpr[SI]=9;
    frame_gpr[CX]=i ? 17 : 0;
    frame_gpr[DX]=17;
    run_at(R2_VENEER(a5_host_kit),(Addr)mock_kit,(Addr)mock_yes,(Addr)mock_no,0,0);
    assert(frame_branch==!i && frame_gpr[DI]==42 && frame_gpr[BX]==73 && (BYTE)frame_gpr[R12]==1);
    assert(*(Addr *)(mock_player+0x1db0)==17 && frame_gpr[CX]==i*17);
    mock_player[0xc0]=i;
    frame_gpr[CX]=(Addr)mock_player;
    run_at(R2_VENEER(a5_host_permission),(Addr)mock_permission,(Addr)mock_check,0,0,0x28);
    assert(frame_branch && (BYTE)frame_gpr[AX]==3-i);
    frame_gpr[CX]=42;
    frame_gpr[DX]=17;
    frame_gpr[R8]=i;
    run_at(R2_VENEER(a5_host_driver),(Addr)mock_seat,(Addr)mock_yes,(Addr)mock_no,0,0x78);
    assert(frame_branch==i && frame_gpr[BX]==42 && frame_gpr[SI]==17 && frame_gpr[BP]==i);
  }
  run_at(R2_VENEER(a5_host_name),(Addr)mock_seat,(Addr)mock_yes,0,0,0x78);
  assert(frame_branch && frame_gpr[R13]==42 && frame_gpr[R14]==17 && frame_gpr[BP]==1);
  frame_gpr[CX]=(Addr)mock_player;
  frame_gpr[DX]=1;
  run_at(R2_VENEER(a5_host_deploy),(Addr)mock_deploy,(Addr)mock_submit,0,0,0x38);
  assert(frame_branch && frame_gpr[AX]==38);
  frame_gpr[CX]=42;
  frame_gpr[DX]=17;
  for (unsigned outcome=0;outcome<3;outcome++) {
    frame_gpr[R8]=outcome;
    run_at(R2_VENEER(a5_team_request),(Addr)mock_menu,(Addr)mock_no,0,0,0x1a8);
    assert(frame_branch==(outcome!=2) && (BYTE)frame_gpr[AX]==outcome);
  }
  puts("v0.5 post-entry frames: kit, permission, deploy, name and both driver branches passed");
}

static void horse_reports(void) {
  BYTE synced[0x60]={0};
  Addr current=(Addr)synced;
  /* The landing point is after feedback. No rider or vehicle owner is
     required for the horse's own predicted damage to take this path. */
  for (unsigned mounted=0;mounted<2;mounted++) {
    frame_gpr[R13]=mounted ? 42 : 0;
    frame_xmm[7]=100;
    frame_xmm[6]=60;
    synced[0x57]=0;
    RUN(a5_horse_report,&current);
    assert(!frame_branch && frame_xmm[6]==60 && frame_xmm[7]==100);
    synced[0x57]=1;
    RUN(a5_horse_report,&current);
    assert(frame_branch && frame_gpr[R13]==(mounted ? 42 : 0));
    frame_xmm[6]=100;
    RUN(a5_horse_report,&current);
    assert(!frame_branch);
  }
  current=0;
  frame_xmm[6]=0;
  RUN(a5_horse_report,&current);
  assert(!frame_branch);
  puts("v0.5 horse: unchanged HP, server-only, client-authorized, mounted, empty and teardown passed");
}

#define AT(type,base,offset) (*(type *)((Addr)(base)+(offset)))
static void player_cards(void) {
  const char *factions[]={"AHU","UK","GER","USA","OTM","ITA","FRA","RUS","BOL","UKG","OTT","UKM"};
  Addr option[]={1ull<<32,123},part[5]={[4]=(Addr)(option+1)};
  Addr parts[]={1ull<<32,(Addr)part},table[3]={[2]=(Addr)(parts+1)};
  Addr kits[2][5][19]={0},lists[2][12]={0},assets[2][6]={0},teams[2][4]={0};
  Addr array[]={0,(Addr)teams[0],(Addr)teams[1]};
  Addr link[5]={[4]=(Addr)array},context[7]={[6]=(Addr)link};
  char paths[2][5][96];
  Addr ordinary[19]={[2]=(Addr)"Gameplay/Kits/UKSupport",[12]=(Addr)"support"};
  Addr vehicle[19]={[2]=(Addr)"Gameplay/Kits/UKPilot",[11]=2,[12]=(Addr)"pilot"};
  a5_player_vtable=ordinary[0]=vehicle[0]=0x707070;
  a5_player_enabled=true;
  for (unsigned i=0;i<2;i++) {
    teams[i][3]=(Addr)assets[i];
    assets[i][5]=(Addr)(lists[i]+1);
    lists[i][0]=10ull<<32;
    for (unsigned j=1;j<=4;j++) lists[i][j]=(Addr)ordinary;
    lists[i][5]=(Addr)vehicle;
  }
  for (unsigned n=0;n<ARRAYSIZE(factions);n++) {
    for (unsigned i=0;i<2;i++) for (unsigned k=0;k<5;k++) {
      Addr *kit=kits[i][k];
      snprintf(paths[i][k],sizeof paths[i][k],"Gameplay/Kits/%s%s%s",factions[n],elite_names[k],
               i ? "_Operation6_Verdun" : "");
      kit[0]=a5_player_vtable;
      kit[2]=(Addr)paths[i][k];
      kit[6]=kit[10]=(Addr)table;
      kit[9]=0xfeed0000;
      kit[11]=1;
      kit[12]=(Addr)elite_names[k];
      lists[i][6+k]=(Addr)kit;
    }
    assert(a5_menu_team((Addr)array,0)==0);
    frame_gpr[CX]=(Addr)array;
    frame_gpr[DX]=1;
    RUN(p1_call,a5_menu_team);
    assert(frame_gpr[AX]==array[1] && a5_cards_seen[1][0].ready==31);
    assert(!kits[0][0][11] && kits[1][0][11]==1);
    a5_player_world((Addr)context,1000*n);
    assert(a5_menu_team((Addr)array,2)==array[2]);
    for (unsigned i=0;i<2;i++) {
      assert(a5_cards_seen[0][i].ready==31 && a5_cards_seen[1][i].ready==31);
      for (unsigned k=0;k<5;k++) {
        Addr *kit=kits[i][k];
        assert(lists[i][6+k]==(Addr)kit && kit[9]==0xfeed0001 && kit[11]==0);
        assert(kit[2]==(Addr)paths[i][k] && kit[6]==(Addr)table && kit[10]==(Addr)table);
      }
    }
  }
  /* A menu-only modification must not leave the selection unusable. */
  kits[0][0][9]=0;
  assert(!kits[0][0][11] && a5_menu_team((Addr)array,1)==array[1]);
  assert(kits[0][0][9]==1 && !kits[0][0][11]);
  for (unsigned k=0;k<5;k++) {
    kits[0][k][9]=0;
    kits[0][k][11]=1;
  }
  kits[0][0][0]=0;
  kits[0][1][12]=(Addr)"support";
  kits[0][2][6]=0;
  kits[0][3][10]=0;
  kits[0][4][2]=(Addr)"Gameplay/Kits/UKRunner_unknown";
  assert(a5_menu_team((Addr)array,1)==array[1]);
  assert(!a5_cards_seen[1][0].ready && a5_cards_seen[1][0].failed==14);
  for (unsigned k=0;k<5;k++) assert(!kits[0][k][9] && kits[0][k][11]==1);
  assert(!ordinary[9] && !ordinary[11] && !vehicle[9] && vehicle[11]==2);
  a5_player_enabled=false;
  puts("v0.5 player: native menu, both teams, 12 factions x 5 kits, operation variants and rejection checks passed");
}
static Addr clients[3][2048],soldiers[3][300],chair[3][32],tables[3],hull[80],model[64];
static T5Panel console;
static Addr old_manager[100],game_context[30],roster[3],component[4096],bots[256];
static unsigned submitted;
static Addr copy_hit(Addr dst,const BYTE *hit) {
  memcpy((void *)dst,hit,0xc6);
  AT(float,component,0x20)-=AT(float,dst,0x88);
  return dst;
}
static BYTE exit_seat(Addr p,BYTE force,BYTE notify) {
  assert(!force && notify);
  unsigned at=spot_int(p+0x1d30);
  assert(chair[at][21]==p);
  chair[at][21]=0;
  AT(Addr,p,0x1d38)=AT(Addr,p,0x1d58)=spot_ptr(p+0x1d18);
  return 1;
}
static BYTE take_seat(Addr p,Addr entity,unsigned seat) {
  assert(entity==(Addr)hull && seat<3 && !chair[seat][21]);
  if (t5_mounted(p)) exit_seat(p,0,1);
  AT(Addr,p,0x1d38)=AT(Addr,p,0x1d58)=entity;
  AT(unsigned,p,0x1d30)=AT(unsigned,p,0x1d50)=seat;
  chair[seat][21]=p;
  return 1;
}
static void input(Addr player,Addr command) {
  assert(player==roster[1] && command==repair_mod+0x776f360);
  ++submitted;
}
static float trigger;
static bool button,stuck;
static unsigned released;
static Addr active_weapon;
static Addr held(Addr soldier) {
  assert(soldier==(Addr)soldiers[1]);
  return active_weapon;
}
static float read_action(Addr command,unsigned id) {
  assert(command==repair_mod+0x776f360 && id==0x3caf8530);
  return button ? 1 : trigger;
}
static void write_axis(Addr command,unsigned id,float value) {
  assert(command==repair_mod+0x776f360 && id==0x3caf8530 && value==0);
  if (!stuck) trigger=value;
}
static void write_button(Addr command,unsigned id,BYTE value) {
  assert(command==repair_mod+0x776f360 && id==0x3caf8530 && value==0);
  button=false;
  ++released;
}
static float shot(ULONGLONG now) {
  trigger=1;
  button=true;
  Addr cmd=repair_mod+0x776f360;
  a5_fire_at(roster[1],cmd,now);
  return read_action(cmd,A5_FIRE);
}
static void simulate_hit(unsigned source,unsigned target,float expect) {
  BYTE hit[0xd0]={0};
  Addr src=(Addr)hit,body=(Addr)soldiers[target],hp=(Addr)component;
  component[0]=t5_host+0x2cc65b0;
  component[1]=(Addr)&body;
  AT(float,hit,0x88)=40;
  AT(float,hp,0x20)=100;
  frame_gpr[CX]=hp+0x7d40; frame_gpr[DX]=src;
  frame_gpr[R14]=body; frame_gpr[R15]=roster[source];
  RUN(a5_host_hit,a5_hit);
  assert(frame_branch && frame_gpr[AX]==hp+0x7d40 && AT(float,hit,0x88)==40);
  frame_gpr[SI]=hp; frame_gpr[DI]=51;
  RUN(a5_host_hp,a5_hp);
  assert(frame_branch && frame_gpr[AX]==51 && fabsf(100-AT(float,hp,0x20)-expect)<0.001f);
}
static void refresh(DWORD now) {
  T5Match match={0};
  T5Roster snapshot={0};
  assert(t5_scan((Addr)roster,3,0,&match,&snapshot));
  t5_server_roster(&snapshot.guests,now);
}
static void key(unsigned n,DWORD now) {
  refresh(now);
  assert(a5_shortcut(&console,n,now+1));
  t5_server_input((Addr)roster,3,now+2);
}
static bool reject_team;
static void assign_team(Addr player,unsigned team) {
  assert(t5_owned(player)>=0 && !spot_ptr(player+0x1d18));
  AT(unsigned,player,0x1c34)=team;
}
static BYTE transfer_team(Addr service,Addr player,unsigned team,BYTE flag,BYTE capacity) {
  assert(service==t5_host+0x3a06cf0 && team==3-spot_int(player+0x1c34) && flag && !capacity);
  assert(player==roster[0] || t5_owned(player)>=0);
  if (reject_team && player==roster[0]) return 0;
  AT(Addr,player,0x1d18)=AT(Addr,player,0x1d38)=0;
  AT(unsigned,player,0x1c34)=team;
  return 1;
}
static void team_rules(void) {
  static Addr rest[62][1024];
  Addr lineup[64]={roster[0],roster[1]};
  Addr p=roster[0],service=t5_host+0x3a06cf0;
  t5_change=transfer_team;
  t5_assign=assign_team;
  t5_priority=T5_TEAMS;
  AT(Addr,old_manager,0x2c0)=(Addr)lineup;
  AT(unsigned,old_manager,0x10)=64;
  AT(unsigned,repair_mod,0x75b66dc)=63;
  AT(Addr,repair_mod,0x7c196d8)=spot_ptr(p+0x38);
  for (unsigned i=1;i<64;i++) {
    if (i>1) lineup[i]=(Addr)rest[i-2];
    Addr q=lineup[i];
    AT(unsigned,q,0x1d08)=i;
    AT(Addr,q,0x38)=T5_BOT_BASE+i;
    AT(Addr,repair_mod,0x75bfb00+8*(i-1))=q;
    AT(unsigned,repair_mod,0x75bd2d0+4*(i-1))=AT(unsigned,q,0x1c34)=1+(i&1);
  }
  for (unsigned server=0;server<2;server++) {
    alpha_server=server;
    t5_human=server ? 0 : p;
    for (unsigned round=0;round<2;round++) {
      DWORD now=1000+round*1000;
      AT(Addr,p,0x1d18)=(Addr)soldiers[0];
      AT(Addr,p,0x1d38)=round ? (Addr)hull : 0;
      T5Match m={0};
      T5Roster view={0};
      assert(t5_scan((Addr)lineup,64,0,&m,&view));
      if (server) t5_server_roster(&view.guests,now);
      for (unsigned h=0;h<2;h++) {
        frame_gpr[DX]=h ? p : roster[1];
        frame_gpr[R8]=0; frame_gpr[R9]=1;
        frame_gpr[AX]=(Addr)game_context;
        RUN(a5_team_a,a5_manual);
        assert(frame_branch && frame_gpr[DI]==h && frame_gpr[R15]==1);
        frame_gpr[R8]=0;
        RUN(a5_team_b,a5_manual);
        assert(frame_branch && frame_gpr[BX]==h && frame_gpr[DI]==1);
        frame_gpr[R8]=0;
        RUN(a5_team_c,a5_manual);
        assert(frame_branch && frame_gpr[R14]==h && frame_gpr[R12]==1);
      }
      assert(a5_menu(service,p,2-round,service)==2);
      if (server) {
        assert(a5_shortcut(&console,9,now+1));
        t5_server_input((Addr)lineup,64,now+2);
      } else assert(a5_menu(service,p,2-round,round ? t5_host+0x14f9b32 : repair_mod+0xd72e1)==1);
      assert(!spot_ptr(p+0x1d18) && !spot_ptr(p+0x1d38) && spot_int(p+0x1c34)==2-round);
      m=(T5Match){.requester=p};
      assert(t5_match((Addr)lineup,64,0,&m) && m.members[1]==32 && m.members[2]==32);
      for (unsigned i=1;i<64;i++)
        assert(spot_int(lineup[i]+0x1c34)==spot_int(repair_mod+0x75bd2d0+4*(i-1)));
      t5_check_team((Addr)lineup,64,t5_pending_team.due);
    }
  }
  AT(Addr,old_manager,0x2c0)=(Addr)roster;
  AT(unsigned,old_manager,0x10)=3;
  AT(unsigned,repair_mod,0x75b66dc)=1;
  AT(Addr,p,0x1d18)=(Addr)soldiers[0];
  AT(Addr,roster[1],0x1d18)=(Addr)soldiers[1];
  AT(unsigned,roster[1],0x1c34)=AT(unsigned,repair_mod,0x75bd2d0)=2;
  refresh(4000);
  assert(!a5_shortcut(&console,9,4001));
  console.request=((LONG64)4002<<32)|((LONG64)console.slots[0].ticket<<12)|13;
  t5_server_input((Addr)roster,3,4003);
  refresh(4010);
  assert(a5_shortcut(&console,9,4011));
  t5_server_input((Addr)roster,3,7000);
  assert(spot_int(p+0x1c34)==1);
  reject_team=true;
  key(9,7100);
  assert(spot_int(p+0x1c34)==1 && spot_int(roster[1]+0x1c34)==2 && spot_int(repair_mod+0x75bd2d0)==2);
  reject_team=false;
  key(9,7200);
  assert(spot_int(p+0x1c34)==2 && spot_int(roster[1]+0x1c34)==1 && spot_int(roster[2]+0x1c34)==2);
  t5_priority=T5_SEATS;
  refresh(7300);
  assert(!a5_shortcut(&console,9,7301) && !a5_manual(p));
  AT(unsigned,p,0x1c34)=1;
  AT(Addr,p,0x1d18)=(Addr)soldiers[0];
  AT(Addr,roster[1],0x1d18)=(Addr)soldiers[1];
  AT(unsigned,roster[1],0x1c34)=AT(unsigned,repair_mod,0x75bd2d0)=2;
  t5_server_reset();
  refresh(8000);
  puts("v0.5 solo + server: 32v32 live/vehicle switching, menu, bound F10, expired request, rollback and opt-out passed");
}
static unsigned deployments;
static void set_role(Addr player,Addr role) {
  AT(Addr,player,0x11a8)=role;
}
static void prepare_kit(Addr player,unsigned bot,Addr kit,Addr visual) {
  assert(player==roster[1] && !bot && kit && visual);
}
static BYTE permit(Addr controller,Addr player) {
  assert(!controller && player==roster[1]);
  return 1;
}
static unsigned deploy(Addr service,BYTE granted) {
  assert(service==roster[1]+0x2100 && granted);
  ++deployments;
  return 0;
}
static float range=30;
static BYTE position(Addr soldier,SpotVec *out) {
  *out=(SpotVec){.z=soldier==(Addr)soldiers[0] ? range : 0};
  return 1;
}
static void reload_rules(void) {
  t5_next_read=0;
  t5_modified=(FILETIME){0};
  a5_settings(GetTickCount64());
}
static void sight_rules(bool server) {
  Addr cmd=repair_mod+0x776f360;
  Addr asset[3]={0,0,(Addr)"Gameplay/Weapons/Grenades/U_SmokeGrenade"};
  Addr shotgun[3]={0,0,(Addr)"Gameplay/Weapons/Shotguns/Model10A/U_Model10A"};
  Addr projectile[32]={0},other[32]={0},explosion[32]={0},source[8]={0};
  Addr function[32]={0},data[32]={0},firing[80]={0},holder[96]={0},weapon[96]={0};
  Addr selection[7][12]={0},weapons[7]={0},inventory[256]={0};
  AT(Addr,source,0x30)=(Addr)projectile;
  AT(Addr,projectile,0xb8)=AT(Addr,explosion,0x28)=(Addr)other;
  AT(SpotVec,explosion,0x40)=(SpotVec){.z=15};
  AT(Addr,function,0xe0)=(Addr)projectile;
  AT(Addr,data,0x10)=(Addr)function;
  AT(Addr,firing,0x130)=(Addr)data;
  AT(Addr,holder,0x2f0)=(Addr)firing;
  AT(Addr,weapon,0x288)=(Addr)holder;
  AT(Addr,inventory,0x7c0)=(Addr)weapons;
  AT(Addr,inventory,0x7c8)=(Addr)(weapons+7);
  inventory[0]=t5_host+0x2c69858;
  weapon[0]=t5_host+0x2c6e6b8;
  firing[0]=t5_host+0x2dfbcc8;
  weapons[6]=(Addr)weapon;
  AT(unsigned,t5_host,0x34a49b0)=0x2000;
  AT(Addr,roster[0],0x2740)=(Addr)selection;
  AT(Addr,roster[0],0x2748)=(Addr)(selection+7);
  AT(Addr,soldiers[0],0x8e0)=(Addr)inventory;
  AT(Addr,soldiers[1],0x8e0)=(Addr)inventory;
  assert(WritePrivateProfileStringW(L"OfflineAI",L"smoke_sight",L"1",t5_file));
  assert(WritePrivateProfileStringW(L"OfflineAI",L"shotgun_reaction_ms",L"400",t5_file));
  reload_rules();
  assert(sight_smoke && sight_reaction_ms==400);
  a5_type_count=0;
  a5_inventory(roster[0],(Addr)soldiers[0],-1);
  assert(!a5_type_count);
  selection[6][1]=(Addr)asset;
  t5_poll_roster((Addr)old_manager,(Addr)roster,server ? 3 : 2,GetTickCount64());
  assert(a5_type_count==1);
  a5_type_count=0;
  AT(Addr,repair_mod,0x7d1f3e0)=(Addr)asset;
  a5_inventory(roster[1],(Addr)soldiers[1],0);
  assert(a5_type_count==1);
  AT(Addr,repair_mod,0x7d1f3e0)=0;
  AT(Addr,source,0x30)=(Addr)other;
  a5_detonate((Addr)explosion,(Addr)source);
  assert(!a5_clouds);
  AT(Addr,source,0x30)=(Addr)projectile;
  frame_gpr[DI]=(Addr)explosion;
  frame_gpr[SI]=(Addr)source;
  frame_gpr[R8]=57; frame_gpr[R9]=55;
  RUN(a5_host_smoke,a5_detonate);
  assert(frame_branch && frame_gpr[R8]==57 && frame_gpr[R9]==55 && a5_clouds==1);
  ULONGLONG now=sight_live_until-18000;
  AT(unsigned,cmd,0x4d0)=5;
  AT(float,cmd,0x4f0)=0.1f;
  assert(shot(now)==0 && a5_stopped[A5_SMOKE]==1 && AT(unsigned,cmd,0x4d0)==5);
  AT(float,cmd,0x4f0)=1.5f;
  assert(!shot(now+50) && AT(float,cmd,0x4f0)==0.1f);
  AT(unsigned,cmd,0x4d0)=4;
  assert(!shot(now+80) && AT(unsigned,cmd,0x4d0)==4);
  AT(Addr,bots,0x4d8)=AT(Addr,bots,0x4e0)=0;
  assert(!shot(now+81)); /* A queued shot has lost both the target and the new view. */
  AT(Addr,bots,0x4d8)=roster[0];
  AT(Addr,bots,0x4e0)=(Addr)soldiers[0];
  unsigned before=released;
  a5_fire_at(roster[1],cmd,now+81);
  assert(released==before);
  AT(unsigned,cmd,0x4d0)=5;
  AT(BYTE,bots,0x70a)=0;
  assert(shot(now+90)==1); /* Tool in use. */
  active_weapon=weapons[0]=(Addr)weapon;
  assert(!shot(now+100)); /* Held primary with a stale fire command. */
  AT(BYTE,bots,0x70a)=1;
  stuck=true;
  assert(shot(now+110)==1 && a5_failed==1 && a5_stopped[A5_SMOKE]==5);
  stuck=false;
  assert(shot(now+18001)==1);
  range=5;
  AT(SpotVec,explosion,0x40)=(SpotVec){.z=3};
  a5_detonate((Addr)explosion,(Addr)source);
  assert(!shot(now+120) && a5_stopped[A5_SMOKE]==6);
  assert(WritePrivateProfileStringW(L"OfflineAI",L"smoke_sight",L"0",t5_file));
  reload_rules();
  assert(!sight_smoke);
  t5_primary[0]=(Addr)shotgun;
  assert(!shot(now+200) && !shot(now+599) && shot(now+600)==1 && a5_stopped[A5_SHOTGUN]==2);
  active_weapon=t5_primary[0]=0;
  range=30;
  assert(WritePrivateProfileStringW(L"OfflineAI",L"AimErrorBoost",L"1",t5_file));
  reload_rules();
  AT(float,cmd,0x4f0)=0;
  assert(!shot(now+700));
  AT(float,cmd,0x4f0)=1;
  assert(!shot(now+720) && AT(float,cmd,0x4f0)>0 && AT(float,cmd,0x4f0)<0.2f);
  assert(shot(now+1100)==1);
  for (unsigned ms=1120;ms<=2200;ms+=20) shot(now+ms);
  assert(a5_stopped[A5_PAUSE]>0 && a5_stopped[A5_FIRST]==2 && t5_firing>0);
  assert(a5_pressed==a5_stopped[A5_FIRST]+a5_stopped[A5_PAUSE]+t5_firing);
  assert(WritePrivateProfileStringW(L"OfflineAI",L"AimErrorBoost",L"0",t5_file));
  reload_rules();
  assert(shot(now+2400)==1 && !a5_stopped[A5_FIRST] && !t5_aim_spread);
  AT(Addr,soldiers[0],0x8e0)=AT(Addr,soldiers[1],0x8e0)=0;
  AT(Addr,roster[0],0x2740)=AT(Addr,roster[0],0x2748)=0;
  memset(sight_clouds,0,sizeof sight_clouds);
  a5_type_count=0;
  sight_live_until=0;
  printf("v0.5 %s: inventory -> detonation -> obstruction, trigger readback, first shot, tracking, burst and shotgun passed\n",server?"server":"solo");
}
static void host_rules(bool server) {
  alpha_server=server;
  t5_human=server ? 0 : roster[0];
  AT(Addr,repair_mod,0x7c196d8)=spot_ptr(roster[0]+0x38);
  assert(WritePrivateProfileSectionW(L"OfflineAI",
    L"EliteBots=1\0EliteMask=1\0ElitePerTeam=2\0EliteCooldown=25\0"
    L"banned_weapons=BadGun\0banned_gadgets=U_TripWireBomb,U_TripWireGas,U_TripWireBurn\0"
    L"CavalryFocusLimit=1\0HorseAimPercent=100\0CavalryLagMs=200\0"
    L"soldier_damage_percent=125\0player_damage_dealt_percent=150\0"
    L"player_damage_taken_percent=50\0ai_damage_percent=120\0",t5_file));
  reload_rules();
  assert(t5_active() && elite_limit==2 && elite_cooldown==25000 && gadget_count==3);
  simulate_hit(0,1,75);
  simulate_hit(1,0,25);
  simulate_hit(1,1,60);
  if (server) simulate_hit(0,2,40);
  Addr player=roster[1],cmd=repair_mod+0x776f360;
  Addr horse_hp=t5_host+0x2cd8758;
  AT(Addr,hull,0x210)=(Addr)&horse_hp;
  AT(Addr,roster[0],0x1d38)=(Addr)hull;
  AT(Addr,bots,0x4d8)=roster[0];
  AT(Addr,bots,0x4e0)=(Addr)soldiers[0];
  a5_position=position;
  AT(unsigned,cmd,0x4d0)=5;
  AT(float,cmd,0x4f0)=AT(float,cmd,0x4f4)=0;
  a5_fire(player,cmd);
  assert(t5_cav.lowered==1 && AT(float,cmd,0x4f4)<0);
  T5Rider *r=&t5_cav.riders[0];
  r->sampled-=100;
  r->pos.x=-1;
  a5_fire(player,cmd);
  assert(t5_cav.delayed==1 && AT(float,cmd,0x4f0)>0);
  r->active[0].shooter=roster[2];
  a5_fire(player,cmd);
  assert(t5_cav.blocked==1 && !trigger && a5_stopped[A5_RIDER]==1 && AT(unsigned,cmd,0x4d0)==5);
  AT(Addr,roster[0],0x1d38)=AT(Addr,hull,0x210)=0;
  sight_rules(server);
  AT(Addr,bots,0x4d8)=AT(Addr,bots,0x4e0)=0;
  AT(Addr,hull,0x30)=(Addr)model;
  AT(Addr,model,0x1d8)=(Addr)"Gameplay/Vehicles/GER_A7V/GER_A7V";
  AT(Addr,hull,0x1c0)=(Addr)tables;
  claim_active=true;
  claim_percent[CLAIM_HEAVY]=0;
  assert(!a5_driver(player,(Addr)hull,0,repair_mod+0xe440d));
  assert(a5_driver(roster[0],(Addr)hull,0,repair_mod+0xe440d));
  assert(a5_driver(player,(Addr)hull,1,repair_mod+0xe440d));
  claim_percent[CLAIM_HEAVY]=100;
  assert(a5_driver(player,(Addr)hull,0,repair_mod+0xe440d));
  claim_active=false;
  t5_drive=false;
  assert(!a5_driver(player,(Addr)hull,0,repair_mod+0xe440d));
  assert(a5_driver(player,(Addr)hull,1,repair_mod+0xe440d));
  assert(a5_driver(roster[0],(Addr)hull,0,repair_mod+0xe440d));
  claim_active=t5_drive=true;
  t5_grace=5000;
  AT(unsigned,player,0x1c34)=1;
  assert(!a5_driver(player,(Addr)hull,0,repair_mod+0xe440d));
  AT(Addr,player,0x1d38)=(Addr)hull;
  assert(a5_driver(player,(Addr)hull,0,repair_mod+0xe440d));
  AT(Addr,player,0x1d38)=0;
  AT(unsigned,player,0x1c34)=2;
  t5_grace=0;
  claim_active=false;
  struct { Addr id; char label[24]; } name={T5_BOT_BASE+1,"unchanged"};
  t5_priority|=T5_NAMES;
  name_count=1;
  strcpy(bot_names[0],"Alpha");
  a5_name(0,player,name.label,repair_mod+0xe9e95);
  assert(!strcmp(name.label,"Alpha"));
  t5_priority&=~T5_NAMES;

  memset(t5_elites,0,sizeof t5_elites);
  memset(t5_plan,0,sizeof t5_plan);
  memset(a5_pending,0,sizeof a5_pending);
  t5_requested[1]=false;
  t5_loadout_ready=true;
  t5_set_role=set_role;
  a5_register=prepare_kit;
  AT(Addr,player,0x1d18)=0;
  AT(unsigned,t5_host,0x34a49b0)=0x2000;
  AT(unsigned,t5_host,0x34a7158)=0x2100;
  AT(unsigned,repair_mod,0x75bd2d0)=2;
  AT(unsigned,repair_mod,0x78d29e0)=0;
  BYTE *built=(BYTE *)(repair_mod+0x7d021e0);
  Addr assets[][26]={{0,0,(Addr)"Gameplay/TripWire/U_TripWireBomb"},{0,0,(Addr)"Gameplay/TripWire/U_TripWireGas"},
    {0,0,(Addr)"Gameplay/TripWire/U_TripWireBurn"},{0,0,(Addr)"Gameplay/Allowed/U_Kit"},
    {0,0,(Addr)"Gameplay/BadGun/U_A"},{0,0,(Addr)"Gameplay/Good/U_B"},{0,0,(Addr)elite_primary_paths[0]}};
  Addr guns[]={2ull<<32,(Addr)assets[4],(Addr)assets[5]},tools[]={4ull<<32,(Addr)assets[0],(Addr)assets[1],(Addr)assets[2],(Addr)assets[3]};
  Addr gun[5]={[4]=(Addr)(guns+1)},tool[5]={[4]=(Addr)(tools+1)};
  Addr slots[]={3ull<<32,(Addr)gun,(Addr)gun,(Addr)tool},group[3]={[2]=(Addr)(slots+1)};
  Addr normal[12]={[6]=(Addr)group,[10]=(Addr)group};
  Addr elite[19]={[0]=a5_player_vtable,[2]=(Addr)"Gameplay/Kits/UKSentry",[6]=(Addr)group,[10]=(Addr)group,
                  [11]=1,[12]=(Addr)"Sentry"};
  Addr list[]={7ull<<32,(Addr)normal,(Addr)normal,(Addr)normal,(Addr)normal,0,0,(Addr)elite};
  Addr team[6]={[3]=123,[5]=(Addr)(list+1)},entry[36]={repair_mod+0xe52b5};
  Addr frame=(Addr)(entry+1),wave=repair_mod+0xe6f4d,point=repair_mod+0xe78bf;
  AT(Addr,frame,0x70)=player;
  set_role(player,(Addr)normal);
  Addr equipment[3][12]={{0,(Addr)assets[5]},{0,(Addr)assets[5]},{0,(Addr)assets[1]}};
  AT(Addr,player,0x2740)=(Addr)equipment;
  AT(Addr,player,0x2748)=(Addr)(equipment+3);
  assert(!a5_kit(roster[0],123,(Addr)team,entry));
  A5Selection *s=a5_kit(player,123,(Addr)team,entry);
  assert(s && !s->special && s->kit==(Addr)normal && AT(Addr,frame,0xf0)==(Addr)s->slots);
  for (unsigned i=0;i<3;i++) {
    Addr items=spot_ptr(s->slots[i]+0x20);
    assert(spot_int(items-4)==1 && spot_ptr(items)==(Addr)assets[i==2 ? 3 : 5]);
  }
  assert(t5_tripwire && tool[4]==(Addr)(tools+1) && tools[1]==(Addr)assets[0]);
  *built=1;
  assert(!a5_permission(0,player,wave,permit) && !*built); /* last gadget was banned */
  equipment[2][1]=(Addr)assets[3];
  assert(a5_kit(player,123,(Addr)team,entry));
  *built=1;
  t5_extra_ms=3000;
  t5_track_body(t5_samples,player,2,(Addr)soldiers[1]);
  t5_track_body(t5_samples,player,2,0);
  assert(!a5_permission(0,player,wave,permit) && *built && t5_samples[0].ready);
  t5_samples[0].ready=GetTickCount64();
  assert(a5_permission(0,player,wave,permit));
  t5_extra_ms=0;
  t5_track_body(t5_samples,player,2,(Addr)soldiers[1]);
  assert(WritePrivateProfileStringW(L"OfflineAI",L"banned_gadgets",L"TripWire",t5_file));
  reload_rules();
  assert(!a5_permission(0,player,wave,permit) && !*built); /* no stale cache */
  AT(unsigned,frame,0x60)=AT(unsigned,repair_mod,0x78d29e0)=0;
  assert(a5_kit(player,123,(Addr)team,entry) && t5_tripwire);
  *built=1;
  assert(a5_permission(0,player,wave,permit));
  deployments=0;
  assert(a5_deploy(player+0x2100,1,point,deploy)==1 && !deployments && !*built);
  a5_player_enabled=true;
  assert(a5_enable_card((Addr)elite,0) && !elite[11]);
  s=a5_kit(player,123,(Addr)team,entry);
  assert(s && s->special && spot_ptr(player+0x11a8)==(Addr)elite && AT(unsigned,frame,0x60)==6);
  *built=1;
  equipment[0][1]=(Addr)assets[6];
  assert(a5_permission(0,player,wave,permit) && spot_ptr(player+0x11a8)==(Addr)normal);
  assert(!a5_deploy(player+0x2100,1,point,deploy) && deployments==1);
  assert(t5_elites[1][0].submitted && !t5_elites[1][0].spawned);
  AT(Addr,player,0x1d18)=(Addr)soldiers[1];
  Addr gear[256]={t5_host+0x2c69858},primary[86]={t5_host+0x2c6e6b8},first=(Addr)primary;
  float hp[10]={[8]=100};
  AT(Addr,soldiers[1],0x210)=(Addr)hp;
  AT(Addr,soldiers[1],0x8e0)=(Addr)gear;
  AT(Addr,gear,0x7c0)=(Addr)&first;
  AT(Addr,gear,0x7c8)=(Addr)(&first+1);
  AT(unsigned,t5_host,0x3494f10)=0x1df0;
  AT(Addr,player,0x1df8)=(Addr)(guns+1);
  AT(Addr,player,0x1e00)=(Addr)(guns+2);
  T5Roster view={0};
  unsigned total=t5_total[1];
  ULONGLONG now=GetTickCount64();
  t5_observe_elites(now,&view);
  assert(!t5_elites[1][0].spawned && t5_total[1]==total);
  primary[1]=(Addr)assets[6];
  t5_observe_elites(now+10,&view);
  assert(t5_elites[1][0].spawned && t5_total[1]==total+1);
  AT(Addr,player,0x1d18)=0;
  t5_observe_elites(now+20,&view);
  assert(t5_elites[1][0].deadline==now+20+25000);
  a5_player_enabled=false;
  AT(Addr,player,0x1d18)=(Addr)soldiers[1];
  AT(Addr,soldiers[1],0x210)=AT(Addr,soldiers[1],0x8e0)=0;
  AT(Addr,player,0x1df8)=AT(Addr,player,0x1e00)=0;
  AT(Addr,player,0x11a8)=AT(Addr,player,0x2740)=AT(Addr,player,0x2748)=0;
  memset(t5_elites,0,sizeof t5_elites);
  t5_loadout_ready=false;
  printf("v0.5 %s: damage, cavalry limit/drop/lag, names, vehicle, tripwire, final slot, reload, elite grant/spawn/cooldown passed\n",server?"server":"solo");
}
static void battle(void) {
  t5_host=(Addr)calloc(1,0x39c6400);
  repair_mod=(Addr)calloc(1,0x7d20000);
  assert(t5_host && repair_mod);
  alpha_ai=alpha_server=alpha5=true;
  a5_copy=copy_hit;
  a5_input=input;
  a5_rules_ready=a5_smoke_ready=a5_seats_ready=a5_team_ready=true;
  a5_read_action=read_action;
  a5_write_axis=write_axis;
  a5_write_button=write_button;
  a5_held=held;
  a5_position=position;
  t5_panel=&console;
  console.signature=0x354b534d;
  t5_features=T5_SIGHT|T5_HIT;
  t5_priority=T5_SEATS;
  a5_dismount=exit_seat;
  t5_enter=take_seat;
  AT(Addr,repair_mod,0x4efab8)=t5_host;
  AT(Addr,t5_host,0x39c62e0)=(Addr)game_context;
  AT(Addr,t5_host,0x39c62e8)=123;
  AT(Addr,game_context,0x68)=(Addr)old_manager;
  AT(Addr,old_manager,0x2c0)=(Addr)roster;
  AT(unsigned,old_manager,0x10)=3;
  for (unsigned i=0;i<3;i++) {
    roster[i]=(Addr)clients[i];
    AT(Addr,clients[i],0x38)=i==1 ? T5_BOT_BASE+1 : i+81;
    AT(unsigned,clients[i],0x1d08)=i;
    AT(unsigned,clients[i],0x1c34)=i ? 2 : 1;
    AT(Addr,clients[i],0x1d18)=(Addr)soldiers[i];
    soldiers[i][0]=t5_host+0x2c6c608;
    tables[i]=(Addr)chair[i];
  }
  AT(Addr,repair_mod,0x75bfb00)=roster[1];
  AT(unsigned,repair_mod,0x75b66dc)=1;
  WCHAR temp[MAX_PATH];
  assert(GetTempPathW(MAX_PATH,temp) && GetTempFileNameW(temp,L"ai5",0,t5_file));
  assert(WritePrivateProfileSectionW(L"OfflineAI",L"player_damage_dealt_percent=200\0player_damage_taken_percent=60\0AimErrorBoost=1\0",t5_file));
  assert(WritePrivateProfileStringW(L"Bots",L"AimErrorPercent",L"250",t5_file));
  frame_gpr[CX]=(Addr)old_manager; frame_xmm[1]=0.5f;
  RUN(a5_host_tick,a5_tick);
  assert(frame_branch && frame_gpr[DI]==(Addr)old_manager && frame_xmm[6]==0.5f);
  assert(t5_active() && t5_guests.count==2);
  simulate_hit(0,1,80);
  simulate_hit(1,0,24);
  simulate_hit(0,2,40);
  simulate_hit(1,1,40);
  assert(t5_hp[0].lowered==1 && t5_hp[1].lowered==1);
  Addr cmd=repair_mod+0x776f360;
  AT(Addr,repair_mod,0xddf460)=(Addr)bots;
  AT(unsigned,cmd,0x4d0)=1;
  AT(float,cmd,0x4f0)=1;
  frame_gpr[CX]=roster[1]; frame_gpr[DX]=cmd;
  RUN(p1_call,a5_submit);
  assert(submitted==1 && AT(float,cmd,0x4f0)==1);
  AT(BYTE,bots,0x70a)=1;
  trigger=1;
  a5_fire(roster[0],cmd);
  assert(!t5_aim_spread);
  a5_submit(roster[1],cmd);
  assert(submitted==2 && !trigger && !t5_aim_spread && a5_stopped[A5_FIRST]==1);
  assert(shot(a5_tracks[0].last+400)==1 && t5_aim_spread==1 && AT(float,cmd,0x4f0)!=1);
  assert(WritePrivateProfileStringW(L"OfflineAI",L"AimErrorBoost",L"0",t5_file));
  assert(WritePrivateProfileStringW(L"OfflineAI",L"player_damage_dealt_percent",L"150",t5_file));
  a5_settings(GetTickCount64()+1500);
  simulate_hit(0,1,60);
  a5_submit(roster[1],cmd);
  assert(!t5_aim_spread && t5_firing==1);
  host_rules(false);
  host_rules(true);
  team_rules();
  assert(DeleteFileW(t5_file));

  /* The hotkey mailbox cannot target an arbitrary remote player. */
  assert(!a5_shortcut(&console,8,console.tick+1));
  AT(Addr,hull,0x30)=(Addr)model;
  AT(Addr,model,0x1d8)=(Addr)"Gameplay/Vehicles/GER_Zeppelin_L30/GER_Zeppelin_L30";
  AT(Addr,hull,0x1c0)=(Addr)tables;
  AT(Addr,hull,0x1c8)=(Addr)(tables+3);
  AT(unsigned,hull,0x154)=1;
  AT(unsigned,repair_mod,0x7c25dd0)=1;
  CrewSnapshot *row=(CrewSnapshot *)(repair_mod+0x78f50c0);
  *row=(CrewSnapshot){.team=1,.count=3,.entity=(Addr)hull,.seats=(Addr)tables};
  DWORD now=1000;
  refresh(now);
  console.request=((LONG64)now<<32)|((LONG64)console.slots[0].ticket<<12)|13;
  t5_server_input((Addr)roster,3,now+1);
  key(8,1100);
  assert(chair[0][21]==roster[0]);
  key(2,1200);
  assert(chair[2][21]==roster[0] && !chair[0][21]);
  AT(unsigned,roster[1],0x1c34)=1;
  take_seat(roster[1],(Addr)hull,1);
  take_seat(roster[2],(Addr)hull,0);
  key(0,1300);
  assert(chair[0][21]==roster[2] && chair[2][21]==roster[0]);
  key(1,1400);
  assert(chair[1][21]==roster[0] && chair[2][21]==roster[1] && !t5_swap.vehicle);
  key(8,1500);
  assert(!t5_mounted(roster[0]) && !chair[1][21]);
  row->team=2;
  key(8,1600);
  assert(!t5_mounted(roster[0]));
  row->team=1;
  refresh(1700);
  assert(a5_shortcut(&console,8,1710));
  t5_server_input((Addr)roster,3,4510);
  assert(!t5_mounted(roster[0]));
  t5_server_reset();
  t5_panel=NULL;
  free((void *)repair_mod); free((void *)t5_host);
  puts("Alpha 5 offline host: damage 40->80 / 40->24, PvP=40, aim, reload, giant board/swap/exit and stale keys passed");
}

/* v0.5 constructs 186 host signatures, then checks the first 12 bytes
   of each function before creating the world. Read the initializer's
   immediate values from the sample without running upstream code. */
static void check_startup(const BYTE *msk,const BYTE *host) {
  BYTE table[186][32]={0};
  unsigned words=0,mismatches=0;
  assert(!memcmp(msk+0x21abbf,"\x83\xfb\x0c",3));
  /* The compiler interleaves label and padding stores. Recover only
     the four constant words in each row, by their table offsets. */
  for (DWORD pos=0x385f4;pos<0x3b410;pos++) {
    const BYTE *p=msk+pos;
    if (p[0]!=0xc7 || p[1]!=0x05) continue;
    DWORD disp;
    memcpy(&disp,p+2,4);
    DWORD offset=pos+10+disp-0x7d8d440;
    assert(offset<sizeof table && (offset%32==8 || offset%32==16 || offset%32==20 || offset%32==24));
    memcpy(table[offset/32]+offset%32,p+6,4);
    ++words;
    pos+=9;
  }
  assert(words==186*4);
  for (unsigned i=0;i<186;i++) {
    DWORD rva;
    memcpy(&rva,table[i]+8,4);
    if (memcmp(host+rva,table[i]+16,12)) {
      fprintf(stderr,"v0.5 startup mismatch at 0x%lx\n",rva);
      ++mismatches;
    }
  }
  if (mismatches) exit(1);
}

/* Inspect the real host as image data only. Never load MSK or execute
   game functions. Exercise the same entry point used by start_test5. */
static void mapped_host(const char *sample,const char *exe,const char *mode) {
  bool dedicated=!strncmp(mode,"server",6),disabled=strstr(mode,"off")!=NULL;
  BYTE *host=map_engine(exe);
  DWORD size=0x3b7000,old;
  BYTE *msk=VirtualAlloc(NULL,size,MEM_RESERVE|MEM_COMMIT,PAGE_READWRITE);
  FILE *input=fopen(sample,"rb");
  assert(input && msk && fread(msk,1,size,input)==size && !fclose(input));
  assert(VirtualProtect(msk,size,PAGE_READONLY,&old));
  check_startup(msk,host);
  alpha_ai=alpha5=true;
  alpha_server=dedicated;
  if (!strcmp(mode,"client")) {
    assert(alpha5_horse_report((Addr)host));
    assert(a5_player_start((Addr)host,true,false) && a5_player_enabled);
    assert(host[0x18bf85d]==0xe9 && host[0xd566d9]==0x0f);
    check_startup(msk,host);
    puts("v0.5 client: menu only, host unchanged, 186/186 startup checks passed");
    return;
  }
  WCHAR temp[MAX_PATH],config[MAX_PATH];
  assert(GetTempPathW(MAX_PATH,temp) && GetTempFileNameW(temp,L"ai5",0,config));
  assert(WritePrivateProfileSectionW(L"OfflineAI",L"EliteBots=1\0banned_gadgets=U_TripWireBomb\0smoke_sight=1\0"
      L"stationary_aa=0\0shotgun_reaction_ms=350\0player_damage_dealt_percent=175\0",config));
  if (!dedicated) assert(alpha5_horse_report((Addr)host));
  if (disabled) assert(WritePrivateProfileStringW(L"OfflineAI",L"ElitePlayers",L"0",config));
  assert(a5_host_start((Addr)msk,(Addr)host,config));
  assert(a5_player_enabled==!disabled && host[0x18bf85d]==(dedicated || disabled ? 0xe8 : 0xe9));
  if (dedicated) {
    assert(t5_panel && t5_panel->player_elites==!disabled);
    WCHAR pid[16];
    swprintf(pid,ARRAYSIZE(pid),L"%lu",GetCurrentProcessId());
    assert(SetEnvironmentVariableW(L"BF1BOT_ALPHA_LOCAL_PID",pid));
    alpha_phase=ALPHA_BOOT;
    assert(a5_local_controls()==!disabled);
    alpha_phase=ALPHA_SERVER;
    assert(SetEnvironmentVariableW(L"BF1BOT_ALPHA_LOCAL_PID",NULL));
  }
  assert(host[0xdc459c]==0x80 && host[0x1582614]==0x83);
  check_startup(msk,host);
  assert(repair_mod==(Addr)msk && t5_host==(Addr)host && t5_loadout_ready && a5_position);
  assert(t5_features==(T5_WAIT|T5_HIT|T5_SIGHT|T5_CLAIM|T5_SMOKE) && t5_priority&T5_NAMES);
  assert(elite_mask==63 && gadget_count==1 && t5_scale[0]==17500 && sight_reaction_ms==350);
  assert(claim_active && !claim_percent[CLAIM_AA] && (!dedicated || t5_panel));
  assert(a5_team_ready && (t5_priority&T5_TEAMS) && a5_smoke_ready && a5_read_action && a5_write_button && a5_write_axis);
  assert(WritePrivateProfileSectionW(L"OfflineAI",
    L"TeamPriority=0\0SeatPriority=0\0GlobalDriver=1\0FixedYield=1\0DriverDelay=270\0"
    L"bot_extra_seconds=7\0vehicle_spawn_grace_ms=4300\0SampleMovement=1\0observe_combat=1\0",config));
  for (unsigned i=1;i<CLAIM_KINDS;i++) {
    WCHAR number[8];
    swprintf(number,ARRAYSIZE(number),L"%u",i);
    assert(WritePrivateProfileStringW(L"OfflineAI",claim_types[i].key,number,config));
  }
  reload_rules();
  assert(!(t5_priority&(T5_SEATS|T5_TEAMS)) && !sight_smoke && !sight_reaction_ms && !(t5_features&T5_SMOKE));
  assert(t5_global_driver && t5_fixed_yield && t5_driver_delay==270 && t5_extra_ms==7000 && t5_grace==4300);
  assert(t5_reporting && t5_events && claim_active);
  for (unsigned i=1;i<CLAIM_KINDS;i++) assert(claim_percent[i]==i);
  assert(WritePrivateProfileSectionW(L"OfflineAI",L"TeamPriority=1\0SeatPriority=1\0smoke_sight=1\0shotgun_reaction_ms=640\0",config));
  reload_rules();
  assert((t5_priority&(T5_SEATS|T5_TEAMS))==(T5_SEATS|T5_TEAMS) && sight_smoke && sight_reaction_ms==640);
  assert(!claim_active && !t5_global_driver && !t5_fixed_yield && !t5_events && !t5_reporting && !t5_extra_ms && !t5_grace);
  assert(DeleteFileW(config));
  DWORD sites[]={0xd566d9,0x1585694,0x15859f1,0xd56991,0xd561dd,0xd916e1,0x1590dbc,0xd46253,0xd48d81,
                 0x14f99ea,0x14f9bb9,0x14f9f11,0x158073f,0xd2e4d9};
  for (unsigned i=0;i<ARRAYSIZE(sites);i++) assert(host[sites[i]]==0xe9);
  MEMORY_BASIC_INFORMATION page;
  assert(VirtualQuery(msk+0xe52ad,&page,sizeof page) && page.Protect==PAGE_READONLY);
  printf("v0.5 %s: 186/186 startup checks, read-only sample and all %u host sites passed\n",
         mode,(unsigned)ARRAYSIZE(sites));
}

int main(int argc,char **argv) {
  if (argc==4) {
    mapped_host(argv[1],argv[2],argv[3]);
    return 0;
  }
  player_cards();
  horse_reports();
  frame_gpr[BP]=(Addr)(stack+32);
  frame_gpr[R13]=42;
  frame_gpr[R14]=(Addr)rows;
  frame_locals[0x50/8]=9;
  frame_locals[0x60/8]=2;
  RUN(a5_kit,choose);
  assert(frame_branch && frame_gpr[BX]==6 && frame_gpr[R12]==1);

  frame_locals[0x58/8]=3ull<<32;
  frame_locals[0x80/8]=(Addr)rows;
  frame_gpr[R15]=5;
  RUN(a5_pool,filter);
  assert(!frame_branch && frame_gpr[DI]==1 && frame_gpr[SI]==(Addr)(rows+1));

  stack[32-0x50/8]=3;
  frame_gpr[SI]=(Addr)rows;
  frame_gpr[R12]=101;
  frame_gpr[R14]=103;
  RUN(a5_result,confirm);
  assert(frame_branch && frame_gpr[R15]==1);

  frame_gpr[AX]=35;
  frame_gpr[CX]=17;
  frame_gpr[R15]=42;
  frame_locals[0x30/8]=9;
  RUN(a5_infantry,infantry);
  assert(!frame_branch && frame_gpr[R14]==103);

  frame_locals[0x58/8]=(2ull<<32)+9;
  frame_gpr[AX]=3;
  RUN(a5_interest,interest);
  assert(frame_branch);
  float weight=4;
  RUN(a5_weight,&weight);
  assert(frame_xmm[1]==4);

  stack[32-0x78/8]=9;
  frame_gpr[SI]=17;
  float pitch=1.25f;
  memcpy((BYTE *)(stack+32)-0x3c,&pitch,4);
  RUN(a5_bl9,axes);
  assert(*((BYTE *)(stack+32)-0x6b)==1);
  unsigned pause=1,ticks=1;
  Addr host=11;
  stack[32-0x80/8]=(1ull<<32)+1;
  frame_gpr[BX]=1;
  run(R2_VENEER(a5_aa),(Addr)&pause,(Addr)&ticks,(Addr)&host,(Addr)frame_yes);
  assert(frame_gpr[BX]==0 && frame_gpr[AX]==host && calls==6);
  battle();
  host_frames();
  return 0;
}
