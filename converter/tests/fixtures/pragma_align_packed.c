#include <stdio.h>
#include <stddef.h>
#define P packed
#pragma align=P
struct S { char a; int b; };
#pragma align=reset
_Pragma("align=packed")
struct T { char a; int b; };
#pragma align=natural
struct U { char a; int b; };
#pragma align=reset
#pragma align=reset
struct V { char a; int b; };
int main(void) { int v = (int)sizeof(struct S) * 10 + (int)offsetof(struct S, b); printf("%d\n", v); return v; }
