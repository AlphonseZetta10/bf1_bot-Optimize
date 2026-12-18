/* Original client messages and authoritative splash calculation, without a map. */
#include "engine_fixture.h"
#include <stdint.h>
#define AT(T,p,o) (*(T *)((BYTE *)(p)+(o)))
static _Alignas(16) BYTE controller[0x170],owner[0x1db0],explosion[0xb430];
static float origin[4]={12,3,-4,1};
static unsigned seen[4],detonations;

static void leaf(BYTE *site,void *fn) {
    BYTE jump[]={0x48,0xb8,0,0,0,0,0,0,0,0,0xff,0xe0};
    memcpy(jump+2,&fn,sizeof fn);
    DWORD old;
    assert(VirtualProtect(site,sizeof jump,PAGE_EXECUTE_WRITECOPY,&old));
    memcpy(site,jump,sizeof jump);
    assert(FlushInstructionCache(GetCurrentProcess(),site,sizeof jump));
}
static BYTE *local_player(void) { return owner; }
static void detonate(BYTE *entity) { assert(entity==explosion); ++detonations; }
static void message(void *bus,BYTE *m) {
    (void)bus;
    unsigned type=AT(unsigned,m,0xc);
    switch (type) {
    case 0x8c0ff818: ++seen[0]; break; /* UISoldierHitUpdatedMessage */
    case 0x1a1457c2: ++seen[1]; break; /* ClientGameplaySoldierHitMessage */
    case 0x4d16fcca: ++seen[2]; break; /* origin-only update */
    case 0x6d358927: ++seen[3]; assert(AT(BYTE *,m,0x40)==explosion); break;
    default: assert(0);
    }
    assert(!memcmp(m+(type==0x1a1457c2?0x40:0x30),origin,sizeof origin));
}

static void hit_packets(BYTE *game) {
    _Alignas(16) BYTE packet[0x50]={0},receiver[0x58]={0};
    void (*deliver)(void *,void *)=(void *)(game+0x602b630);
    leaf(game+0xc29550,(void *)local_player);
    AT(BYTE *,owner,0x1da8)=controller; AT(BYTE *,receiver,0x50)=controller;
    memcpy(packet+0x20,origin,sizeof origin);
    deliver(receiver,packet);
    assert(!seen[0] && !seen[1] && !seen[2] && !AT(float,controller,0x130));
    packet[0]=1; AT(float,packet,0x30)=.35f;
    deliver(receiver,packet);
    assert(seen[0]==1 && seen[1]==1 && !seen[2]);
    assert(AT(float,controller,0x140)==.35f && !memcmp(controller+0x130,origin,sizeof origin));
    packet[0x38]=1; origin[0]=-8; memcpy(packet+0x20,origin,sizeof origin);
    deliver(receiver,packet);
    assert(seen[0]==1 && seen[1]==1 && seen[2]==1 && !memcmp(controller+0x130,origin,sizeof origin));
}

static void client_explosion(BYTE *game) {
    _Alignas(16) BYTE data[0xd0]={0}; /* Stock HE normal/dud both have SpawnDelay=0. */
    void (*spawn)(void *,void *,void *,void *)=(void *)(game+0x5ea6850);
    leaf(game+0xb9aff0,(void *)detonate); /* Particle/physics world is not mapped. */
    AT(BYTE *,explosion,0x28)=data; explosion[0x18]=8;
    memcpy(explosion+0x40,origin,sizeof origin);
    spawn(explosion,NULL,NULL,NULL); spawn(explosion,NULL,NULL,NULL);
    assert(detonations==1 && seen[3]==1 && (explosion[0xb428]&2));
}

static void splash(BYTE *game) {
    BYTE data[0xd0]={0},target[0x270]={0};
    void *soldier_type[]={game+0x15f0810}, *vehicle_type[]={game+0x15f07f0};
    float (*amount)(void *,void *,void *)=(void *)(game+0x62c5ec0);
    AT(float,data,0xa0)=100;
    AT(void **,target,0)=soldier_type; AT(float,target,0x268)=.5f;
    assert(amount(NULL,data,target)==50);
    AT(float,target,0x268)=0;
    assert(amount(NULL,data,target)==0);
    AT(void **,target,0)=vehicle_type;
    assert(amount(NULL,data,target)==100 && amount(NULL,data,NULL)==100);
}

int main(int argc,char **argv) {
    assert(argc==2);
    BYTE *game=map_engine(argv[1]);
    leaf(game+0x2f8e00,(void *)message); /* Record native messages instead of starting the client event bus. */
    hit_packets(game); client_explosion(game); splash(game);
    UnmapViewOfFile(game);
    puts("PASS original hit payloads, one immediate client explosion event, soldier/vehicle splash branches");
}
