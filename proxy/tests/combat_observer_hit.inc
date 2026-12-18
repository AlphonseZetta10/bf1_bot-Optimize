/* Real stock server damage, client receiver and local HUD; stand-ins supply the
   live player's objects, the UI allocator/camera and the downstream message bus. */
static BYTE hit_people[2][0x1e00],hit_svbody[2][32],hit_vital[0x40],hit_giver[64];
static _Alignas(16) BYTE hit_ctl[0x190],hit_owner[0x1dc0],hit_soldier[0x200],hit_item[0x40],hit_camera[0x90];
static unsigned hit_messages[3];
static BYTE hit_context[0x70],hit_manager[0x2c8];
static float hit_live_hp=75;
static BYTE hit_applied_flags;
static Addr hit_test_source(Addr src) { assert(src==(Addr)hit_giver); return (Addr)hit_people[1]; }
static int hit_test_bot(Addr src) { return src==(Addr)hit_people[1]?0:-1; }
static Addr hit_test_zero(void) { return 0; }
static Addr hit_test_owner(void) { return (Addr)hit_owner; }
static Addr hit_test_soldier(void) { return (Addr)hit_soldier; }
static Addr hit_test_item(void) { return (Addr)hit_item; }
static Addr hit_test_camera(void) { return (Addr)hit_camera; }
static float hit_test_hp(void) { return hit_live_hp; }
static float hit_test_max(void) { return 100; }
static float hit_test_angle(void) { return 1.25f; }
static Addr hit_test_apply(BYTE *hp,Addr ctx,const BYTE *record) {
  assert(hp==hit_vital && ctx==47 && record[0xa4]==hit_applied_flags);
  AT(float,hp,0x20)-=AT(float,record,0x88);
  return 0xb02;
}
static void hit_test_bus(void *bus,BYTE *msg) {
  (void)bus;
  switch (AT(unsigned,msg,0xc)) {
  case 0x8c0ff818: ++hit_messages[0]; break;
  case 0x1a1457c2: ++hit_messages[1]; break;
  case 0x4d16fcca: ++hit_messages[2]; break;
  default: assert(0);
  }
}
static void test_hit_observer(void) {
  struct { Addr at,fn; BYTE saved[14]; } services[]={
    {spot_game+0x62d04a0,(Addr)hit_test_source},{spot_game+0xc29550,(Addr)hit_test_owner},
    {spot_game+0x2f8e00,(Addr)hit_test_bus},{spot_game+0x17bca10,(Addr)hit_test_soldier},
    {spot_game+0x17bc910,(Addr)hit_test_owner},{spot_game+0xb88d50,(Addr)hit_test_zero},
    {spot_game+0xb8fae0,(Addr)hit_test_zero},{spot_game+0x852a80,(Addr)hit_test_max},
    {spot_game+0xaf8a00,(Addr)hit_test_zero},{spot_game+0x308840,(Addr)hit_test_item},
    {spot_game+0x2941fb0,(Addr)hit_test_item},{spot_game+0x1834b90,(Addr)hit_test_angle},
    {spot_game+0x34eb60,(Addr)hit_test_zero},{p1_mod+0xed7f0,(Addr)hit_test_bot},
    {p1_mod+0xc66c0,(Addr)hit_test_zero},{p1_mod+0x13c240,(Addr)hit_test_zero},
    {p1_mod+0x21ec00,(Addr)memset}
  };
  for (unsigned i=0;i<CO_ARRAY(services);i++) {
    memcpy(services[i].saved,(void *)services[i].at,14);
    observer_stub(services[i].at,services[i].fn);
  }
  Addr camera_ops[7]={[6]=(Addr)hit_test_camera},camera_obj=(Addr)camera_ops;
  struct { Addr at,value; unsigned width; Addr saved; } globals[]={
    {spot_game+GAME_CONTEXT,(Addr)hit_context,8},{spot_game+0x3803328,(Addr)&camera_obj,8},
    {p1_mod+MOD_LOCAL_ID,0x528f,8},{p1_mod+0xbb1c00,(Addr)hit_people[1],8},
    {p1_mod+0xbadc18,1,4},{p1_mod+0x8a0680,(Addr)hit_test_apply,8},{p1_mod+0xeca360,spot_game,8}
  };
  for (unsigned i=0;i<CO_ARRAY(globals);i++) {
    memcpy(&globals[i].saved,(void *)globals[i].at,globals[i].width);
    observer_write(globals[i].at,&globals[i].value,globals[i].width);
  }
  Addr roster[]={(Addr)hit_people[0],(Addr)hit_people[1]},body=(Addr)hit_svbody[0];
  AT(Addr,hit_context,0x68)=(Addr)hit_manager; AT(Addr,hit_manager,0x2c0)=(Addr)roster;
  AT(unsigned,hit_manager,0x10)=2;
  for (unsigned i=0;i<2;i++) {
    AT(Addr,roster[i],0)=spot_game+PLAYER_VT; AT(Addr,roster[i],0x1d18)=(Addr)hit_svbody[i];
    AT(unsigned,roster[i],0x1d08)=i; AT(Addr,hit_svbody[i],0)=spot_game+SOLDIER_VT;
  }
  AT(Addr,roster[0],0x38)=0x528f;
  AT(Addr,roster[1],0x38)=UINT64_C(0x4246314400000001);
  AT(Addr,hit_vital,0)=spot_game+SOLDIER_HP_VT; AT(Addr,hit_vital,8)=(Addr)&body; AT(float,hit_vital,0x20)=100;
  BYTE record[0xc6]={0},before[sizeof record];
  AT(SpotVec,record,0x20)=(SpotVec){7,-2,4};
  AT(Addr,record,0xb0)=(Addr)hit_giver; record[0xa4]=16;
  Addr (*damage)(BYTE *,Addr,const BYTE *)=(void *)(p1_mod+0x6a6a0);
  AT(float,record,0x88)=-.2f;
  for (unsigned i=0;i<=CO_QUOTA;i++) assert(damage(hit_vital,47,record)==0xb02);
  assert(!combat_log->used[CO_HIT][0] && !hit_recent && AT(float,hit_vital,0x20)>100);
  AT(float,hit_vital,0x20)=100; AT(float,record,0x88)=25;
  memcpy(before,record,sizeof before);
  assert(damage(hit_vital,47,record)==0xb02 && !memcmp(record,before,sizeof record));
  assert(AT(float,hit_vital,0x20)==75 && log_both("event=server_damage","flags_before=16 flags_after=0"));
  assert(log_both("event=server_damage","attacker_bot=0 is_ai=1 dmg_raw=25 dmg_applied=25"));
  assert(log_both("event=server_damage","dir_vec=7,-2,4 hp_before=100 hp_after=75"));

  _Alignas(16) BYTE packet[0x50]={0},receiver[0x58]={0},other[sizeof hit_ctl]={0};
  AT(BYTE *,hit_owner,0x1da8)=hit_ctl; AT(BYTE *,receiver,0x50)=hit_ctl;
  void (*deliver)(void *,void *)=(void *)(spot_game+0x602b630);
  AT(SpotVec,packet,0x20)=(SpotVec){7,-2,4}; AT(float,packet,0x30)=.25f;
  packet[0]=3; deliver(receiver,packet);
  assert(log_both("path=standard","ui_hit_sent=1 gameplay_hit_sent=1 origin_only_sent=0"));
  assert(log_both("event=client_packet","update_bits=0x3 path=standard packet_dir=7,-2,4 controller_before=0,0,0 controller_after=7,-2,4"));
  packet[0]=2; deliver(receiver,packet);
  assert(log_both("path=no_update","ui_hit_sent=0 gameplay_hit_sent=0 origin_only_sent=0"));
  packet[0]=1; packet[0x38]=1; AT(float,packet,0x20)=8; deliver(receiver,packet);
  assert(log_both("path=origin_only","ui_hit_sent=0 gameplay_hit_sent=0 origin_only_sent=1"));
  assert(hit_messages[0]==1 && hit_messages[1]==1 && hit_messages[2]==1);
  assert(!memcmp(hit_ctl+0x130,packet+0x20,16));
  AT(BYTE *,receiver,0x50)=other; packet[0x38]=0; AT(float,packet,0x20)=999; deliver(receiver,packet);
  assert(!log_has("packet_dir=999") && hit_messages[0]==1 && hit_messages[1]==1);

  _Alignas(16) BYTE widget[0x80]={0},collection[0x20]={0};
  Addr hp_ops[60]={[59]=(Addr)hit_test_hp},hp=(Addr)hp_ops;
  struct { unsigned pad,count; Addr slots[2]; } items={0};
  AT(Addr,hit_soldier,0x1d0)=(Addr)&hp; AT(Addr,widget,0x50)=(Addr)collection;
  AT(Addr,collection,0x10)=(Addr)items.slots; AT(float,widget,0x60)=100;
  void (*hud)(BYTE *)=(void *)(spot_game+0x82e7e70);
  hud(widget);
  assert(AT(float,widget,0x60)==75 && items.slots[0]==(Addr)hit_item);
  assert(log_both("event=hud_hp","subject=soldier hp_before=100 hp_after=75 hp_delta=-25"));
  assert(log_both("event=hud_hp","indicator_appended=1 indicator_origin=8,-2,4 strength=0.25 angle=1.25"));
  /* A native zero-damage local hit gets one adjacent unchanged HUD sample, not a fabricated indicator. */
  AT(float,record,0x88)=0; assert(damage(hit_vital,47,record)==0xb02);
  hud(widget);
  assert(log_both("hp_before=75 hp_after=75 hp_delta=0","indicator_appended=0"));
  AT(Addr,record,0xb0)=0; hit_applied_flags=16;
  assert(damage(hit_vital,47,record)==0xb02 && log_both("event=server_damage","attacker_slot=-1 attacker_bot=-1 is_ai=-1"));
  AT(Addr,roster[0],0x38)=0x5290; AT(float,record,0x88)=3.75f;
  assert(damage(hit_vital,47,record)==0xb02 && AT(float,hit_vital,0x20)==71.25f && !log_has("dmg_raw=3.75"));
  for (unsigned i=0;i<CO_ARRAY(globals);i++) observer_write(globals[i].at,&globals[i].saved,globals[i].width);
  for (unsigned i=0;i<CO_ARRAY(services);i++) observer_write(services[i].at,services[i].saved,14);
}
