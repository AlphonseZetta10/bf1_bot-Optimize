/* Fake offline server. No game or add-on code is executed. */
static Addr people[3][1024],vehicle[64],chairs[3][32],slots[3],seats[3];
static unsigned refused,leave_count,squad_id,deny_local;
static unsigned squad_of(Addr p) { assert(p==slots[0]); return squad_id; }
static BYTE set_squad(Addr service,Addr p,unsigned id,unsigned flag) {
  assert(service==t5_host+0x3a06cf0 && p==slots[0] && !flag);
  squad_id=id;
  return 1;
}
static float fixture_float(const BYTE *data,unsigned offset) {
  float v;
  memcpy(&v,data+offset,sizeof v);
  return v;
}
static void transfer(Addr p,unsigned team) { if (!deny_local || p!=slots[0]) *(unsigned *)(p+0x1c34)=team; }
static BYTE change(Addr service,Addr p,unsigned team,BYTE flag,BYTE notify) {
  assert(service==t5_host+0x3a06cf0 && flag==1 && notify==!alpha5);
  if (refused) return 0;
  transfer(p,team);
  return 1;
}
static BYTE enter(Addr p,Addr v,unsigned n) {
  if (chairs[n][0xa8/8]) return 0;
  if (spot_ptr(p+0x1d38)) chairs[spot_int(p+0x1d30)][0xa8/8]=0;
  *(Addr *)(p+0x1d38)=v;
  *(unsigned *)(p+0x1d30)=n;
  chairs[n][0xa8/8]=p;
  return 1;
}
static void leave(unsigned i,unsigned action) {
  assert(i==0 && action==0x5bdca916);
  ++leave_count;
}

static BYTE can_spawn(Addr permit,Addr p) { (void)p; return permit!=0; }
static unsigned submissions;
static unsigned submit_point(Addr result,BYTE infantry) {
  assert(infantry==1);
  ++submissions;
  return (unsigned)result;
}
typedef struct {
  Addr rows,result;
  unsigned ordinary,selected;
  bool reject;
} KitFixture;
static void restore_role(Addr player,Addr role) {
  assert(spot_int(spot_ptr(player+0x11a8)+0x58)!=0 && spot_int(role+0x58)==0);
  *(Addr *)(player+0x11a8)=role;
}
/* MSK only accepts a field kit while it is the current kit. The infantry
   point, conversely, must see the normal role when the request is made. */
