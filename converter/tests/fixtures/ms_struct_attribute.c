#include <stdio.h>
/* the ms_struct attribute before and after a record's body: the native layout (Dumper A refuses
   the attribute; audit probes a8.c, a9.c) */
struct __attribute__((ms_struct)) A { char a : 4; int b : 4; char c; };
struct B { char a : 4; int b : 4; char c; short d : 3; } __attribute__((ms_struct));
struct C { char a : 4; int b : 4; char c; };
int main(void) {
    printf("%d %d %d %d %d\n", (int)sizeof(struct A), (int)_Alignof(struct A), (int)sizeof(struct B), (int)sizeof(struct C), (int)_Alignof(struct B));
    return (int)sizeof(struct A) + (int)sizeof(struct B);
}
