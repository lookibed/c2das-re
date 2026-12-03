#define foo _Pragma("message(\"m\")")
#pragma GCC poison foo
int foo;