static BYTE build_fixture(Addr player,unsigned bot,Addr context) {
  KitFixture *f=(KitFixture *)context;
  unsigned chosen=t5_choose(player,bot,f->rows,f->ordinary);
  *(unsigned *)(repair_mod+MSK_SITE(0x78db5a0,0x78f0db0,0x78d29e0)+4*bot)=chosen&255;
  if (chosen<4) return 1;
  ++f->selected;
  Addr kit=spot_ptr(f->rows+8*(chosen&255));
  if ((chosen>>8)==1) *(Addr *)(player+0x11a8)=kit;
  if (spot_ptr(player+0x11a8)!=kit || f->reject) return 0;
  return t5_confirm(player,bot,f->result,f->result+0x60);
}
static unsigned submit_fixture(Addr player,BYTE infantry) {
  return submit_point(spot_int(spot_ptr(player+0x11a8)+0x58)!=0 ? 5 : 0,infantry);
}
static void deploy_elite(Addr player,WCHAR *config) {
  assert(WritePrivateProfileSectionW(L"OfflineAI",
    L"EliteBots=1\0EliteMask=1\0ElitePerTeam=1\0EliteCooldown=80\0",config));
  t5_modified.dwLowDateTime^=1;
  t5_next_read=0;
  ULONGLONG now=GetTickCount64();
  BYTE *built=(BYTE *)(repair_mod+MSK_SITE(0x7b291a0,0x7b7c7f0,0x7d021e0));
  unsigned *cls=(unsigned *)(repair_mod+MSK_SITE(0x78db5a0,0x78f0db0,0x78d29e0));
  Addr visual=42, items[]={UINT64_C(1)<<32,visual},slot[5]={[4]=(Addr)(items+1)};
  Addr list[]={UINT64_C(1)<<32,(Addr)slot},group[3]={[2]=(Addr)(list+1)};
  Addr kit[12]={[2]=(Addr)"Gameplay/Kits/UKSentry_Operation2_Kaiserschlacht",[6]=(Addr)group},role[12]={0};
  Addr teams[13]={[0]=UINT64_C(12)<<32,[7]=(Addr)kit},rows=(Addr)(teams+1);
  Addr asset[26]={[2]=(Addr)elite_primary_paths[0]},result[12]={[1]=(Addr)asset};
  KitFixture f={.rows=rows,.result=(Addr)result,.ordinary=1};
  t5_set_role=restore_role;
  Addr body[300]={0},component[256]={0},primary[86]={0},first=(Addr)primary;
  float hp[10]={[8]=100};
  body[0x210/8]=(Addr)hp;
  body[0x8e0/8]=(Addr)component;
  component[0]=t5_host+0x2c69858;
  component[0x7c0/8]=(Addr)&first;
  component[0x7c8/8]=(Addr)(&first+1);
  primary[0]=t5_host+0x2c6e6b8;
  *(unsigned *)(t5_host+0x3494f10)=0x1df0;
  *(Addr *)(player+0x1df8)=(Addr)&visual;
  *(Addr *)(player+0x1e00)=(Addr)(&visual+1);
  T5Elite *seat=&t5_elites[1][0];
  *cls=t5_choose(player,0,rows,1);
  *built=1;
  assert(*cls==1 && !seat->player && !t5_permission(0,player,can_spawn) && *built);
  assert(!strcmp(t5_mode,"Breakthrough0"));
  /* Waiting for a sector or a wave, with no bound point, costs no seats. */
  for (unsigned i=0;i<120;i++) assert(t5_permission(1,player,can_spawn) && *built && !seat->player);
  assert(t5_infantry(9,t5_human,0,submit_point)==9 && !seat->player);
  assert(t5_infantry(0,player,0,submit_point)==T5_REBUILD && !*built && seat->player==player);
  assert(submissions==1);
  assert(t5_requested[1] && !t5_requested[0]);
  /* Two free seats on the same side must not produce two builds this tick. */
  elite_limit=7;
  t5_plan[1].player=(Addr)people[2];
  t5_plan[1].cls=cls[1]=1;
  built[1]=1;
  assert(!t5_rebuild((Addr)people[2],1,1,now,true) && built[1]);
  assert(t5_rebuild((Addr)people[2],1,0,now,true) && !built[1]);
  t5_elites[0][0]=(T5Elite){0};
  elite_limit=1;
  kit[0x58/8]=1;
  *(Addr *)(player+0x11a8)=(Addr)role;
  teams[2]=(Addr)role;
  assert(t5_build_kit(player,0,(Addr)&f,build_fixture));
  assert(*cls==6 && seat->kit==(Addr)kit && seat->primary==(Addr)asset && !t5_building);
  Addr other[12]={[2]=(Addr)"Gameplay/Kits/UKAntiTank",[6]=(Addr)group};
  teams[8]=(Addr)other;
  elite_mask|=1u<<ELITE_KIND_ANTITANK;
  assert(t5_build_kit(player,0,(Addr)&f,build_fixture) && seat->kit==(Addr)kit);
  elite_mask=1;
  assert(spot_ptr(player+0x11a8)==(Addr)role && f.selected==2);
  assert(!log_batch);
  if (alpha_ai) {
    assert(t5_build_log.used && strstr(t5_build_log.text,"stage=selected") &&
           strstr(t5_build_log.text,"stage=primary_verified") && strstr(t5_build_log.text,"stage=role_restored"));
  }
  *built=1;
  assert(t5_permission(1,player,can_spawn) && !seat->spawned && *built);
  assert(t5_infantry(player,player,0,submit_fixture)==0 && seat->submitted && !seat->spawned && submissions==2);
  *(Addr *)(player+0x1d18)=(Addr)body;
  T5Roster view={.n=1,.bots={{.player=player,.body=(Addr)body,.team=2}}};
  t5_observe_elites(now+400,&view);
  assert(!t5_build_log.used && !log_batch);
  assert(!seat->spawned && !t5_total[1]); /* Mere kit and appearance do not count. */
  primary[3]=(Addr)asset;
  t5_observe_elites(now+800,&view);
  t5_observe_elites(now+1200,&view);
  assert(seat->spawned && t5_total[1]==1);
  *(Addr *)(player+0x1d18)=0;
  view.bots[0].body=0;
  t5_observe_elites(now+1600,&view);
  assert(!seat->player && seat->deadline==now+81600);
  assert(!t5_permission(1,player,can_spawn) && !*built);
  *built=1;
  assert(t5_permission(1,player,can_spawn) && *built); /* Only one cleanup. */
  *cls=t5_choose(player,0,rows,1);
  *built=1;
  assert(*cls==1 && !t5_rebuild(player,0,1,now+81599,true));
  assert(t5_rebuild(player,0,1,now+81600,true));
  assert(t5_build_kit(player,0,(Addr)&f,build_fixture) && *cls==6);
  *built=1;
  t5_observe_elites(now+111600,&view);
  assert(!seat->player && !seat->deadline && t5_total[1]==1 && !*built);
  *cls=t5_choose(player,0,rows,1);
  assert(*cls==1);
  *built=1;
  /* A new approval, however late, cannot recycle a failed deployment. */
  for (unsigned i=0;i<223;i++) {
    t5_observe_elites(now+130000+i*1000,&view);
    assert(!t5_rebuild(player,0,1,now+130000+i*1000,true) && *built && !seat->player);
  }
  *(Addr *)(player+0x1d18)=(Addr)body;
  view.n=0; /* Deployment before this identity appears in the next roster. */
  t5_observe_elites(now+354000,&view);
  *(Addr *)(player+0x1d18)=0;
  assert(t5_rebuild(player,0,1,now+355000,true));
  asset[2]=(Addr)"Gameplay/Ordinary";
  assert(!t5_build_kit(player,0,(Addr)&f,build_fixture) && !seat->player && !seat->deadline);
  assert(spot_ptr(player+0x11a8)==(Addr)role);
  assert(t5_choose(player,0,rows,2)==2);
  *built=1;
  *cls=2;
  assert(!t5_rebuild(player,0,1,now+356000,true) && *built);
  /* A missing team kit at a sector transition cannot disable the whole team. */
  *(Addr *)(player+0x1d18)=(Addr)body;
  t5_observe_elites(now+356400,&view);
  *(Addr *)(player+0x1d18)=0;
  assert(t5_infantry(0,player,0,submit_point)==T5_REBUILD);
  teams[7]=0;
  assert(t5_choose(player,0,rows,2)==2 && !seat->player && t5_kit_retry[1]);
  *built=1;
  *(Addr *)(player+0x1d18)=(Addr)body;
  t5_observe_elites(now+356800,&view);
  *(Addr *)(player+0x1d18)=0;
  teams[7]=(Addr)kit;
  assert(!t5_rebuild(player,0,1,t5_kit_retry[1]-1,true));
  assert(t5_rebuild(player,0,1,t5_kit_retry[1],true));
  asset[2]=(Addr)elite_primary_paths[0];
  assert(t5_build_kit(player,0,(Addr)&f,build_fixture) && *cls==6);
  *built=1;
  assert(t5_infantry(5,player,0,submit_point)==5 && submissions==3);
  assert(!seat->player && !seat->deadline && !*built && t5_total[1]==1);
  assert(t5_choose(player,0,rows,2)==2);
  *cls=2;
  *built=1;
  assert(t5_infantry(0,player,0,submit_point)==0 && submissions==4 && !seat->player);
  /* Reproduce the pre-confirmation failure seen in V0.7.7. A retry builds
     ordinary infantry immediately, even when the same bot keeps trying. */
  strcpy((char *)(repair_mod+MSK_SITE(0x74c9c00,0x75ebc08,0x75c13c0)),"Conquest0");
  assert(!t5_live_operations());
  *(Addr *)(player+0x1d18)=(Addr)body;
  t5_observe_elites(now+363000,&view);
  *(Addr *)(player+0x1d18)=0;
  assert(t5_rebuild(player,0,1,now+364000,true));
  unsigned before=f.selected;
  f.reject=true;
  assert(!t5_build_kit(player,0,(Addr)&f,build_fixture));
  assert(!seat->player && !seat->deadline && spot_ptr(player+0x11a8)==(Addr)role);
  assert(t5_build_kit(player,0,(Addr)&f,build_fixture) && *cls==1);
  *built=1;
  for (unsigned i=0;i<300;i++)
    assert(!t5_rebuild(player,0,1,now+364100+i*100,true));
  assert(f.selected==before+1 && !t5_building);
  *(Addr *)(player+0x1d18)=(Addr)body;
  t5_observe_elites(now+395000,&view);
  *(Addr *)(player+0x1d18)=0;
  assert(t5_rebuild(player,0,1,now+396000,true));
  teams[2]=0; /* No longer this team's role. */
  assert(t5_build_kit(player,0,(Addr)&f,build_fixture) && *cls==1 && !seat->player);
  assert(f.selected==before+1 && spot_ptr(player+0x11a8)==(Addr)role);
  *(Addr *)(player+0x11a8)=0;
  puts("test5: full MSK kit, post-validation role, rejected build, 300 retries and team-row ownership passed");
  puts("test5: Operations wave, bound infantry point, role, live elite, timeout, sector retry, rejection and cooldown passed");
}

