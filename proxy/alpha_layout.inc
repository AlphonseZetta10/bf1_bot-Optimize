/* Verified against MSK 5161504 Alpha, single-player only. Locations belong
   to the MSK module. The shared test5 code owns the gameplay semantics. */
typedef struct {
  unsigned test5, alpha, continuation[3];
  const char *expect; /* NULL if the instruction bytes did not change */
} AlphaSite;

static const AlphaSite alpha_loadout[] = {
  {0xaafa1,0xab481,{0xab488},NULL},
  {0xab4e9,0xab9c9,{0xab9d2,0xabb10},NULL},
  {0xabfec,0xac4cc,{0xac4d4},NULL},
};

static const AlphaSite alpha_play[] = {
  {0xaeb58,0xaf038,{0xaf03d},NULL},
  {0x9de2c,0x9de9c,{0x9dea1},NULL},
  {0xaf696,0xafb76,{0xafb7b},"\xe8\x95\x89\xf8\xff"},
};

static const AlphaSite alpha_rule[] = {
  {0xeb940,0xebe20,{0xebe28},NULL},
  {0xf692f,0xf6e0f,{0xf6e14},NULL},
  {0x1313b6,0x131896,{0x13189e,0x2b88f0},"\xf3\x0f\x5d\x0d\x52\x70\x18\x00"},
  {0x121303,0x1217e3,{0x1217ec,0x121b9f},NULL},
  {0x123dac,0x12428c,{0x7afdb38,0x3f66b0,0x124293},"\x48\x8b\x05\x1d\x24\x2d\x00"},
  {0x617d4,0x61844,{0x61849,0x618b1},NULL},
  {0x121927,0x121e07,{0x121e0c,0x121e24,0x121e3a},NULL},
  {0x123ba4,0x124084,{0x124090},NULL},
  {0x109dfc,0x10a2dc,{0x790ea38,0x10a2e6},"\x48\x8b\x05\x55\x47\x80\x07\x4d\x8b\xc5"},
  {0x109e26,0x10a306,{0x10a30c},NULL},
  {0xec383,0xec863,{0xec86c},NULL},
  {0xe9a48,0xe9f28,{0xe9f2e,0xe9ff0},NULL},
  {0xacc4e,0xad12e,{0xad133},NULL},
  {0xad336,0xad816,{0xad81b,0xad65b},NULL},
  {0xacac2,0xacfa2,{0xab220,0xacfa7},NULL},
  {0xa8f44,0xa9424,{0xa9429,0xa9132},NULL},
  {0xa9314,0xa97f4,{0xa97f9,0xa9581},NULL},
  {0xa9381,0xa9861,{0xa9866,0xa976b},NULL},
  {0xa8070,0xa8550,{0xa8555,0xa84e9},NULL},
  {0x149657,0x149b37,{0x149b3f},NULL},
  {0x14a89b,0x14ad7b,{0x14ad83},NULL},
  {0x15c4f7,0x15ca07,{0x15ca0f},NULL},
  {0x15db3f,0x15e04f,{0x15e05a},NULL},
  {0xaa294,0xaa774,{0xaa77d},NULL},
  {0x148684,0x148b64,{0x149045,0x14970a},NULL},
  {0x14848d,0x14896d,{0x148976},"\xf3\x44\x0f\x10\x1d\x16\xff\x16\x00"},
  {0x14dce2,0x14e1c2,{0x14e1ce},NULL},
};

static bool alpha_hooks(Addr mod, GameplayHook *hooks, const AlphaSite *sites, unsigned count) {
  for (unsigned i=0; i<count; ++i) {
    GameplayHook *h=hooks+i;
    const AlphaSite *s=sites+i;
    if (s->test5!=h->rva) return false;
    const char *bytes=s->expect ? s->expect : h->expect;
    if (!spot_bytes(mod+s->alpha,bytes,h->len)) return false;
    h->rva=s->alpha;
    h->expect=bytes;
    memcpy(h->continuation,s->continuation,sizeof h->continuation);
  }
  return true;
}

/* Called once, before any edits. Even disabled features have to match the
   same Alpha layout so a partial match can never select an older build. */
