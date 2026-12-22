/* The offset idiom through a pointer with no object - null or an integer - in array sizes, a
   typedef, conditions and run-time expressions, beside offsetof: each value is the member's offset
   by the record's layout, as clang folds it (fix queue row 421). */
#include <stddef.h>
#include <stdio.h>

struct SM { int x; int y; };
struct S3 { char a; int b; double c; };
struct IN { int a; short b; };
struct NS { char c; struct IN in; };
struct AR { int h; int a[4]; };
struct EL { int b0; int b; };
struct AS { char c; struct EL a[3]; };
union U { char c; int i; double d; };
struct WU { int k; union U u; };
struct BF { int a : 3; int b : 5; int c; };
struct LD { char c; long double ld; int k; };

static char f_y[(long)&((struct SM *)0)->y + 1];
static char f_int[(int)&((struct SM *)0)->y + 1];
static char f_ul[(unsigned long)&((struct SM *)0)->y + 1];
static char f_void[(long)&((struct SM *)(void *)0)->y + 1];
static char f_null[(long)&((struct SM *)NULL)->y + 1];
static char f_mid[(long)&((struct S3 *)0)->b + 1];
static char f_last[(long)&((struct S3 *)0)->c + 1];
static char f_nested[(long)&((struct NS *)0)->in.b + 1];
static char f_elem[(long)&((struct AR *)0)->a[2] + 1];
static char f_aselem[(long)&((struct AS *)0)->a[2].b + 1];
static char f_union[(long)&((struct WU *)0)->u.d + 1];
static char f_bf[(long)&((struct BF *)0)->c + 1];
static char f_ld[(long)&((struct LD *)0)->k + 1];
static char f_base16[(long)&((struct SM *)16)->y + 1];
static char f_index1[(long)&((struct SM *)0)[1].y + 1];
static char f_diff[(char *)&((struct SM *)0)->y - (char *)0 + 1];
static char f_truth[&((struct SM *)0)->y ? 2 : 3];
static char f_not[!&((struct SM *)0)->x + 1];
static char f_and[(&((struct SM *)0)->y && 1) + 1];
static char f_eq[(&((struct SM *)0)->y == (int *)4) + 1];
static char f_off[offsetof(struct SM, y) + 1];
typedef char t_y[(long)&((struct SM *)0)->y + 1];

static char f_sub[(int *)16 - (int *)8 + 1];
static char f_sub_trunc[(int *)8 - (int *)13 + 4];
static char f_order[((int *)8 < (int *)16) + ((int *)8 >= (int *)8) + 1];

/* conditions ordering and comparing two pointers with no object, in the directed mode clang's
   evaluator folds them in; their differences run at run time only on interp and aot (fix queue
   row 421's note), so they stand in the sizes above */
static void upward(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    int r = 0;
    if ((int *)8 <= (int *)16)
        r += 1;
    if ((int *)8 > (int *)16 || (int *)8 != (int *)16)
        r += 10;
    if ((int *)8 < (int *)16 && (int *)16 >= (int *)16)
        r += 100;
    printf("upward %d %d\n", r, (int *)16 == (int *)8 ? 3 : 4);
}

#define SHOW(a) printf(#a " %d\n", (int)sizeof a - 1)

int main(void) {
    SHOW(f_y); SHOW(f_int); SHOW(f_ul); SHOW(f_void); SHOW(f_null); SHOW(f_mid); SHOW(f_last);
    SHOW(f_nested); SHOW(f_elem); SHOW(f_aselem); SHOW(f_union); SHOW(f_bf); SHOW(f_ld);
    SHOW(f_base16); SHOW(f_index1); SHOW(f_diff); SHOW(f_truth); SHOW(f_not); SHOW(f_and);
    SHOW(f_eq); SHOW(f_off); SHOW(f_sub); SHOW(f_sub_trunc); SHOW(f_order);
    upward();
    printf("t_y %d\n", (int)sizeof(t_y) - 1);
    int r = 0;
    if ((long)&((struct SM *)0)->y)
        r = 1;
    printf("if %d\n", r);
    printf("tq %d\n", (long)&((struct NS *)0)->in.b ? 3 : 4);
    printf("and %d\n", (long)&((struct SM *)16)->y && 1);
    printf("rt %ld %ld %ld\n", (long)&((struct SM *)0)->y, (long)&((struct AS *)0)->a[2].b, (long)((char *)&((struct SM *)0)->y - (char *)0));
    if ((int *)8 <= (int *)16 && (int *)16 == (int *)16)
        r += 2;
    printf("if2 %d\n", r);
    printf("off %ld %ld\n", (long)offsetof(struct AS, a[2].b), (long)__builtin_offsetof(struct SM, y));
    return 0;
}
