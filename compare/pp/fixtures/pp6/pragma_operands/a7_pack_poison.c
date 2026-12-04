#define foo _Pragma("GCC poison x")
#pragma pack(foo)
int x;
