#include <windows.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>

static BYTE *map_engine(const char *path) {
    HANDLE file=CreateFileA(path,GENERIC_READ,FILE_SHARE_READ,NULL,OPEN_EXISTING,0,NULL);
    assert(file!=INVALID_HANDLE_VALUE);
    HANDLE mapping=CreateFileMappingW(file,NULL,PAGE_READONLY|SEC_IMAGE,0,0,NULL);
    assert(mapping);
    BYTE *game=MapViewOfFile(mapping,FILE_MAP_READ,0,0,0);
    assert(game);
    CloseHandle(mapping);
    CloseHandle(file);
    return game;
}
