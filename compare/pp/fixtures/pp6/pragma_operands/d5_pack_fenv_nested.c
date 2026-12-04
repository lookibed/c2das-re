#define bar _Pragma("whatever 1")
#define foo _Pragma("STDC FENV_ROUND bar")
#pragma pack(foo)
int i;
