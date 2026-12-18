/* With no owned flag the Assault defender has no front or infantry HQ.
   A real flag can rank squadmates; it is never passed as a spawn point. */
static BYTE conquest_squad_anchor(Addr player,unsigned bot,SpotVec *center,Addr *front) {
  Addr mod=repair_mod;
  if (((BYTE (*)(Addr,unsigned,SpotVec *,Addr *))(mod+0xd98b0))(player,bot,center,front)) return 1;
  if (spot_int(mod+0x7edff8)!=1 || !((BYTE (*)(unsigned))(mod+0xd0be0))(spot_int(player+0x1c34))) return 0;

  Addr nav=spot_ptr(mod+0xbadbe8), world=spot_ptr(spot_ptr(mod+0xeca360)+SERVER_WORLD);
  if (!world || !nav || spot_ptr(mod+0xbadbf0)!=world ||
      spot_int(mod+0xbadbf8)!=spot_int(mod+MOD_GENERATION) || spot_int(mod+0x8f58dc)!=spot_int(nav+0x70)) return 0;

  unsigned n=spot_int(mod+0x7f3898);
  if (!n || n>64) return 0;
  const SpotVec *rank_from=NULL;
  for (unsigned i=0;i<n;i++) {
    Addr row=mod+0x3145a0+56*((bot+i)%n), flag=*(const Addr *)row;
    unsigned owner=spot_int(flag+0x180);
    if (owner>=2) return 0; /* includes unreadable owner; don't infer a lost flag */
    BYTE status;
    if (!rank_from && *(const BYTE *)(row+0x34) && spot_read(flag+0x2fc,&status,1) && (status&0x12)==0x12)
      rank_from=(const SpotVec *)(row+8);
  }
  if (!rank_from) return 0;
  *center=*rank_from;
  *front=0;
  return 1;
}

/* A bot-led squad can have a current planner goal without a corresponding
   native order entity. The old bound order must not mask that new goal. */
static int conquest_bound_goal(Addr player) {
  Addr mod=repair_mod;
  int current=((int (*)(Addr))(mod+0xa5f70))(player);
  if (current<0 || __atomic_load_n((const unsigned *)(mod+0x7edff8),__ATOMIC_RELAXED)!=1) return current;

  unsigned team=((unsigned (*)(Addr))(mod+0x40dd0))(player+0x1c34);
  unsigned squad=((unsigned (*)(Addr))(mod+0xf2e50))(player);
  if (team-1>=2 || squad-1>=32) return current;
  unsigned planned=*(const unsigned *)(mod+0x8f5750+4*(33*team+squad));
  if (planned==(unsigned)current || planned>=*(const unsigned *)(mod+0x7f3898) ||
      planned>=64 || *(const Addr *)(mod+0x8f5550+8*planned)) return current;

  Addr row=mod+0x3145a0+56*planned;
  if (!*(const BYTE *)(row+0x34) || !*(const Addr *)row ||
      ((BYTE (*)(Addr))(mod+0x9c8d0))(player)) return current;
  BYTE flags=((BYTE (*)(Addr))(mod+0x40c50))(*(const Addr *)row+0x2fc);
  return (flags&0x12)==0x12 ? (int)planned : current;
}

R2_DECL(conquest_squad_range);
static bool conquest_active;
static GameplayHook conquest_hooks[] = {
  {0x13ce59,5,1,"\xe8\x52\xca\xf9\xff",R2_VENEER(p1_call),(Addr)conquest_squad_anchor,{0x13ce5e},{0}},
  {0x13d3a6,6,1,"\x41\x0f\x2f\xc4\x72\x67",R2_VENEER(conquest_squad_range),0,{0x13d3ac,0x13d413},{0}},
  {0x9b5b6,5,1,"\xe8\xb5\xa9\x00\x00",R2_VENEER(p1_call),(Addr)conquest_bound_goal,{0x9b5bb},{0}},
};
enum { CONQUEST_NHOOK=sizeof(conquest_hooks)/sizeof(*conquest_hooks) };