static void cavalry_fixture(Addr player,Addr first,WCHAR *config) {
  static Addr soldiers[63][1024];
  Addr horse[72]={0},horse2[72]={0},data[64]={0},tank[72]={0},tankdata[64]={0};
  Addr hp=t5_host+0x2cd8758;
  horse[6]=(Addr)data;
  data[0x1d8/8]=(Addr)"Gameplay/Vehicles/Horse/Horse";
  horse2[0x210/8]=(Addr)&hp;
  tank[6]=(Addr)tankdata;
  tankdata[0x1d8/8]=(Addr)"Gameplay/Vehicles/GER_A7V/GER_A7V";
  *(Addr *)(player+0x1d38)=(Addr)horse;
  Addr body=spot_ptr(player+0x1d18);
  Addr *owners=(Addr *)(repair_mod+(alpha5 ? 0x75bfb00 : 0x75e3df0));
  *(unsigned *)(repair_mod+(alpha5 ? 0x75b66dc : 0x74af338))=63;
  for (unsigned i=0;i<63;i++) {
    Addr p=owners[i]=(Addr)soldiers[i];
    *(Addr *)(p+0x38)=T5_BOT_BASE+1+i;
    *(Addr *)(p+0x1d18)=400+i;
    transfer(p,2);
  }
  assert(t5_cav.limit==3 && t5_cav.horse_pct==65 && t5_cav.lag==160);
  T5Candidate row={player,body,{0,0,20}};
  BYTE state[0x710]={0};
  memcpy(state+0x4d8,&player,8);
  memcpy(state+0x4e0,&body,8);
  unsigned accepted=0;
  for (unsigned i=0;i<63;i++) accepted+=t5_engage(&row,i);
  assert(accepted==3 && t5_cav.peak==3 && t5_cav.redirected==60);
  T5Command base={.movement={1,2},.fire=1},cmd=base;
  t5_fire(&cmd,3,state,20);
  assert(!cmd.fire && t5_cav.blocked==1 && cmd.movement[1]==2);
  *(Addr *)(player+0x1d38)=(Addr)tank;
  assert(t5_engage(&row,3));
  cmd=base;
  t5_fire(&cmd,3,state,20);
  assert(cmd.fire && !cmd.pitch && !cmd.yaw);
  *(Addr *)(player+0x1d38)=0;
  assert(t5_engage(&row,3));
  *(Addr *)(player+0x1d38)=(Addr)horse2;
  assert(t5_engage(&row,3)); /* Remount does not inherit the first horse's list. */
  assert(WritePrivateProfileSectionW(L"OfflineAI",L"CavalryFocusLimit=1\0HorseAimPercent=100\0CavalryLagMs=160\0",config));
  t5_read_cavalry(config);
  assert(t5_cav.limit==1 && t5_cav.horse_pct==100 && !t5_cav.peak);
  assert(t5_cavalry(player,body,0,&row.pos,NULL,0,2000));
  row.pos.x=1;
  assert(!t5_cavalry(player,body,1,&row.pos,NULL,0,2100));
  cmd=base;
  assert(t5_cavalry(player,body,0,NULL,&cmd,20,2100));
  assert(cmd.pitch<-.05f && cmd.pitch>-.06f && cmd.yaw>.07f && cmd.yaw<.09f);
  assert(t5_cav.fire==1 && t5_cav.lowered==1 && t5_cav.delayed==1);
  assert(t5_cavalry(player,body,1,&row.pos,NULL,0,2900)); /* Expired. */
  assert(!t5_cavalry(player,body,0,&row.pos,NULL,0,2901));
  assert(t5_cavalry(player,body+1,0,&row.pos,NULL,0,2901));
  *(Addr *)(owners[0]+0x1d38)=(Addr)tank;
  assert(t5_cavalry(player,body,0,&row.pos,NULL,0,2901)); /* Vehicle gunner. */
  *(Addr *)(owners[0]+0x1d38)=0;
  transfer(owners[0],1);
  assert(t5_cavalry(player,body,0,&row.pos,NULL,0,2901)); /* Friendly. */
  transfer(owners[0],2);
  assert(WritePrivateProfileSectionW(L"OfflineAI",L"CavalryFocusLimit=0\0HorseAimPercent=0\0CavalryLagMs=0\0",config));
  t5_read_cavalry(config);
  cmd=base;
  for (unsigned i=0;i<63;i++) {
    assert(t5_engage(&row,i));
    t5_fire(&cmd,i,state,20);
    assert(!memcmp(&cmd,&base,sizeof base));
  }
  t5_reset_cavalry();
  *(Addr *)(player+0x1d38)=0;
  owners[0]=first;
  *(unsigned *)(repair_mod+(alpha5 ? 0x75b66dc : 0x74af338))=1;
  puts("Alpha solo: 63 candidates -> 3 pursuers, rider lag, horse aim, stale fire, remount, tank and all-off passed");
}

