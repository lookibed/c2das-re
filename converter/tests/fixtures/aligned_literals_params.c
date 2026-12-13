// rows 302 and 312: compound literals, parameters and `typeof` objects an `aligned` typedef or their own
// `aligned` places at 8 or 16 where das places them so - outside a function, or at their type's own
// alignment; each row prints `address % N` of eight objects with odd-sized objects between them
#include <stdio.h>
#include <stdint.h>
typedef struct { char c[8]; } T8 __attribute__((aligned(8)));
typedef struct { char c[16]; } T16 __attribute__((aligned(16)));
typedef struct { char c[32]; } T32 __attribute__((aligned(32)));
typedef struct { char c[64]; } T64 __attribute__((aligned(64)));
typedef int I8 __attribute__((aligned(8)));
typedef int I16 __attribute__((aligned(16)));
typedef int I32 __attribute__((aligned(32)));
typedef int I64 __attribute__((aligned(64)));
typedef long L8 __attribute__((aligned(8)));
typedef short IB __attribute__((aligned));
static void row(const char *what, const void *const *p, int stride, unsigned long n) {
    printf("%s:", what);
    for (int i = 0; i < 8; i++) {
        printf(" %lu", (unsigned long)((uintptr_t)p[i * stride] % n));
    }
    printf("\n");
}
T16 *q16; I16 gi16;
const void *gl8[16] = {&(I8){1}, (char[3]){0}, &(I8){2}, (char[3]){1}, &(I8){3}, (char[3]){2}, &(I8){4}, (char[3]){3}, &(I8){5}, (char[3]){4}, &(I8){6}, (char[3]){5}, &(I8){7}, (char[3]){6}, &(I8){8}, (char[3]){7}};
const void *gl16[16] = {&(I16){1}, (char[3]){0}, &(I16){2}, (char[3]){1}, &(I16){3}, (char[3]){2}, &(I16){4}, (char[3]){3}, &(I16){5}, (char[3]){4}, &(I16){6}, (char[3]){5}, &(I16){7}, (char[3]){6}, &(I16){8}, (char[3]){7}};
const void *glt8[16] = {&(T8){1}, (char[3]){0}, &(T8){2}, (char[3]){1}, &(T8){3}, (char[3]){2}, &(T8){4}, (char[3]){3}, &(T8){5}, (char[3]){4}, &(T8){6}, (char[3]){5}, &(T8){7}, (char[3]){6}, &(T8){8}, (char[3]){7}};
const void *glt16[16] = {&(T16){1}, (char[3]){0}, &(T16){2}, (char[3]){1}, &(T16){3}, (char[3]){2}, &(T16){4}, (char[3]){3}, &(T16){5}, (char[3]){4}, &(T16){6}, (char[3]){5}, &(T16){7}, (char[3]){6}, &(T16){8}, (char[3]){7}};
const void *glb[16] = {&(IB){1}, (char[3]){0}, &(IB){2}, (char[3]){1}, &(IB){3}, (char[3]){2}, &(IB){4}, (char[3]){3}, &(IB){5}, (char[3]){4}, &(IB){6}, (char[3]){5}, &(IB){7}, (char[3]){6}, &(IB){8}, (char[3]){7}};
const void *gla8[16] = {(T8[2]){{{0}}}, (char[3]){0}, (T8[2]){{{1}}}, (char[3]){1}, (T8[2]){{{2}}}, (char[3]){2}, (T8[2]){{{3}}}, (char[3]){3}, (T8[2]){{{4}}}, (char[3]){4}, (T8[2]){{{5}}}, (char[3]){5}, (T8[2]){{{6}}}, (char[3]){6}, (T8[2]){{{7}}}, (char[3]){7}};
static void block_l8(void) {
    char f1 = 1; const void *p[16] = {&(L8){1}, (char[3]){0}, &(L8){2}, (char[3]){1}, &(L8){3}, (char[3]){2}, &(L8){4}, (char[3]){3}, &(L8){5}, (char[3]){4}, &(L8){6}, (char[3]){5}, &(L8){7}, (char[3]){6}, &(L8){8}, (char[3]){7}};
    row("block compound literal L8 8", p, 2, 8);
    if (f1 == 9) row("x", p, 1, 1);
}
static const void *param_l8_p[8];
static void param_l8(L8 v, int k) { char f3[3] = {1}; param_l8_p[k] = &v; if (k == 7 && f3[0]) row("parameter typedef long 8", param_l8_p, 1, 8); }
static const void *param_own_l8_p[8];
static void param_own_l8(long v __attribute__((aligned(8))), int k) { char f3[3] = {1}; param_own_l8_p[k] = &v; if (k == 7 && f3[0]) row("parameter own long 8", param_own_l8_p, 1, 8); }
char gy8_f1_0; char gy8_f3_0[3]; __typeof__(I8) gy8_0;
char gy8_f1_1; char gy8_f3_1[3]; __typeof__(I8) gy8_1;
char gy8_f1_2; char gy8_f3_2[3]; __typeof__(I8) gy8_2;
char gy8_f1_3; char gy8_f3_3[3]; __typeof__(I8) gy8_3;
char gy8_f1_4; char gy8_f3_4[3]; __typeof__(I8) gy8_4;
char gy8_f1_5; char gy8_f3_5[3]; __typeof__(I8) gy8_5;
char gy8_f1_6; char gy8_f3_6[3]; __typeof__(I8) gy8_6;
char gy8_f1_7; char gy8_f3_7[3]; __typeof__(I8) gy8_7;
static const void *gy8_a[8];
char gy16_f1_0; char gy16_f3_0[3]; __typeof__(I16) gy16_0;
char gy16_f1_1; char gy16_f3_1[3]; __typeof__(I16) gy16_1;
char gy16_f1_2; char gy16_f3_2[3]; __typeof__(I16) gy16_2;
char gy16_f1_3; char gy16_f3_3[3]; __typeof__(I16) gy16_3;
char gy16_f1_4; char gy16_f3_4[3]; __typeof__(I16) gy16_4;
char gy16_f1_5; char gy16_f3_5[3]; __typeof__(I16) gy16_5;
char gy16_f1_6; char gy16_f3_6[3]; __typeof__(I16) gy16_6;
char gy16_f1_7; char gy16_f3_7[3]; __typeof__(I16) gy16_7;
static const void *gy16_a[8];
char gyd16_f1_0; char gyd16_f3_0[3]; __typeof__(*q16) gyd16_0;
char gyd16_f1_1; char gyd16_f3_1[3]; __typeof__(*q16) gyd16_1;
char gyd16_f1_2; char gyd16_f3_2[3]; __typeof__(*q16) gyd16_2;
char gyd16_f1_3; char gyd16_f3_3[3]; __typeof__(*q16) gyd16_3;
char gyd16_f1_4; char gyd16_f3_4[3]; __typeof__(*q16) gyd16_4;
char gyd16_f1_5; char gyd16_f3_5[3]; __typeof__(*q16) gyd16_5;
char gyd16_f1_6; char gyd16_f3_6[3]; __typeof__(*q16) gyd16_6;
char gyd16_f1_7; char gyd16_f3_7[3]; __typeof__(*q16) gyd16_7;
static const void *gyd16_a[8];
char gye16_f1_0; char gye16_f3_0[3]; __typeof__(gi16) gye16_0;
char gye16_f1_1; char gye16_f3_1[3]; __typeof__(gi16) gye16_1;
char gye16_f1_2; char gye16_f3_2[3]; __typeof__(gi16) gye16_2;
char gye16_f1_3; char gye16_f3_3[3]; __typeof__(gi16) gye16_3;
char gye16_f1_4; char gye16_f3_4[3]; __typeof__(gi16) gye16_4;
char gye16_f1_5; char gye16_f3_5[3]; __typeof__(gi16) gye16_5;
char gye16_f1_6; char gye16_f3_6[3]; __typeof__(gi16) gye16_6;
char gye16_f1_7; char gye16_f3_7[3]; __typeof__(gi16) gye16_7;
static const void *gye16_a[8];
static char gys16_f1_0; static char gys16_f3_0[3]; static __typeof__(I16) gys16_0;
static char gys16_f1_1; static char gys16_f3_1[3]; static __typeof__(I16) gys16_1;
static char gys16_f1_2; static char gys16_f3_2[3]; static __typeof__(I16) gys16_2;
static char gys16_f1_3; static char gys16_f3_3[3]; static __typeof__(I16) gys16_3;
static char gys16_f1_4; static char gys16_f3_4[3]; static __typeof__(I16) gys16_4;
static char gys16_f1_5; static char gys16_f3_5[3]; static __typeof__(I16) gys16_5;
static char gys16_f1_6; static char gys16_f3_6[3]; static __typeof__(I16) gys16_6;
static char gys16_f1_7; static char gys16_f3_7[3]; static __typeof__(I16) gys16_7;
static const void *gys16_a[8];
typedef __typeof__(I16) TY16;
char gyt16_f1_0; char gyt16_f3_0[3]; TY16 gyt16_0;
char gyt16_f1_1; char gyt16_f3_1[3]; TY16 gyt16_1;
char gyt16_f1_2; char gyt16_f3_2[3]; TY16 gyt16_2;
char gyt16_f1_3; char gyt16_f3_3[3]; TY16 gyt16_3;
char gyt16_f1_4; char gyt16_f3_4[3]; TY16 gyt16_4;
char gyt16_f1_5; char gyt16_f3_5[3]; TY16 gyt16_5;
char gyt16_f1_6; char gyt16_f3_6[3]; TY16 gyt16_6;
char gyt16_f1_7; char gyt16_f3_7[3]; TY16 gyt16_7;
static const void *gyt16_a[8];
static void block_static_typeof(void) {
    static char f1_0; static char f3_0[3]; static __typeof__(*q16) s0;
    static char f1_1; static char f3_1[3]; static __typeof__(*q16) s1;
    static char f1_2; static char f3_2[3]; static __typeof__(*q16) s2;
    static char f1_3; static char f3_3[3]; static __typeof__(*q16) s3;
    static char f1_4; static char f3_4[3]; static __typeof__(*q16) s4;
    static char f1_5; static char f3_5[3]; static __typeof__(*q16) s5;
    static char f1_6; static char f3_6[3]; static __typeof__(*q16) s6;
    static char f1_7; static char f3_7[3]; static __typeof__(*q16) s7;
    const void *a[8] = {&s0, &s1, &s2, &s3, &s4, &s5, &s6, &s7}; row("block static typeof dereference T16", a, 1, 16);
}
static void local_typeof_l8(void) {
    char f1_0 = 0; char f3_0[3] = {f1_0}; __typeof__(L8) l0;
    char f1_1 = 1; char f3_1[3] = {f1_1}; __typeof__(L8) l1;
    char f1_2 = 2; char f3_2[3] = {f1_2}; __typeof__(L8) l2;
    char f1_3 = 3; char f3_3[3] = {f1_3}; __typeof__(L8) l3;
    char f1_4 = 4; char f3_4[3] = {f1_4}; __typeof__(L8) l4;
    char f1_5 = 5; char f3_5[3] = {f1_5}; __typeof__(L8) l5;
    char f1_6 = 6; char f3_6[3] = {f1_6}; __typeof__(L8) l6;
    char f1_7 = 7; char f3_7[3] = {f1_7}; __typeof__(L8) l7;
    const void *a[8] = {&l0, &l1, &l2, &l3, &l4, &l5, &l6, &l7}; row("local typeof typedef long 8", a, 1, 8);
    if (f3_7[0] == 99) row("x", a, 1, 1);
}
int main(void) {
    row("file compound literal I8 8", gl8, 2, 8);
    row("file compound literal I16 16", gl16, 2, 16);
    row("file compound literal T8 8", glt8, 2, 8);
    row("file compound literal T16 16", glt16, 2, 16);
    row("file compound literal IB 16", glb, 2, 16);
    row("file compound literal array of T8 8", gla8, 2, 8);
    block_l8();
    for (int k = 0; k < 8; k++) param_l8(k, k);
    for (int k = 0; k < 8; k++) param_own_l8(k, k);
    { const void *a[8] = {&gy8_0, &gy8_1, &gy8_2, &gy8_3, &gy8_4, &gy8_5, &gy8_6, &gy8_7}; row("file typeof typedef int 8", a, 1, 8); }
    { const void *a[8] = {&gy16_0, &gy16_1, &gy16_2, &gy16_3, &gy16_4, &gy16_5, &gy16_6, &gy16_7}; row("file typeof typedef int 16", a, 1, 16); }
    { const void *a[8] = {&gyd16_0, &gyd16_1, &gyd16_2, &gyd16_3, &gyd16_4, &gyd16_5, &gyd16_6, &gyd16_7}; row("file typeof dereference T16", a, 1, 16); }
    { const void *a[8] = {&gye16_0, &gye16_1, &gye16_2, &gye16_3, &gye16_4, &gye16_5, &gye16_6, &gye16_7}; row("file typeof expression I16", a, 1, 16); }
    { const void *a[8] = {&gys16_0, &gys16_1, &gys16_2, &gys16_3, &gys16_4, &gys16_5, &gys16_6, &gys16_7}; row("file static typeof typedef int 16", a, 1, 16); }
    { const void *a[8] = {&gyt16_0, &gyt16_1, &gyt16_2, &gyt16_3, &gyt16_4, &gyt16_5, &gyt16_6, &gyt16_7}; row("file typedef of typeof int 16", a, 1, 16); }
    block_static_typeof();
    local_typeof_l8();
    return 0;
}
