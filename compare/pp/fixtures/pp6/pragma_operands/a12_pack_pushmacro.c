#define X 1
#define foo _Pragma("push_macro(\"X\")")
#pragma pack(foo)
#undef X
#pragma pop_macro("X")
int f = X;
