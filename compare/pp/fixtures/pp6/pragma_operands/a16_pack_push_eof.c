#define foo _Pragma("pack(push)")
#pragma pack(4)
#pragma pack(foo)
#pragma pack(show)
int f;