static void full_match(Addr manager,Addr p,Addr q) {
  static Addr rest[62][1024];
  Addr roster[64]={p,q};
  unsigned *mirror=(unsigned *)(repair_mod+MSK_SITE(0x74bfc20,0x75d3bc0,0x75bd2d0));
  *(unsigned *)(repair_mod+MSK_SITE(0x749b910,0x74af338,0x75b66dc))=63;
  *(Addr *)(manager+0x2c0)=(Addr)roster;
  *(unsigned *)(manager+0x10)=64;
  for (unsigned i=2;i<64;i++) {
    Addr other=roster[i]=(Addr)rest[i-2];
    *(Addr *)(repair_mod+MSK_SITE(0x74c0840,0x75e3df0,0x75bfb00)+8*(i-1))=other;
    *(unsigned *)(other+0x1d08)=i;
    *(Addr *)(other+0x38)=T5_BOT_BASE+i;
    mirror[i-1]=1+(i&1);
    transfer(other,mirror[i-1]);
  }
  refused=1;
  for (unsigned i=0;i<2;i++) {
    squad_id=3;
    assert(t5_team(t5_host+0x3a06cf0,p,2-i,1,1));
    T5Match m={0};
    assert(t5_match((Addr)roster,64,0,&m) && m.members[1]==32 && m.members[2]==32);
    assert(spot_int(p+0x1c34)==2-i && !squad_id);
    for (unsigned j=1;j<64;j++) assert(spot_int(roster[j]+0x1c34)==mirror[j-1]);
    t5_check_team((Addr)roster,64,t5_pending_team.due);
  }
  *(unsigned *)(repair_mod+MSK_SITE(0x749b910,0x74af338,0x75b66dc))=1;
  *(Addr *)(manager+0x2c0)=(Addr)slots;
  *(unsigned *)(manager+0x10)=3;
  puts("test5: 32 vs 32, 63 bots, rejected native requests, both directions and roster mirrors passed");
}

