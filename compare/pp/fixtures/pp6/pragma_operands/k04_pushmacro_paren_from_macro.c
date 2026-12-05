#define X 1
#define P ("X")
#pragma push_macro P
#undef X
#pragma pop_macro("X")
int i = X;
