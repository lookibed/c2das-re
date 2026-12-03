#define X 1
#define foo _Pragma("message(\"m\")") "X"
#pragma push_macro(foo)
#undef X
#pragma pop_macro("X")
int i = X;
