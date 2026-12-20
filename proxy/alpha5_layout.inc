/* MSK 5161504 Alpha v0.5, isolated solo or dedicated server. Addresses are
   relative to the verified MSK image. Keep the host and friend paths native. */
static const AlphaSite alpha5_loadout[] = {
  {0xaafa1,0xe5130,{0xe5137},"\x8b\x5c\x24\x60\x45\x33\xe4"},
  {0xab4e9,0xe56a4,{0xe56ad,0xe57da},"\x45\x85\xff\x0f\x85\x2d\x01\x00\x00"},
  {0xabfec,0xe61d0,{0xe62b6},"\x41\xb7\x01\xe9\xde\x00\x00\x00"},
};

static const AlphaSite alpha5_play[] = {
  {0xaeb58,0xe9485,{0xe948a},"\xe8\x76\x69\xff\xff"},
  {0x9de2c,0xd72dc,{0xd72e1},NULL},
  {0xaf696,0xe9e63,{0xe9e68},"\xe8\x18\x79\xf5\xff"},
};

static const AlphaSite alpha5_rule[] = {
  {0xeb940,0x126f31,{0x126f39},NULL},
  {0xf692f,0x13205f,{0x132064},NULL},
  {0x1313b6,0x16ec2f,{0x16ec37,0x3230b8},"\xf3\x0f\x5d\x0d\x81\x44\x1b\x00"},
  {0x121303,0x15eab3,{0x15eabc,0x15ee6f},NULL},
  {0x123dac,0x161572,{0x7cfcda0,0x4efab8,0x161579},"\x48\x8b\x05\x3f\xe5\x38\x00"},
  {0x617d4,0x7e704,{0x7e709,0x7e771},NULL},
  {0x121927,0x15f0d7,{0x15f0dc,0x15f0f4,0x15f10a},NULL},
  {0x123ba4,0x161361,{0x16136d},NULL},
  {0x109dfc,0x146a70,{0x793ef30,0x146a7a},"\x48\x8b\x05\xb9\x84\x7f\x07\x4d\x8b\xc5"},
  {0x109e26,0x146a9a,{0x146aa0},NULL},
  {0xec383,0x12796a,{0x127973},NULL},
  {0xe9a48,0x125020,{0x125026,0x1250e8},NULL},
  {0xacc4e,0xe6f4a,{0xe6f4f},NULL},
  {0xad336,0xe78bd,{0xe78c2,0xe76f2},NULL},
  {0xacac2,0xe6dd0,{0xe4eb0,0xe6dd5},"\xe8\xdb\xe0\xff\xff"},
  {0xa8f44,0xe3134,{0xe3139,0xe2e42},NULL},
  {0xa9314,0xe3504,{0xe3509,0xe3291},NULL},
  {0xa9381,0xe3571,{0xe3576,0xe347b},NULL},
  {0xa8070,0xe2270,{0xe2275,0xe2209},NULL},
  {0x149657,0x1877ad,{0x1877b5},NULL},
  {0x14a89b,0x1889ed,{0x1889f5},NULL},
  {0x15c4f7,0x19abd7,{0x19abdf},NULL},
  {0x15db3f,0x19c1d9,{0x19c1e4},NULL},
  {0xaa294,0xe4404,{0xe440d},NULL},
  {0x148684,0x1866c9,{0x186ba6,0x187436},"\x83\x7d\xc0\x02\x0f\x83\x63\x0d\x00\x00"},
  {0x14848d,0x186e30,{0x186e38},"\xf3\x0f\x10\x0d\x1c\xc2\x19\x00"},
  {0x14dce2,0x18bde2,{0x18bdee},NULL},
};

R2_DECL(a5_kit); R2_DECL(a5_pool); R2_DECL(a5_result); R2_DECL(a5_infantry);
R2_DECL(a5_bl9); R2_DECL(a5_aa); R2_DECL(a5_interest); R2_DECL(a5_weight);

