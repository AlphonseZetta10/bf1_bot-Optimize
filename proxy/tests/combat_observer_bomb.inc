/* Original scaler, candidate/ray branches and both virtual damage dispatches.
   The physics world and the recipients of the damage call are fixture leaves. */
static float *bomb_test_health,bomb_test_damage;
static unsigned bomb_test_calls,bomb_test_forwarded;
static bool bomb_test_accept;
static void bomb_test_recipient(Addr component,void *packet) {
  assert(component && packet);++bomb_test_calls;*bomb_test_health-=bomb_test_damage;
}
static BYTE bomb_test_predicate(Addr target,Addr pos) {
  (void)pos;assert(target);return bomb_test_accept;
}
static void bomb_test_nop(void) {}
static void bomb_test_forward(Addr entity,Addr target,Addr component) {
  assert(entity && target && component);++bomb_test_forwarded;
}
static void test_bomb_observer(void) {
  _Alignas(16) BYTE entity[0x160]={0},data[0xd0]={0},person[0x1da0]={0},mount[0x40]={0},mount_data[0x200]={0};
  BYTE target[2][0x290]={{0}},hp[2][0x90]={{0}},parts[0x40]={0},part[24]={0},ray[0x18]={0},node[0xa0]={0};
  _Alignas(16) BYTE local[0x300]={0};
  Addr g=spot_game,e=(Addr)entity,d=(Addr)data,actor=(Addr)person,fp=(Addr)local+0x80;
  Addr ev[32]={[0xc8/8]=(Addr)bomb_test_forward,[0xd8/8]=(Addr)bomb_test_nop,[0xe0/8]=(Addr)bomb_test_nop};
  Addr pv[57]={[0x1c0/8]=(Addr)bomb_test_recipient},component=(Addr)pv,owner_weak=actor+8,ignore;
  const char *extra="Sound/Core/Explosions/SFX_Explosion_Extra_Large";
  BYTE fx[24]={0}; AT(Addr,fx,0x10)=(Addr)extra;
  const float profile[10]={2,6,100,12,5000,1,30,500,.5f,3};
  memcpy(data+0x98,profile,sizeof profile); AT(Addr,e,0)=(Addr)ev;AT(Addr,e,0x28)=d;
  AT(SpotVec,e,0x40)=(SpotVec){-3,8,14}; AT(Addr,d,0x60)=(Addr)fx;
  /* Keep the shared trigger's real six prologue bytes; return before it asks for a map. */
  BYTE restore_trigger[6],pop3[]={0x41,0x5d,0x41,0x5c,0x5d,0xc3};
  memcpy(restore_trigger,(void *)(g+0xd2ecb6),6);observer_write(g+0xd2ecb6,pop3,6);
  void (*trigger)(Addr)=(void *)(g+0xd2ecb0);
  trigger(e);assert(!bomb_lookup(e,false)); /* Ordinary 100-damage/6/12 blast is insufficient. */
  AT(unsigned,d,0x80)=946503680;trigger(e);
  assert(bomb_lookup(e,false) && log_both("event=detonation","match=stock_signature") &&
         log_both("event=detonation","seat_now=-1"));
  AT(Addr,person,0)=g+PLAYER_VT;AT(Addr,e,0x80)=(Addr)&owner_weak;AT(Addr,person,0x1d38)=(Addr)mount;
  AT(Addr,mount,0x30)=(Addr)mount_data;
  AT(Addr,mount_data,0x1d8)=(Addr)"Gameplay/Vehicles/GER_Zeppelin_L30/GER_Zeppelin_L30";
  trigger(e);unsigned id=bomb_lookup(e,false);assert(id);
  char join[48];snprintf(join,sizeof join,"blast=%u ",id);
  assert(log_both(join,"match=l30_seat0") && log_both(join,"origin=-3,8,14") && log_both(join,"seat_now=0"));
  observer_write(g+0xd2ecb6,restore_trigger,6);
  struct { unsigned rva; Addr dst; } boundaries[]={
    {0xd2f3b9,(Addr)frame_no},{0xd2f218,(Addr)frame_yes},
    {0xd271f9,(Addr)frame_no},{0xd3e054,(Addr)frame_yes},{0xd3e17f,(Addr)frame_no},
    {0xd3d835,(Addr)frame_yes},{0xd3d9b5,(Addr)frame_no},{0x2f5ab0,(Addr)bomb_test_nop},{0xd3e388,(Addr)frame_no},
    {0xd22b00,(Addr)bomb_test_predicate},{0x62c9c14,g+0x62c9db4},{0x280e0f0,(Addr)bomb_test_nop},
    {0x62c9dcf,(Addr)frame_yes},{0x62c9e1b,(Addr)frame_no},{0x62c96fc,(Addr)frame_yes}
  };
  for (unsigned i=0;i<CO_ARRAY(boundaries);i++) observer_stub(g+boundaries[i].rva,boundaries[i].dst);
  /* SEC_IMAGE does not initialize the game's absolute vtables. Use original type accessors. */
  Addr type=g+0x15f0810;observer_write(g+SOLDIER_VT,&type,sizeof type);
  type=g+0x15f07f0;observer_write(g+VEHICLE_VT,&type,sizeof type);
  AT(Addr,target[0],0)=g+SOLDIER_VT;AT(Addr,target[1],0)=g+VEHICLE_VT;
  AT(Addr,hp[0],0)=g+SOLDIER_HP_VT;AT(Addr,hp[1],0)=g+VEHICLE_HP_VT;
  for (unsigned k=0;k<2;k++) AT(Addr,target[k],0x210)=(Addr)hp[k];
  AT(float,hp[0],0x20)=90;AT(Addr,hp[1],0x78)=(Addr)parts;
  AT(Addr,parts,0x28)=(Addr)part;AT(Addr,parts,0x30)=(Addr)part+sizeof part;
  float maximum=250;AT(Addr,part,0)=(Addr)&maximum;AT(float,part,8)=200;
  AT(float,target[0],0x268)=.5f;
  BYTE snapshot[sizeof target];memcpy(snapshot,target,sizeof target);
  float (*scale)(Addr,Addr,Addr)=(void *)(g+0x62c5ec0);
  assert(scale(e+0x30,d,(Addr)target[0])==50 && scale(e+0x30,d,(Addr)target[1])==100);
  assert(!memcmp(snapshot,target,sizeof target) && !memcmp(data+0x98,profile,sizeof profile));
  assert(log_both(join,"kind=soldier character_branch=1 multiplier=0.5 computed_base=50") &&
         log_both(join,"kind=vehicle character_branch=0 multiplier=1 computed_base=100"));

  memset(frame_gpr,0,sizeof frame_gpr);frame_manager=0;
  frame_gpr[8]=e; frame_gpr[9]=fp; AT(Addr,fp,0x20)=0;
  frame_entry=g+0xd2f207;run_game_frame();assert(!frame_branch && log_both(join,"physics_handles=0"));
  frame_gpr[14]=(Addr)target[0];ignore=frame_gpr[14]+8;AT(Addr,e,0x128)=(Addr)&ignore;
  frame_entry=g+0xd2f2e0;run_game_frame();assert(log_both(join,"kind=soldier broadphase=ignored_entity"));
  AT(Addr,e,0x128)=0;frame_gpr[13]=0;run_game_frame();
  assert(log_both(join,"kind=soldier broadphase=no_physics_component"));
  frame_gpr[14]=(Addr)target[1];frame_gpr[13]=(Addr)&component;run_game_frame();
  assert(bomb_test_forwarded==1 && log_both(join,"kind=vehicle broadphase=forwarded"));
  frame_gpr[7]=e;frame_gpr[8]=(Addr)target[0];frame_gpr[14]=actor;AT(Addr,target[0],0x288)=actor;
  frame_entry=g+0xd26920;run_game_frame();assert(!frame_branch && log_both(join,"kind=character veto=owner"));
  frame_gpr[8]=(Addr)target[1];frame_gpr[2]=fp;AT(Addr,fp,0xa8)=actor;
  frame_entry=g+0xd268ea;run_game_frame();assert(!frame_branch && log_both(join,"kind=vehicle veto=owner"));

  frame_gpr[7]=e;frame_gpr[8]=(Addr)node;frame_gpr[12]=(Addr)target[0];frame_gpr[13]=0;
  frame_gpr[0]=(Addr)ray;ray[0x14]=1;frame_entry=g+0xd3dfd5;run_game_frame();
  assert(!frame_branch && AT(unsigned,node,0x28)==UINT_MAX && log_both(join,"path=dynamic ray_hit=1 mask=0 veto=occlusion"));
  ray[0x14]=0;frame_gpr[0]=(Addr)ray;run_game_frame();
  assert(frame_branch && log_both(join,"path=dynamic ray_hit=0 mask=0 veto=none"));
  frame_gpr[10]=1;frame_xmm[12]=12;frame_xmm[13]=20;AT(float,node,0x30)=25;
  frame_entry=g+0xd3e039;run_game_frame();
  assert(!frame_branch && log_both(join,"veto=radius distance=25 outer=12 wave_limit=20"));
  frame_gpr[12]=(Addr)target[1];frame_gpr[14]=(Addr)node;frame_gpr[9]=1;
  frame_entry=g+0xd3d58b;run_game_frame();
  assert(!frame_branch && log_both(join,"path=part ray_hit=1 mask=0 veto=occlusion"));

  frame_gpr[7]=e;frame_gpr[9]=fp;frame_gpr[10]=(Addr)&component;frame_gpr[11]=(Addr)target[0];
  frame_gpr[12]=d;frame_xmm[0]=50;AT(float,fp,0x1d8)=.5f;
  frame_xmm[8]=bomb_test_damage=25;bomb_test_health=(float *)(hp[0]+0x20);
  frame_entry=g+0x62c9beb;bomb_test_accept=false;run_game_frame();
  assert(!frame_branch && !bomb_test_calls && *bomb_test_health==90 &&
         log_both(join,"computed_damage=25 dispatched=0 veto=target_predicate hp_before=90 hp_after=90 hp_delta=0"));
  bomb_test_accept=true;frame_xmm[0]=50;run_game_frame();
  assert(frame_branch && bomb_test_calls==1 && *bomb_test_health==65 &&
         log_both(join,"computed_damage=25 dispatched=1 veto=none_at_dispatch hp_before=90 hp_after=65 hp_delta=-25") &&
         log_both(join,"hp_at_dispatch=90 radial_material_damage=50 ray_weight=0.5"));
  frame_gpr[13]=e;frame_gpr[9]=fp;AT(Addr,fp,0xc8)=(Addr)target[1];
  frame_xmm[7]=bomb_test_damage=80;bomb_test_health=(float *)(part+8);
  frame_entry=g+0x62c96e1;run_game_frame();
  assert(frame_branch && bomb_test_calls==2 && *bomb_test_health==120 &&
         log_both(join,"path=part computed_damage=80 dispatched=1 veto=none_at_dispatch hp_before=200 hp_after=120 hp_delta=-80"));
  ++AT(unsigned,p1_mod,MOD_GENERATION);assert(!bomb_lookup(e,false));
  AT(Addr,e,0x80)=0;AT(unsigned,d,0x80)=0;bomb_detonation(e);assert(!bomb_lookup(e,false));
}