static void priority(BYTE *image,BYTE *original,WCHAR *config,bool sample) {
  memcpy(image,original,SAMPLE_SIZE);
  if (!sample) for (unsigned i=0;i<ARRAYSIZE(t5_play_hooks);i++) {
    GameplayHook *h=t5_play_hooks+i;
    memcpy(image+h->rva,h->expect,h->len);
  }
  image[MSK_SITE(0x9de2c,0x9de9c,0xd72dc)]^=1;
  assert(!test5_priority_start((Addr)image,config));
  assert(image[MSK_SITE(0xaeb58,0xaf038,0xe9485)]==0xe8 && image[MSK_SITE(0xaf696,0xafb76,0xe9e63)]==0xe8);
  image[MSK_SITE(0x9de2c,0x9de9c,0xd72dc)]^=1;
  assert(test5_priority_start((Addr)image,config));
  assert(image[MSK_SITE(0xaeb58,0xaf038,0xe9485)]==0xe9 && image[MSK_SITE(0x9de2c,0x9de9c,0xd72dc)]==0xe9 && image[MSK_SITE(0xaf696,0xafb76,0xe9e63)]==0xe9);
  char a[24],b[24];
  t5_name(a,sizeof a,"BF1Bot_%02u",1);
  t5_name(b,sizeof b,"BF1Bot_%02u",2);
  assert(*a && *b && strcmp(a,b));
  repair_mod=(Addr)VirtualAlloc(NULL,0x7d20000,MEM_COMMIT|MEM_RESERVE,PAGE_READWRITE);
  assert(repair_mod);
  t5_host=repair_mod;
  t5_enter=enter;
  t5_leave=leave;
  t5_assign=transfer;
  t5_change=change;
  t5_squad=squad_of;
  t5_set_squad=set_squad;
  Addr p=(Addr)people[0],q=(Addr)people[1],v=(Addr)vehicle,manager=repair_mod+0x1000;
  *(Addr *)(repair_mod+0x39c62e0)=repair_mod;
  *(Addr *)(repair_mod+0x68)=manager;
  *(Addr *)(manager+0x2c0)=(Addr)slots;
  *(unsigned *)(manager+0x10)=3;
  *(Addr *)(repair_mod+MSK_SITE(0x74c1038,0x7a52d98,0x7c196d8))=77;
  *(unsigned *)(repair_mod+MSK_SITE(0x749b910,0x74af338,0x75b66dc))=1;
  *(Addr *)(repair_mod+MSK_SITE(0x74c0840,0x75e3df0,0x75bfb00))=q;
  unsigned *mirror=(unsigned *)(repair_mod+MSK_SITE(0x74bfc20,0x75d3bc0,0x75bd2d0));
  *mirror=2;
  for (unsigned i=0;i<3;i++) {
    seats[i]=(Addr)chairs[i];
    slots[i]=(Addr)people[i];
    *(unsigned *)(slots[i]+0x1d08)=i;
    *(Addr *)(slots[i]+0x38)=i==1 ? T5_BOT_BASE+1 : 77+i;
    transfer(slots[i],i ? 2 : 1);
  }
  T5Match m={0};
  assert(!t5_match((Addr)slots,3,2,&m));
  slots[2]=0;
  m=(T5Match){0};
  assert(t5_match((Addr)slots,3,2,&m) && m.local==p && m.candidate==q);
  CrewSnapshot verdun={.model="Xpack1/Gameplay/Vehicles/GBR_BL9/GBR_BL9"};
  SpotVec axis={.z=1};
  t5_bl9(&verdun,1,&axis,0.88f);
  t5_bl9(&verdun,0,&axis,0.88f);
  assert(spot_int(repair_mod+MSK_SITE(0x74f5c10,0x764c520,0x776f360)+0x4d0)==1 && spot_int(repair_mod+MSK_SITE(0x74f5c10,0x764c520,0x776f360)+0x14d0)==0);
  assert(fixture_float((BYTE *)repair_mod,MSK_SITE(0x74f5c10,0x764c520,0x776f360)+0x4f4)==0.88f);
  strcpy((char *)(repair_mod+MSK_SITE(0x74c9c00,0x75ebc08,0x75c13c0)),"Conquest0");
  assert(!t5_live_operations());
  strcpy((char *)(repair_mod+MSK_SITE(0x74c9c00,0x75ebc08,0x75c13c0)),"Breakthrough0");
  assert(t5_live_operations());
  t5_human=p;
  assert(t5_reaction(p,8,0.19f) && !t5_reaction(q,6,0.19f) && !t5_reaction(p,9,0.1f) && !t5_reaction(p,5,0.21f));
  BYTE row[0x48]={0};
  SpotVec start={.x=-15},end={.x=15};
  t5_smoke_cloud(row,2);
  assert(!sight_live_until);
  t5_smoke_cloud(row,5);
  assert(sight_obscured(start,end,GetTickCount64()+1300) && !sight_obscured(start,end,GetTickCount64()+19000));
  assert(t5_grace_active(1,100,5099) && !t5_grace_active(1,100,5100) && !t5_grace_active(2,100,101));
  T5Sample *sample0=t5_samples;
  t5_track_body(sample0,q,2,0);
  assert(t5_deploy_ready(sample0,q,2,100));
  *(Addr *)(q+0x1d18)=200;
  *(Addr *)(p+0x1d18)=201;
  t5_track_body(sample0,q,2,200);
  BYTE hit[0xd0]={0},temp[0xd0]={0};
  float amount=40;
  memcpy(hit+0x88,&amount,4);
  assert(t5_damage(hit,temp,p,200)==temp && fixture_float(temp,0x88)==60 && fixture_float(hit,0x88)==40);
  assert(t5_damage(hit,temp,q,201)==temp && fixture_float(temp,0x88)==20);
  assert(t5_damage(hit,temp,p,201)==temp && fixture_float(temp,0x88)==20);
  assert(t5_damage(hit,temp,q,200)==temp && fixture_float(temp,0x88)==30);
  assert(t5_damage(hit,temp,q,202)==hit && t5_counts[0]==1 && t5_counts[1]==2 && t5_counts[2]==1);
  if (alpha5) {
    alpha_server=true;
    t5_human=0;
    Addr *identity=(Addr *)(repair_mod+0x7c196d8),other=(Addr)people[2];
    *identity=0;
    T5Panel panel={0};
    t5_panel=&panel;
    slots[0]=0;
    T5Roster view={0};
    m=(T5Match){0};
    assert(t5_scan((Addr)slots,3,0,&m,&view) && !view.guests.count && view.bots[0].player==q);
    t5_server_roster(&view.guests,500);
    assert(t5_active() && !t5_human && !t5_human_team(1));
    assert(t5_damage(hit,temp,q,200)==temp && fixture_float(temp,0x88)==30);
    slots[0]=p; slots[2]=other;
    *(Addr *)(other+0x1d18)=202;
    view=(T5Roster){0};
    m=(T5Match){0};
    assert(t5_scan((Addr)slots,3,0,&m,&view) && view.guests.count==2 && !m.local);
    t5_server_roster(&view.guests,1000);
    assert(t5_human_team(1) && t5_human_team(2) && !t5_is_human(q,0));
    assert(t5_reaction(other,6,0.1f) && t5_grace_active(2,100,101));
    assert(t5_damage(hit,temp,p,200)==temp && fixture_float(temp,0x88)==60);
    assert(t5_damage(hit,temp,other,200)==temp && fixture_float(temp,0x88)==60);
    assert(t5_damage(hit,temp,q,202)==temp && fixture_float(temp,0x88)==20);
    assert(t5_damage(hit,temp,p,202)==hit && t5_damage(hit,temp,other,201)==hit);
    assert(t5_damage(hit,temp,0,202)==hit);
    *(Addr *)(other+0x1d18)=0;
    view=(T5Roster){0}; m=(T5Match){0};
    assert(t5_scan((Addr)slots,3,0,&m,&view));
    t5_server_roster(&view.guests,1500);
    LONG64 request=((LONG64)1500<<32)|((LONG64)panel.slots[2].ticket<<12)|0x21;
    panel.request=request;
    t5_server_input((Addr)slots,3,4500);
    assert(!panel.request && spot_int(other+0x1c34)==2);
    panel.request=request;
    t5_server_input((Addr)slots,3,1600);
    assert(!panel.request && spot_int(other+0x1c34)==1 && spot_int(p+0x1c34)==1);
    transfer(other,2);
    slots[2]=0;
    assert(!t5_is_human(other,0) && t5_damage(hit,temp,other,200)==hit);
    slots[2]=other;
    *(Addr *)(other+0x38)=T5_BOT_BASE+2;
    view=(T5Roster){0}; m=(T5Match){0};
    assert(!t5_scan((Addr)slots,3,0,&m,&view));
    *(Addr *)(other+0x38)=79;
    slots[2]=0;
    t5_server_reset();
    assert(!t5_active() && !panel.tick && !panel.slots[0].ticket);
    t5_panel=NULL;
    *identity=77;
    alpha_server=false;
    t5_human=p;
    puts("v0.5 dedicated: bots only, two humans, PvP isolation, team request, expiry, disconnect and reset passed");
  }
  if (alpha_ai) {
    t5_events=false; /* Same fast path as a normal solo run. */
    assert(WritePrivateProfileStringW(L"Bots",L"AimErrorPercent",L"180",config));
    assert(WritePrivateProfileSectionW(L"OfflineAI",L"player_damage_dealt_percent=200\0AimErrorBoost=1\0",config));
    t5_modified.dwLowDateTime^=1;
    t5_next_read=0;
    t5_refresh(GetTickCount64());
    assert(t5_damage(hit,temp,p,200)==temp && fixture_float(temp,0x88)==80);
    assert(t5_damage(hit,temp,q,200)==hit && t5_damage(hit,temp,q,201)==hit);
    assert(t5_damage(hit,temp,p,201)==hit && fixture_float(hit,0x88)==40);
    *(Addr *)(q+0x1d18)=203; /* New life between two roster observations. */
    assert(t5_damage(hit,temp,p,200)==hit && t5_unknown==1);
    assert(t5_damage(hit,temp,p,203)==temp && fixture_float(temp,0x88)==80);
    assert(t5_scaled[0]==2 && !t5_scaled[1] && !t5_scaled[2]);
    memcpy(temp,hit,sizeof temp);
    assert(t5_damage(temp,temp,p,203)==temp && fixture_float(temp,0x88)==80);
    /* A call on a different stack, an unconfirmed body or a heal must
       never be paired as positive soldier damage. */
    t5_damage_result(hit,100,60);
    assert(!t5_hp[0].observed);
    t5_damage_result(temp,100,20);
    t5_damage_result(temp,100,60);
    assert(t5_hp[0].observed==1 && t5_hp[0].lowered==1 && t5_hp[0].raw==40 &&
           t5_hp[0].scaled==80 && t5_hp[0].before==100 && t5_hp[0].after==20);
    assert(t5_damage(hit,temp,p,204)==hit);
    assert(t5_damage(hit,temp,p,203)==temp);
    t5_damage_result(temp,100,100);
    assert(t5_hp[0].observed==2 && t5_hp[0].lowered==1);
    assert(WritePrivateProfileStringW(L"OfflineAI",L"player_damage_taken_percent",L"60",config));
    t5_read_combat(config);
    assert(t5_damage(hit,temp,p,203)==temp && fixture_float(temp,0x88)==80);
    t5_damage_result(temp,100,20);
    assert(t5_damage(hit,temp,q,201)==temp && fabsf(fixture_float(temp,0x88)-24)<1e-5);
    t5_damage_result(temp,100,76);
    assert(t5_damage(hit,temp,p,201)==temp && fabsf(fixture_float(temp,0x88)-24)<1e-5);
    t5_damage_result(temp,76,52);
    assert(t5_hp[0].after==20 && t5_hp[1].observed==1 && t5_hp[1].lowered==1 &&
           fabsf(t5_hp[1].scaled-24)<1e-5 && t5_hp[1].after==76);
    assert(t5_damage(hit,temp,q,203)==hit);
    memset(hit+0x88,0,4);
    assert(t5_damage(hit,temp,p,203)==hit && t5_no_amount==1);
    memcpy(hit+0x88,&amount,4);
    SightAim aim={0.0018f,-0.0009f,0};
    *(float *)(repair_mod+(alpha5 ? 0x3cec54 : 0x346558))=1.8f;
    t5_aim(&aim,NULL,0,NULL);
    assert(aim.yaw==0.0018f && aim.pitch==-0.0009f && !aim.ready && !t5_aim_ready);
    aim.ready=1;
    t5_adjust_error(&aim,1.8f);
    assert(aim.yaw==0.0018f && aim.pitch==-0.0009f && t5_aim_ready==1 && !t5_aim_spread);
    T5Command base={.movement={1,2},.yaw=3,.pitch=0,.fire=0};
    t5_spread_command(&base,0,12000);
    assert(!base.fire && base.yaw==3 && !base.pitch && !t5_firing);
    base.fire=1;
    double offset=0;
    for (unsigned i=0;i<87;i++) {
      T5Command a=base,b=base;
      t5_spread_command(&a,i,12000);
      t5_spread_command(&b,i,12000);
      assert(a.fire && a.movement[0]==1 && a.movement[1]==2 && a.yaw==b.yaw && a.pitch==b.pitch);
      assert(fabsf(a.yaw-3)<=0.04001f && fabsf(a.pitch)<=0.02001f);
      offset+=fabsf(a.yaw-3);
    }
    assert(offset/87>0.014 && offset/87<0.026 && t5_aim_spread==174 && t5_firing==174);
    t5_aim_percent=100;
    t5_spread_command(&base,0,12000);
    assert(base.yaw==3 && !base.pitch && t5_aim_spread==174);
    t5_report_combat();
    assert(WritePrivateProfileSectionW(L"OfflineAI",L"player_damage_dealt_percent=100\0AimErrorBoost=0\0",config));
    t5_modified.dwLowDateTime^=1;
    t5_next_read=0;
    t5_refresh(GetTickCount64());
    assert(t5_damage(hit,temp,p,203)==hit && !t5_scaled[0]);
    assert(!t5_hp[0].observed && !t5_hp[1].observed && !t5_aim_spread);
    t5_spread_command(&base,0,12000);
    assert(base.yaw==3 && !base.pitch && !t5_aim_spread);
    t5_adjust_error(&aim,1.8f);
    assert(aim.yaw==0.0018f && !t5_aim_adjusted);
    aim.yaw=0.001f;
    t5_adjust_error(&aim,1.0f);
    assert(fabsf(aim.yaw-0.0018f)<1e-6f && aim.ready);
    puts("Alpha solo: output 40->80, taken 40->24, paired HP, unchanged AI, 87-bot fire angles and reset passed");
    cavalry_fixture(p,q,config);
  }
  *(Addr *)(q+0x1d18)=*(Addr *)(p+0x1d18)=0;
  t5_track_body(sample0,q,2,0);
  assert(!t5_permission(0,q,can_spawn) && !sample0->ready);
  assert(!t5_deploy_ready(sample0,q,2,2000) && !t5_deploy_ready(sample0,q,2,11999) && t5_deploy_ready(sample0,q,2,12000));
  t5_track_body(sample0,q,2,203);
  assert(t5_deploy_ready(sample0,q,2,3000) && !sample0->ready);
  puts("test5: deployment grace, respawn, attribution, self-hit and event counts passed");
  full_match(manager,p,q);
  deploy_elite(q,config);
  refused=deny_local=1;
  squad_id=5;
  assert(!t5_team(t5_host+0x3a06cf0,p,2,1,1));
  assert(spot_int(q+0x1c34)==2 && *mirror==2 && spot_int(p+0x1c34)==1);
  assert(squad_id==5 && !t5_pending_team.player);
  deny_local=0;
  slots[2]=(Addr)people[2];
  assert(!t5_team(t5_host+0x3a06cf0,p,2,1,1) && squad_id==5);
  slots[2]=0;
  assert(t5_team(t5_host+0x3a06cf0,p,2,1,1));
  assert(!squad_id && spot_int(p+0x1c34)==2 && *mirror==1 && t5_pending_team.player==p);
  t5_check_team((Addr)slots,3,t5_pending_team.due);
  assert(!t5_pending_team.player);
  assert(t5_team(t5_host+0x3a06cf0,p,1,1,1) && *mirror==2 && spot_int(p+0x1c34)==1);
  puts("test5: rejected team request, squad, rollback, outsider and repeated switch passed");
  refused=0;
  assert(t5_team(t5_host+0x3a06cf0,p,2,1,1));
  assert(spot_int(q+0x1c34)==1 && *mirror==1 && spot_int(p+0x1c34)==2);
  vehicle[0x1c0/8]=(Addr)seats;
  vehicle[0x1c8/8]=(Addr)(seats+3);
  Addr model[60]={[0x1d8/8]=(Addr)"Gameplay/Vehicles/GER_A7V/GER_A7V"};
  vehicle[0x30/8]=(Addr)model;
  assert(!t5_air_target(1,v,800,500));
  assert(!t5_claim_enter(q,v,0));
  t5_drive=false;
  claim_percent[CLAIM_HEAVY]=100;
  assert(!t5_claim_enter(q,v,0));
  assert(t5_claim_enter(p,v,0) && t5_claim_enter(q,v,1));
  assert(t5_air_target(1,v,800,800) && !t5_air_target(2,v,800,500) && !t5_air_target(1,v,800,801));
  t5_drive=true;
  t5_seat(p,v,2,100);
  assert(spot_int(p+0x1d30)==0 && !t5_swap.vehicle); /* opposing passenger */
  transfer(q,2);
  t5_seat(p,v,2,200);
  assert(spot_int(p+0x1d30)==1 && spot_int(q+0x1d30)==0 && !t5_swap.vehicle && !leave_count);
  vehicle[0x1c8/8]=(Addr)(seats+2);
  t5_seat(p,v,1,300);
  assert(leave_count==1 && t5_swap.vehicle==v);
  chairs[0][0xa8/8]=0;
  *(Addr *)(q+0x1d38)=0;
  t5_seat(p,v,0,400);
  assert(spot_int(p+0x1d30)==0 && spot_int(q+0x1d30)==1 && !t5_swap.vehicle);
  assert(chairs[0][0xa8/8]==p && chairs[1][0xa8/8]==q && leave_count==1);
  vehicle[0x1c8/8]=(Addr)(seats+3);
  t5_vacancy(p,v,500);
  assert(enter(p,v,2));
  t5_vacancy(p,v,600);
  assert(t5_driver.due==2100 && !chairs[0][0xa8/8]);
  t5_takeover(p,v);
  assert(chairs[0][0xa8/8]==q && chairs[2][0xa8/8]==p);
  t5_vacancy(p,0,2200);
  assert(!t5_driver.due);
  if (alpha5) {
    alpha_server=true;
    t5_human=0;
    T5Panel panel={0};
    t5_panel=&panel;
    T5Roster view={0};
    m=(T5Match){0};
    assert(t5_scan((Addr)slots,3,0,&m,&view) && view.guests.count==1);
    t5_server_roster(&view.guests,3000);
    LONG64 msg=((LONG64)3000<<32)|((LONG64)panel.slots[0].ticket<<12)|3;
    panel.request=msg;
    t5_server_input((Addr)slots,3,3001);
    assert(chairs[0][0xa8/8]==p && chairs[2][0xa8/8]==q);
    t5_server_roster(&view.guests,3400);
    panel.request=msg+2;
    t5_server_input((Addr)slots,3,3401);
    assert(chairs[0][0xa8/8]==p && chairs[2][0xa8/8]==q);
    t5_server_reset();
    t5_panel=NULL;
    alpha_server=false;
    t5_open_panel();
    assert(t5_panel && t5_panel->signature==0x354b534d);
    WCHAR name[96];
    swprintf(name,ARRAYSIZE(name),L"Local\\BF1BOT-v05-server-%lu",GetCurrentProcessId());
    HANDLE late=OpenFileMappingW(FILE_MAP_READ,FALSE,name);
    assert(late && CloseHandle(late));
    assert(UnmapViewOfFile(t5_panel) && CloseHandle(t5_panel_file));
    t5_panel=NULL;
    t5_panel_file=NULL;
    puts("v0.5 dedicated: mounted swap, stale seat rejection and late controller connection passed");
  }
  assert(VirtualFree((void *)repair_mod,0,MEM_RELEASE));
  puts("test5: roster isolation, transfer/rollback, stable names, spare and full vehicle swaps passed");
}
