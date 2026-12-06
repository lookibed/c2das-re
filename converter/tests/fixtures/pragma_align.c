#include <stdio.h>
#include <stddef.h>
#define P packed
#pragma align=P
struct A { char c; char d; };
#pragma align=natural
struct B { char c; int i; };
#pragma align=reset
#pragma align=reset
struct C { char c; int i; };
#pragma pack(2)
#pragma align=reset
struct D { char c; int i; };
#pragma align=packed
#pragma pack(pop)
struct E { char c; double d; };
#pragma align=power
struct F { char c; double d; };
#pragma align=native
#pragma align=reset
#pragma align=reset
#pragma align=bogus
#pragma align=packed x
#pragma align
struct G { char c; int i; };
int main(void) {
    printf("%d %d %d %d %d %d %d\n", (int)sizeof(struct A), (int)sizeof(struct B), (int)offsetof(struct C, i), (int)offsetof(struct D, i),
           (int)offsetof(struct E, d), (int)offsetof(struct F, d), (int)offsetof(struct G, i));
    return (int)sizeof(struct B) + (int)sizeof(struct E);
}
