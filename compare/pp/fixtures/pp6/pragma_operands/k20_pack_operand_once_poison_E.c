#define foo _Pragma("GCC poison x") 4
#pragma pack(foo)
struct S { char c; int x; };