static bool alpha_layout(Addr mod) {
  /* Alpha refreshes the infantry error scalar and consumes it immediately
     before constructing the two aim offsets. Validate both references. */
  if (!spot_bytes(mod+0x5045f,"\xf3\x0f\x10\x25\xf1\x60\x2f\x00",8) ||
      !spot_bytes(mod+0xe58fc,"\xf3\x0f\x11\x05\x54\x0c\x26\x00",8) ||
      !spot_bytes(mod+0x506a3,"\xf3\x0f\x59\x38",4)) return false;
  static const struct { unsigned rva; const char *bytes; } anchors[] = {
    /* The current infantry candidate, bot index, rejection path and range. */
    {0xe9c16,"\x4c\x8d\xb1\xe0\x96\x8f\x07\x49\xc1\xe7"},
    {0xe9379,"\x48\x8d\x44\x24\x30\x48\x89\x45\x98\x48"},
    {0xe9d97,"\x48\x8b\x46\x28\x89\x55\xaf\x48\x8d\x55"},
    {0xe9ff0,"\x32\xc0\x0f\x28\xb4\x24\xa0\x00\x00\x00"},
    {0xec853,"\xf3\x44\x0f\x11\x64\x24\x20\xe8\xd1\x2e"},
    /* Bound infantry point, submission, deferred-build return and kit role. */
    {0xad7e7,"\x48\x3b\x44\x24\x38\x0f\x85\xdb\x00\x00"},
    {0xad810,"\x48\x05\xb0\x0d\x59\x01\xff\xd0\x44\x8b"},
    {0xad65b,"\x4c\x8b\xac\x24\xf8\x00\x00\x00\x4c\x8b"},
    {0xab220,"\x48\x89\x5c\x24\x20\x55\x56\x57\x41\x54"},
    {0xab4c7,"\x45\x84\xe4\x74\x17\x4c\x8b\x05\xdd\xb1"},
    {0xab4d6,"\x49\x81\xc0\x90\x84\xcf\x00\x49\x8b\xcd"},
    /* MSK registration for BFServerSoldierHealthComponent, saved roles,
       exact soldier checks, private hit record and post-application HP. */
    {0x1c23f7,"\x48\x81\xc1\x80\x55\x58\x01\x48\x8d\x15"},
    {0x109f82,"\x48\x89\x45\x88\x4c\x8b\xf0\xe8\xa2\x22"},
    {0x109fb5,"\x4c\x89\x6d\xb8\xe8\x92\xf9\xff\xff\x33"},
    {0x10a01e,"\x48\x8d\x8b\xb0\x65\xcc\x02\x48\x3b\xc1"},
    {0x10a032,"\x48\x8d\x8b\x08\xc6\xc6\x02\xc6\x45\x80"},
    {0x10a207,"\x4c\x8d\xad\x70\x02\x00\x00\x80\x7d\x80"},
    {0x10a2fb,"\x49\x8b\xce\xe8\xcd\xce\x0d\x00\x0f\x28"},
    {0xec4c7,"\xf3\x41\x0f\x11\x47\x08\x48\x8d\x4d\xac"},
    {0xec509,"\x41\x89\x47\x0c\x0f\xb6\x45\x9d\x41\x88"},
    {0xec85f,"\x41\x88\x47\x10\x42\x80\xbc\x36\x0b\x07"},
    {0x38510,"\x4c\x89\x44\x24\x18\x4c\x89\x4c\x24\x20"},
    {0x61520,"\x48\x89\x5c\x24\x08\x48\x89\x6c\x24\x10"},
    {0x99da0,"\x40\x53\x48\x83\xec\x20\x48\x8b\xd9\x48"},
    {0xa6040,"\x48\x89\x5c\x24\x08\x48\x89\x6c\x24\x10"},
    {0xb0050,"\x40\x53\x56\x57\x48\x81\xec\xb0\x00\x00"},
    {0xb3540,"\x48\x89\x5c\x24\x18\x57\x48\x83\xec\x70"},
    {0xb3df0,"\x48\x89\x5c\x24\x10\x55\x56\x57\x41\x54"},
    {0xef590,"\x40\x53\x48\x83\xec\x20\x48\x81\xc1\xe0"},
    {0x13188c,"\xf3\x41\x0f\x59\xce\xf3\x41\x0f\x59\xc7"},
    {0x14c310,"\x48\x89\x5c\x24\x08\x57\x48\x83\xec\x20"},
  };
  for (unsigned i=0;i<ARRAYSIZE(anchors);++i)
    if (!spot_bytes(mod+anchors[i].rva,anchors[i].bytes,10)) return false;
#define CHECK_ALPHA(name) \
  _Static_assert(ARRAYSIZE(t5_##name##_hooks)==ARRAYSIZE(alpha_##name),"Alpha hook count"); \
  if (!alpha_hooks(mod,t5_##name##_hooks,alpha_##name,ARRAYSIZE(alpha_##name))) return false
  CHECK_ALPHA(loadout);
  CHECK_ALPHA(play);
  CHECK_ALPHA(rule);
#undef CHECK_ALPHA
  return true;
}
