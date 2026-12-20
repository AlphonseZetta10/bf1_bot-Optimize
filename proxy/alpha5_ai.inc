/* MSK 5161504 Alpha v0.5. The five groups no longer have a common
   displacement. Keep the Test 5 key for tuning, relocate only verified
   instructions and leave the original shared constant pool read-only. */
static const struct {
  unsigned key, site, len;
  const char *expect, *repl;
} alpha5_rows[] = {
  {0x0f6aad,0x1321dd,7,"\x0f\x2f\x3d\x0c\x0f\x1f\x00","\x0f\x2f\x3d\x10\x0f\x1f\x00"},
  {0x0f6d72,0x1324a2,8,"\xf3\x0f\x10\x35\x42\x0c\x1f\x00","\xf3\x0f\x10\x35\x4a\x0c\x1f\x00"},
  {0x0f6e30,0x132560,8,"\xf3\x0f\x10\x05\xcc\x0a\x1f\x00","\xf3\x0f\x10\x05\x2c\x08\x1f\x00"},
  {0x0f6e26,0x132556,8,"\xf3\x0f\x10\x05\xde\x09\x1f\x00","\xf3\x0f\x10\x05\x96\x07\x1f\x00"},
  {0x0f6e0c,0x13253c,0,NULL,NULL},
  {0x0f6b36,0x132266,0,NULL,NULL},
  {0x0f67ca,0x131efa,0,NULL,NULL},
  {0x0f6a78,0x1321a8,0,NULL,NULL},
  {0x0f7202,0x132932,0,NULL,NULL},
  {0x0f42e8,0x12fa28,8,"\xf3\x0f\x10\x05\x34\x37\x1f\x00","\xf3\x0f\x10\x05\x3c\x37\x1f\x00"},
  {0x0f4326,0x12fa66,8,"\xf3\x0f\x10\x0d\x02\x36\x1f\x00","\xf3\x0f\x10\x0d\x36\x36\x1f\x00"},
  {0x0f4293,0x12f9d4,7,"\x0f\x2f\x05\x95\x35\x1f\x00","\x0f\x2f\x05\x45\x36\x1f\x00"},
  {0x0f4313,0x12fa53,0,NULL,NULL},
  {0x0f4e25,0x13055f,0,NULL,NULL},
  {0x14db0f,0x18bc0f,0,NULL,NULL},
  {0x14d8e6,0x18b9e6,0,NULL,NULL},
  {0x14c2b9,0x18a3dd,0,NULL,NULL},
  {0x14c256,0x18a385,0,NULL,NULL},
  {0x14c3fc,0x18a51b,0,NULL,NULL},
  {0x14c9d2,0x18aadb,6,"\x41\xbc\x08\x00\x00\x00","\x41\xbc\x01\x00\x00\x00"},
  {0x14c9da,0x18aae4,0,NULL,NULL},
  {0x14d89e,0x18b99e,0,NULL,NULL},
  {0x14e187,0x18c287,0,NULL,NULL},
  {0x1483bd,0x1863f3,0,NULL,NULL},
  {0x14867c,0x1866c1,8,"\x3b\xcf\x0f\x87\x6d\x0d\x00\x00","\x83\xf9\x02\x77\x29\x66\x66\x90"},
  {0x121d6b,0x15f52b,0,NULL,NULL},
  {0x1223ec,0x15fbae,0,NULL,NULL},
  {0x0e4084,0x11e964,0,NULL,NULL},
  {0x0f9a82,0x1351b8,8,"\xf3\x0f\x10\x0d\xc4\xda\x1e\x00","\xf3\x0f\x10\x0d\xd0\xda\x1e\x00"},
  {0x0f9aa4,0x135218,7,"\x0f\x2f\x05\x85\xda\x1e\x00","\x0f\x2f\x05\x71\xda\x1e\x00"},
  {0x0f9aab,0x13521f,2,"\x76\x0a","\x72\x0a"},
  {0x0f9e24,0x13558f,0,NULL,NULL},
  {0x0fac18,0x136403,0,NULL,NULL},
  {0x0f84ae,0x133bde,7,"\x0f\x2f\x0d\x4b\xf1\x1e\x00","\x0f\x2f\x0d\x2b\xf1\x1e\x00"},
  {0x0f8598,0x133cc8,0,NULL,NULL},
  {0x0f84bb,0x133beb,8,"\xf3\x0f\x10\x05\xb9\xf3\x1e\x00","\xf3\x0f\x10\x05\xd5\x00\x00\x00"},
};

static bool alpha5_row(PATCH *p) {
  for (unsigned i=0;i<ARRAYSIZE(alpha5_rows);++i) {
    if (alpha5_rows[i].key!=p->rva) continue;
    p->rva=alpha5_rows[i].site;
    if (alpha5_rows[i].len) {
      p->len=alpha5_rows[i].len;
      memcpy(p->expect,alpha5_rows[i].expect,p->len);
      memcpy(p->repl,alpha5_rows[i].repl,p->len);
    }
    return true;
  }
  return false;
}

/* Slots in post-return alignment padding and the constants read by ROW. */
static DWORD test5_data_site(DWORD site, DWORD shift) {
  if (!alpha5) return site+(alpha_ai ? shift : 0);
  switch (site) {
    case 0xf6704: return 0x131e34;
    case 0xf6708: return 0x131e38;
    case 0xf7288: return 0x1329b8;
    case 0xf728c: return 0x1329bc;
    case 0xf7f98: return 0x1337a8;
    case 0xf7f9c: return 0x1337ac;
    case 0xf8078: return 0x133a74;
    case 0xf807c: return 0x133a78;
    case 0x2b721c: return 0x322c90;
    case 0x2b727c: return 0x322cf4;
    case 0x2b7298: return 0x322d10;
    case 0x2b7310: return 0x322d94;
    case 0x2b74dc: return 0x323020;
    case 0x2b755c: return 0x3230a4;
    case 0x2b75a0: return 0x3230f4;
    case 0x2b761c: return 0x32316c;
    default: return 0;
  }
}
