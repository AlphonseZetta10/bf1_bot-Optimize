/* Original ammo debit, client trigger/dedup, message and FX-selection branches.
   Only the game-world interfaces and the omitted parent frames are stand-ins. */
static _Alignas(16) BYTE fx_server[0x140],fx_client[0xb430],fx_normal[0xd0],fx_dud[0xd0],fx_asset[0xa0];
static unsigned fx_submits,fx_messages;
static Addr fx_test_zero(void) { return 0; }
static Addr fx_test_asset(void) { return (Addr)fx_asset; }
static unsigned fx_test_submit(Addr manager,Addr effect) {
  (void)manager; assert(effect==(Addr)fx_asset); ++fx_submits; return 0x12345;
}
static void fx_test_process(Addr entity) {
  assert(entity==(Addr)fx_client);
  ((void (*)(Addr,Addr))(spot_game+0xba38b0))(entity,entity+0xb250);
}
static void fx_test_message(Addr bus,const BYTE *msg) {
  (void)bus;
  assert(AT(unsigned,msg,0xc)==0x6d358927 && AT(Addr,msg,0x40)==(Addr)fx_client);
  assert(!memcmp(msg+0x30,fx_client+0x40,16)); ++fx_messages;
}
static void fx_test_ctor(unsigned start,Addr entity) {
  frame_gpr[12]=entity; frame_entry=spot_game+start; frame_branch=0; run_game_frame();
  assert(frame_branch==1 && frame_gpr[0]==entity); /* original constructor's return */
}
static DWORD WINAPI fx_test_contention(void *entity) {
  fx_test_ctor(0x62bc671,(Addr)entity);
  return 0;
}
static void test_fx_observer(void) {
  struct { Addr at,fn; BYTE saved[14]; } services[]={
    {p1_mod+0x8e74a,(Addr)frame_yes},{spot_game+0x62bc679,(Addr)frame_yes},
    {spot_game+0x5e58949,(Addr)frame_yes},{spot_game+0xb9aff0,(Addr)fx_test_process},
    {spot_game+0xaf9a70,(Addr)fx_test_zero},{spot_game+0xc16c30,(Addr)fx_test_submit},
    {spot_game+0x2000760,(Addr)fx_test_asset},{spot_game+0x2f8e00,(Addr)fx_test_message}
  };
  for (unsigned i=0;i<CO_ARRAY(services);i++) {
    memcpy(services[i].saved,(void *)services[i].at,14); observer_stub(services[i].at,services[i].fn);
  }
  BYTE saved_splash[6]; memcpy(saved_splash,(void *)(spot_game+0xd2ecb6),6);
  observer_write(spot_game+0xd2ecb6,"\x41\x5d\x41\x5c\x5d\xc3",6); /* pop replayed r13,r12,rbp; return before world queries */

  LONG controls=combat_log->used[CO_FX][FX_OTHER];
  for (unsigned i=0;i<CO_QUOTA;i++) fx_test_ctor(0x62bc671,(Addr)fx_server);
  assert(combat_log->used[CO_FX][FX_OTHER]==controls); /* level setup before the first HE shot */

  BYTE snap[0x450]={0},state[0xd0]={0},weapon[0x140]={0},fd[32]={0},primary[0x100]={0};
  BYTE bp[0x50]={0},bullet[0x140]={0},bot[0x1e00]={0},server_before[sizeof fx_server];
  AT(Addr,state,0x10)=AT(Addr,snap,0x10)=(Addr)weapon; AT(Addr,snap,0x18)=(Addr)bullet;
  AT(unsigned,state,0x68)=5; AT(unsigned,snap,0x24)=4;
  strcpy((char *)snap+0x340,"Gameplay/Gadgets/Support/Mortar/Mortar_Deployed_HE");
  AT(Addr,weapon,0x130)=(Addr)fd; AT(Addr,fd,0x10)=(Addr)primary;
  AT(Addr,primary,0xf0)=(Addr)bp; AT(Addr,bp,0x40)=(Addr)bullet;
  AT(const char *,bp,0x10)="Gameplay/Gadgets/Support/Mortar/Mortar_Projectile_Frag";
  AT(Addr,bullet,0xb8)=(Addr)fx_normal; AT(Addr,bullet,0x138)=(Addr)fx_dud;
  AT(Addr,fx_normal,0x60)=(Addr)fx_asset; fx_normal[0xc5]=1;
  AT(float,fx_normal,0xa0)=60; AT(float,fx_normal,0x9c)=2.4f; AT(float,fx_normal,0xa4)=5;
  Addr bot_slot=p1_mod+0xbb1c00+7*8,old_bot=*(Addr *)bot_slot; *(Addr *)bot_slot=(Addr)bot;
  frame_gpr[11]=7; frame_gpr[14]=(Addr)state; frame_gpr[9]=(Addr)snap;
  frame_entry=p1_mod+0x8e6cd; frame_branch=0; run_game_frame();
  assert(frame_branch && frame_gpr[0]==(Addr)weapon && frame_gpr[1]==4 && AT(unsigned,state,0x64)==1);
  assert(log_both("event=mortar_shot","bot=7") && log_both("event=mortar_shot","rounds=1"));

  AT(Addr,fx_server,0x28)=AT(Addr,fx_client,0x28)=(Addr)fx_normal;
  AT(SpotVec,fx_server,0x40)=(SpotVec){12,3,-4}; AT(SpotVec,fx_client,0x40)=(SpotVec){12,3.2f,-4};
  AT(float,fx_client,0x4c)=1; fx_client[0x18]=8;
  Addr weak=(Addr)bot+8; AT(Addr,fx_server,0x80)=(Addr)&weak;
  memcpy(server_before,fx_server,sizeof fx_server);
  assert(log_both("event=mortar_shot","contention_skips=0"));
  LONG before=published; /* sink is caught up by log_both */
  AcquireSRWLockExclusive(&fx_lock);
  HANDLE contender=CreateThread(NULL,0,fx_test_contention,fx_server,0,NULL);
  assert(contender && WaitForSingleObject(contender,2500)==WAIT_OBJECT_0);
  CloseHandle(contender); ReleaseSRWLockExclusive(&fx_lock);
  await_observations(); assert(published==before);
  fx_test_ctor(0x62bc671,(Addr)fx_server);
  ((void (*)(Addr))(spot_game+0xd2ecb0))((Addr)fx_server);
  assert(!memcmp(server_before,fx_server,sizeof fx_server));
  assert(log_both("event=server_created","contention_skips=1"));
  assert(log_both("event=server_created","pos=12,3,-4") && log_both("event=server_detonated","shot_choices=1"));
  fx_test_ctor(0x5e58941,(Addr)fx_client);
  assert(log_both("event=client_created","peer_choices=1"));
  void (*trigger)(Addr,Addr,Addr,Addr)=(void *)(spot_game+0x5ea6850);
  trigger((Addr)fx_client,0,0,0); trigger((Addr)fx_client,0,0,0);
  assert(fx_messages==1 && fx_submits==1 && (fx_client[0xb428]&2));
  assert(log_both("event=client_effect","submitted=1 handle=0x12345"));
  assert(log_both("event=client_collision_sent","collision_sent=1"));
  assert(log_both("event=client_trigger","already_triggered=1 collision_sent=0"));
  assert(log_both("event=client_effect","is_dud=0 spawn_delay=0"));
  assert(AT(Addr,fx_normal,0x60)==(Addr)fx_asset && AT(float,fx_normal,0xa0)==60);

  /* A different instance at the same coordinates is not an exact peer ID. */
  _Alignas(16) BYTE other[sizeof fx_server]; memcpy(other,fx_server,sizeof other);
  fx_test_ctor(0x62bc671,(Addr)other);
  fx_test_ctor(0x5e58941,(Addr)fx_client);
  assert(log_both("event=client_created","peer_candidate=0 peer_choices=2"));
  AT(Addr,fx_client,0x28)=(Addr)fx_dud; fx_client[0xb428]=0;
  trigger((Addr)fx_client,0,0,0);
  assert(fx_messages==2 && fx_submits==1 && log_both("event=client_effect","is_dud=1"));
  assert(log_both("event=client_effect","submitted=0 handle=0x0"));
  AT(float,fx_dud,0xc0)=1.25f; fx_client[0xb428]=0;
  trigger((Addr)fx_client,0,0,0);
  assert(fx_messages==3 && fx_submits==1 && !(fx_client[0xb428]&2));
  assert(log_both("event=client_collision_sent","is_dud=1 spawn_delay=1.25"));
  _Alignas(16) BYTE unrelated[0xd0]={0}; AT(Addr,fx_client,0x28)=(Addr)unrelated;
  AT(Addr,fx_server,0x28)=(Addr)unrelated;
  for (unsigned i=0;i<CO_QUOTA;i++) fx_test_ctor(0x62bc671,(Addr)fx_server);
  assert(combat_log->used[CO_FX][FX_OTHER]==controls+CO_QUOTA/2);
  fx_test_ctor(0x5e58941,(Addr)fx_client);
  assert(log_both("event=client_created","is_dud=-1"));
  assert(combat_log->used[CO_FX][FX_OTHER]==controls+CO_QUOTA/2+1);
  fx_cache.shot[0].ms=GetTickCount()-16001;
  fx_test_ctor(0x5e58941,(Addr)fx_client);
  assert(combat_log->used[CO_FX][FX_OTHER]==controls+CO_QUOTA/2+1);

  *(Addr *)bot_slot=old_bot;
  observer_write(spot_game+0xd2ecb6,saved_splash,6);
  for (unsigned i=0;i<CO_ARRAY(services);i++) observer_write(services[i].at,services[i].saved,14);
}
