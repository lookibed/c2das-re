#define foo "e" _Pragma("pack(2)")
#pragma GCC error foo
int i;
