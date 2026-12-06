#define foo 4 _Pragma("pack(push)")
#pragma pack(foo)
struct S { char c; int i; };