static bool alpha5_layout(Addr mod) {
  static const struct { unsigned rva; const char *bytes; } anchors[] = {
    /* Aim error producer and consumer, infantry candidate, trigger and shot. */
    {0x6ce3f,"\xf3\x0f\x10\x25\x0d\x1e\x36\x00\x4d\x8b"},
    {0x120082,"\xf3\x0f\x11\x05\xca\xeb\x2a\x00\x48\xb8"},
    {0x6d083,"\xf3\x0f\x59\x38\xe8\xb4\x88\x23\x00\xf3"},
    {0x124d09,"\x4c\x8d\xb1\xd0\xd0\x91\x07\x48\x8b\x4e"},
    {0x124e8f,"\x48\x8b\x46\x28\x89\x55\xaf\x48\x8d\x55"},
    {0x1250e8,"\x32\xc0\x0f\x28\xb4\x24\xa0\x00\x00\x00"},
    {0x1264ca,"\x89\x7c\x24\x74\x4c\x89\x6d\xb8\x4c\x89"},
    {0x126f14,"\xf3\x44\x0f\x11\x4c\x24\x30\x88\x44\x24"},
    {0x1275cb,"\xf3\x41\x0f\x11\x47\x08\x48\x8d\x4d\xa8"},
    {0x12760d,"\x41\x89\x47\x0c\x0f\xb6\x45\x99\x41\x88"},
    {0x12795a,"\xf3\x44\x0f\x11\x64\x24\x20\xe8\xaa\x47"},
    {0x127966,"\x41\x88\x47\x10\x42\x80\xbc\x36\x0b\x07"},
    /* Class array, candidate list, validation, infantry binding and return. */
    {0xe4eb0,"\x4c\x8b\xdc\x55\x53\x41\x55\x49\x8d\xab"},
    {0xe4fbe,"\x4c\x8b\xf0\x84\xc9\x74\x0b\xc6\x44\x24"},
    {0xe5034,"\xe8\xd7\xd7\xff\xff\x0f\x57\xc0\x89\x44"},
    {0xe5167,"\x45\x84\xe4\x74\x17\x4c\x8b\x05\x45\xa9"},
    {0xe5176,"\x49\x81\xc0\x90\x84\xcf\x00\x49\x8b\xcd"},
    {0xe5183,"\x8b\x4c\x24\x50\x48\x8d\x15\x72\xae\xf1"},
    {0xe567b,"\x48\x89\x45\x80\x48\x8b\xf0\x48\x85\xc0"},
    {0xe569c,"\x89\x7c\x24\x5c\x48\x89\x45\x90\x45\x85"},
    {0xe6116,"\x4c\x8b\xe0\x49\x03\xcd\xe8\xdf\x0e\x14"},
    {0xe6124,"\x4c\x8b\xf0\x48\x8d\x8b\x40\x07\x00\x00"},
    {0xe613d,"\x48\x8b\xf0\x49\x03\xcd\xe8\xb8\x0e\x14"},
    {0xe6169,"\x48\xc1\xea\x06\x48\x89\x55\xb0\x48\x85"},
    {0xe6176,"\x48\x8d\x4e\x08\xe8\x81\x0e\x14\x00\x48"},
    {0xe6186,"\x48\x89\x55\xb0\x41\x0f\x95\xc7\x48\x85"},
    {0xe624c,"\x43\x8d\x0c\x40\xc1\xe1\x05\x48\x83\xc1"},
    {0xe619a,"\x4d\x85\xe4\x0f\x84\x10\x01\x00\x00\x4d"},
    {0xe6da8,"\x44\x38\xa4\x33\xe0\x21\xd0\x07\x75\x59"},
    {0xe6dc2,"\x4c\x8b\xc7\x8b\xd3\x89\x05\xff\xaa\x83"},
    {0xe76f2,"\x4c\x8b\xac\x24\x18\x05\x00\x00\x4c\x8b"},
    {0xe788e,"\x48\x3b\x44\x24\x50\x0f\x85\xf9\x00\x00"},
    {0xe78b7,"\x48\x05\xb0\x0d\x59\x01\xff\xd0\x44\x8b"},
    /* Soldier damage registration, victim, attacker, hit copy and HP. */
    {0x21c121,"\x48\x81\xc1\x80\x55\x58\x01\x48\x8d\x15"},
    {0x146702,"\x48\x89\x45\x88\x4c\x8b\xf0\xe8\xf2\x08"},
    {0x146735,"\x4c\x89\x6d\xb8\xe8\x92\xf9\xff\xff\x33"},
    {0x14679e,"\x48\x8d\x8b\xb0\x65\xcc\x02\x48\x3b\xc1"},
    {0x1467b2,"\x48\x8d\x8b\x08\xc6\xc6\x02\xc6\x45\x80"},
    {0x146987,"\x4c\x8d\xad\x70\x02\x00\x00\x80\x7d\x80"},
    {0x146a8f,"\x49\x8b\xce\xe8\x79\xb5\x0f\x00\x0f\x28"},
    /* MSK functions and updated vehicle frames. */
    {0x41780,"\x4c\x89\x44\x24\x18\x4c\x89\x4c\x24\x20"},
    {0x7e3e0,"\x48\x89\x5c\x24\x08\x48\x89\x6c\x24\x10"},
    {0xd22d0,"\x40\x53\x48\x83\xec\x20\x48\x8b\xd9\x48"},
    {0xdfe00,"\x48\x89\x5c\x24\x08\x48\x89\x6c\x24\x10"},
    {0xea2b0,"\x40\x53\x56\x57\x48\x81\xec\xb0\x00\x00"},
    {0xed7c0,"\x48\x89\x5c\x24\x18\x57\x48\x83\xec\x70"},
    {0xee070,"\x48\x89\x5c\x24\x10\x55\x56\x57\x41\x54"},
    {0x12a800,"\x40\x53\x48\x83\xec\x20\x48\x81\xc1\xe0"},
    {0x16ec25,"\xf3\x41\x0f\x59\xce\xf3\x41\x0f\x59\xc7"},
    {0x189f70,"\x48\x89\x5c\x24\x08\x57\x48\x83\xec\x20"},
    {0x15f922,"\x44\x89\x75\x88\x8b\xda\xe8\xd3\x76\x0c"},
    {0x15faa4,"\x89\x45\x84\x48\x8d\x8b\x34\x1c\x00\x00"},
    {0x16135d,"\x0f\xb6\x7d\x80\xc6\x45\x95\x01\xeb\x06"},
    {0x16156e,"\x0f\xb6\x5d\x82\x48\x8b\x05\x3f\xe5\x38"},
    {0x1615d7,"\x84\xdb\x74\x04\x84\xc0\x75\x04\x32\xc0"},
    {0x1865fe,"\x48\x8d\x55\x10\xe8\x69\x7a\xf6\xff\x84"},
    {0x186ba6,"\x4c\x8b\x65\x18\x8b\x74\x24\x5c\x49\x8b"},
    {0x187436,"\x8b\x7c\x24\x54\x48\x8b\x5c\x24\x68\x48"},
    {0x18bc30,"\x48\x8b\xc4\x4c\x89\x40\x18\x48\x89\x50"},
  };
  for (unsigned i=0;i<ARRAYSIZE(anchors);++i)
    if (!spot_bytes(mod+anchors[i].rva,anchors[i].bytes,10)) {
      plog("Alpha v0.5 anchor mismatch at 0x%X",anchors[i].rva);
      return false;
    }
  /* Only the ABI changes. The shared handlers still own all game rules. */
#define FRAME(group,index,name,width) do { \
    GameplayHook *h=&t5_##group##_hooks[index]; \
    h->len=width; h->code=r2_##name; h->end=r2_##name##_end; h->slots=r2_##name##_slots; \
  } while (0)
  FRAME(loadout,0,a5_kit,7);
  FRAME(loadout,1,a5_pool,9);
  FRAME(loadout,2,a5_result,8);
  FRAME(rule,4,a5_aa,7);
  FRAME(rule,7,a5_bl9,6);
  FRAME(rule,13,a5_infantry,5);
  FRAME(rule,24,a5_interest,10);
  FRAME(rule,25,a5_weight,8);
#undef FRAME
#define CHECK_ALPHA5(name) \
  _Static_assert(ARRAYSIZE(t5_##name##_hooks)==ARRAYSIZE(alpha5_##name),"Alpha v0.5 hook count"); \
  if (!alpha_hooks(mod,t5_##name##_hooks,alpha5_##name,ARRAYSIZE(alpha5_##name))) return false
  CHECK_ALPHA5(loadout);
  CHECK_ALPHA5(play);
  CHECK_ALPHA5(rule);
#undef CHECK_ALPHA5
  return true;
}
