// rows 302 and 312: compound literals, parameters and `typeof` objects an `aligned` typedef or their own
// `aligned` places at 8 or 16 where das places them so - outside a function, or at their type's own
// alignment - a `typeof` of an expression among them (row 316), and ones whose expression converts to
// `int`, aligned 4; each row prints `address % N` of eight objects with odd-sized objects between them;
// past them block literals read only as values and literals in unevaluated operands, no object placed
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
I16 *pi16; int gc16; I16 f16(void); I32 *pi32;
static char gxc_f1_0; static char gxc_f3_0[3]; static __typeof__((I16)0) gxc_0; static char gxc_f1_1; static char gxc_f3_1[3]; static __typeof__((I16)0) gxc_1; static char gxc_f1_2; static char gxc_f3_2[3]; static __typeof__((I16)0) gxc_2; static char gxc_f1_3; static char gxc_f3_3[3]; static __typeof__((I16)0) gxc_3;
static char gxc_f1_4; static char gxc_f3_4[3]; static __typeof__((I16)0) gxc_4; static char gxc_f1_5; static char gxc_f3_5[3]; static __typeof__((I16)0) gxc_5; static char gxc_f1_6; static char gxc_f3_6[3]; static __typeof__((I16)0) gxc_6; static char gxc_f1_7; static char gxc_f3_7[3]; static __typeof__((I16)0) gxc_7;
static char gxk_f1_0; static char gxk_f3_0[3]; static __typeof__(f16()) gxk_0; static char gxk_f1_1; static char gxk_f3_1[3]; static __typeof__(f16()) gxk_1; static char gxk_f1_2; static char gxk_f3_2[3]; static __typeof__(f16()) gxk_2; static char gxk_f1_3; static char gxk_f3_3[3]; static __typeof__(f16()) gxk_3;
static char gxk_f1_4; static char gxk_f3_4[3]; static __typeof__(f16()) gxk_4; static char gxk_f1_5; static char gxk_f3_5[3]; static __typeof__(f16()) gxk_5; static char gxk_f1_6; static char gxk_f3_6[3]; static __typeof__(f16()) gxk_6; static char gxk_f1_7; static char gxk_f3_7[3]; static __typeof__(f16()) gxk_7;
static char gxm_f1_0; static char gxm_f3_0[3]; static __typeof__((0, *pi16)) gxm_0; static char gxm_f1_1; static char gxm_f3_1[3]; static __typeof__((0, *pi16)) gxm_1; static char gxm_f1_2; static char gxm_f3_2[3]; static __typeof__((0, *pi16)) gxm_2; static char gxm_f1_3; static char gxm_f3_3[3]; static __typeof__((0, *pi16)) gxm_3;
static char gxm_f1_4; static char gxm_f3_4[3]; static __typeof__((0, *pi16)) gxm_4; static char gxm_f1_5; static char gxm_f3_5[3]; static __typeof__((0, *pi16)) gxm_5; static char gxm_f1_6; static char gxm_f3_6[3]; static __typeof__((0, *pi16)) gxm_6; static char gxm_f1_7; static char gxm_f3_7[3]; static __typeof__((0, *pi16)) gxm_7;
static char gxo_f1_0; static char gxo_f3_0[3]; static __typeof__(gc16 ? *pi16 : *pi16) gxo_0; static char gxo_f1_1; static char gxo_f3_1[3]; static __typeof__(gc16 ? *pi16 : *pi16) gxo_1; static char gxo_f1_2; static char gxo_f3_2[3]; static __typeof__(gc16 ? *pi16 : *pi16) gxo_2; static char gxo_f1_3; static char gxo_f3_3[3]; static __typeof__(gc16 ? *pi16 : *pi16) gxo_3;
static char gxo_f1_4; static char gxo_f3_4[3]; static __typeof__(gc16 ? *pi16 : *pi16) gxo_4; static char gxo_f1_5; static char gxo_f3_5[3]; static __typeof__(gc16 ? *pi16 : *pi16) gxo_5; static char gxo_f1_6; static char gxo_f3_6[3]; static __typeof__(gc16 ? *pi16 : *pi16) gxo_6; static char gxo_f1_7; static char gxo_f3_7[3]; static __typeof__(gc16 ? *pi16 : *pi16) gxo_7;
static char gxx_f1_0; static char gxx_f3_0[3]; static __typeof__(pi16[0]) gxx_0; static char gxx_f1_1; static char gxx_f3_1[3]; static __typeof__(pi16[0]) gxx_1; static char gxx_f1_2; static char gxx_f3_2[3]; static __typeof__(pi16[0]) gxx_2; static char gxx_f1_3; static char gxx_f3_3[3]; static __typeof__(pi16[0]) gxx_3;
static char gxx_f1_4; static char gxx_f3_4[3]; static __typeof__(pi16[0]) gxx_4; static char gxx_f1_5; static char gxx_f3_5[3]; static __typeof__(pi16[0]) gxx_5; static char gxx_f1_6; static char gxx_f3_6[3]; static __typeof__(pi16[0]) gxx_6; static char gxx_f1_7; static char gxx_f3_7[3]; static __typeof__(pi16[0]) gxx_7;
static char gxs_f1_0; static char gxs_f3_0[3]; static __typeof__((*pi16 = 0)) gxs_0; static char gxs_f1_1; static char gxs_f3_1[3]; static __typeof__((*pi16 = 0)) gxs_1; static char gxs_f1_2; static char gxs_f3_2[3]; static __typeof__((*pi16 = 0)) gxs_2; static char gxs_f1_3; static char gxs_f3_3[3]; static __typeof__((*pi16 = 0)) gxs_3;
static char gxs_f1_4; static char gxs_f3_4[3]; static __typeof__((*pi16 = 0)) gxs_4; static char gxs_f1_5; static char gxs_f3_5[3]; static __typeof__((*pi16 = 0)) gxs_5; static char gxs_f1_6; static char gxs_f3_6[3]; static __typeof__((*pi16 = 0)) gxs_6; static char gxs_f1_7; static char gxs_f3_7[3]; static __typeof__((*pi16 = 0)) gxs_7;
static char gxp_f1_0; static char gxp_f3_0[3]; static __typeof__(*(__typeof__(*pi16) *)0) gxp_0; static char gxp_f1_1; static char gxp_f3_1[3]; static __typeof__(*(__typeof__(*pi16) *)0) gxp_1; static char gxp_f1_2; static char gxp_f3_2[3]; static __typeof__(*(__typeof__(*pi16) *)0) gxp_2; static char gxp_f1_3; static char gxp_f3_3[3]; static __typeof__(*(__typeof__(*pi16) *)0) gxp_3;
static char gxp_f1_4; static char gxp_f3_4[3]; static __typeof__(*(__typeof__(*pi16) *)0) gxp_4; static char gxp_f1_5; static char gxp_f3_5[3]; static __typeof__(*(__typeof__(*pi16) *)0) gxp_5; static char gxp_f1_6; static char gxp_f3_6[3]; static __typeof__(*(__typeof__(*pi16) *)0) gxp_6; static char gxp_f1_7; static char gxp_f3_7[3]; static __typeof__(*(__typeof__(*pi16) *)0) gxp_7;
static char gxa_f1_0; static char gxa_f3_0[3]; static __typeof__(*pi32 + 0) gxa_0; static char gxa_f1_1; static char gxa_f3_1[3]; static __typeof__(*pi32 + 0) gxa_1; static char gxa_f1_2; static char gxa_f3_2[3]; static __typeof__(*pi32 + 0) gxa_2; static char gxa_f1_3; static char gxa_f3_3[3]; static __typeof__(*pi32 + 0) gxa_3;
static char gxa_f1_4; static char gxa_f3_4[3]; static __typeof__(*pi32 + 0) gxa_4; static char gxa_f1_5; static char gxa_f3_5[3]; static __typeof__(*pi32 + 0) gxa_5; static char gxa_f1_6; static char gxa_f3_6[3]; static __typeof__(*pi32 + 0) gxa_6; static char gxa_f1_7; static char gxa_f3_7[3]; static __typeof__(*pi32 + 0) gxa_7;
static char gxi_f1_0; static char gxi_f3_0[3]; static __typeof__((int)*pi32) gxi_0; static char gxi_f1_1; static char gxi_f3_1[3]; static __typeof__((int)*pi32) gxi_1; static char gxi_f1_2; static char gxi_f3_2[3]; static __typeof__((int)*pi32) gxi_2; static char gxi_f1_3; static char gxi_f3_3[3]; static __typeof__((int)*pi32) gxi_3;
static char gxi_f1_4; static char gxi_f3_4[3]; static __typeof__((int)*pi32) gxi_4; static char gxi_f1_5; static char gxi_f3_5[3]; static __typeof__((int)*pi32) gxi_5; static char gxi_f1_6; static char gxi_f3_6[3]; static __typeof__((int)*pi32) gxi_6; static char gxi_f1_7; static char gxi_f3_7[3]; static __typeof__((int)*pi32) gxi_7;
static void local_typeof_cast_l8(void) {
    char f1_0 = 0; char f3_0[3] = {f1_0}; __typeof__((L8)0) l0; char f1_1 = 1; char f3_1[3] = {f1_1}; __typeof__((L8)0) l1; char f1_2 = 2; char f3_2[3] = {f1_2}; __typeof__((L8)0) l2; char f1_3 = 3; char f3_3[3] = {f1_3}; __typeof__((L8)0) l3;
    char f1_4 = 4; char f3_4[3] = {f1_4}; __typeof__((L8)0) l4; char f1_5 = 5; char f3_5[3] = {f1_5}; __typeof__((L8)0) l5; char f1_6 = 6; char f3_6[3] = {f1_6}; __typeof__((L8)0) l6; char f1_7 = 7; char f3_7[3] = {f1_7}; __typeof__((L8)0) l7;
    const void *a[8] = {&l0, &l1, &l2, &l3, &l4, &l5, &l6, &l7}; row("local typeof cast L8 8", a, 1, 8);
    if (f3_7[0] == 99) row("x", a, 1, 1);
}
static char gxu_f1_0; static char gxu_f3_0[3]; static __typeof__(+*pi16) gxu_0; static char gxu_f1_1; static char gxu_f3_1[3]; static __typeof__(+*pi16) gxu_1; static char gxu_f1_2; static char gxu_f3_2[3]; static __typeof__(+*pi16) gxu_2; static char gxu_f1_3; static char gxu_f3_3[3]; static __typeof__(+*pi16) gxu_3;
static char gxu_f1_4; static char gxu_f3_4[3]; static __typeof__(+*pi16) gxu_4; static char gxu_f1_5; static char gxu_f3_5[3]; static __typeof__(+*pi16) gxu_5; static char gxu_f1_6; static char gxu_f3_6[3]; static __typeof__(+*pi16) gxu_6; static char gxu_f1_7; static char gxu_f3_7[3]; static __typeof__(+*pi16) gxu_7;
static char gxn_f1_0; static char gxn_f3_0[3]; static __typeof__((*pi16)++) gxn_0; static char gxn_f1_1; static char gxn_f3_1[3]; static __typeof__((*pi16)++) gxn_1; static char gxn_f1_2; static char gxn_f3_2[3]; static __typeof__((*pi16)++) gxn_2; static char gxn_f1_3; static char gxn_f3_3[3]; static __typeof__((*pi16)++) gxn_3;
static char gxn_f1_4; static char gxn_f3_4[3]; static __typeof__((*pi16)++) gxn_4; static char gxn_f1_5; static char gxn_f3_5[3]; static __typeof__((*pi16)++) gxn_5; static char gxn_f1_6; static char gxn_f3_6[3]; static __typeof__((*pi16)++) gxn_6; static char gxn_f1_7; static char gxn_f3_7[3]; static __typeof__((*pi16)++) gxn_7;
static char gxd_f1_0; static char gxd_f3_0[3]; static __typeof__(*pi16 + *pi16) gxd_0; static char gxd_f1_1; static char gxd_f3_1[3]; static __typeof__(*pi16 + *pi16) gxd_1; static char gxd_f1_2; static char gxd_f3_2[3]; static __typeof__(*pi16 + *pi16) gxd_2; static char gxd_f1_3; static char gxd_f3_3[3]; static __typeof__(*pi16 + *pi16) gxd_3;
static char gxd_f1_4; static char gxd_f3_4[3]; static __typeof__(*pi16 + *pi16) gxd_4; static char gxd_f1_5; static char gxd_f3_5[3]; static __typeof__(*pi16 + *pi16) gxd_5; static char gxd_f1_6; static char gxd_f3_6[3]; static __typeof__(*pi16 + *pi16) gxd_6; static char gxd_f1_7; static char gxd_f3_7[3]; static __typeof__(*pi16 + *pi16) gxd_7;
static char gxh_f1_0; static char gxh_f3_0[3]; static __typeof__(*pi16 << 1) gxh_0; static char gxh_f1_1; static char gxh_f3_1[3]; static __typeof__(*pi16 << 1) gxh_1; static char gxh_f1_2; static char gxh_f3_2[3]; static __typeof__(*pi16 << 1) gxh_2; static char gxh_f1_3; static char gxh_f3_3[3]; static __typeof__(*pi16 << 1) gxh_3;
static char gxh_f1_4; static char gxh_f3_4[3]; static __typeof__(*pi16 << 1) gxh_4; static char gxh_f1_5; static char gxh_f3_5[3]; static __typeof__(*pi16 << 1) gxh_5; static char gxh_f1_6; static char gxh_f3_6[3]; static __typeof__(*pi16 << 1) gxh_6; static char gxh_f1_7; static char gxh_f3_7[3]; static __typeof__(*pi16 << 1) gxh_7;
static char gxl_f1_0; static char gxl_f3_0[3]; static __typeof__(!*pi32) gxl_0; static char gxl_f1_1; static char gxl_f3_1[3]; static __typeof__(!*pi32) gxl_1; static char gxl_f1_2; static char gxl_f3_2[3]; static __typeof__(!*pi32) gxl_2; static char gxl_f1_3; static char gxl_f3_3[3]; static __typeof__(!*pi32) gxl_3;
static char gxl_f1_4; static char gxl_f3_4[3]; static __typeof__(!*pi32) gxl_4; static char gxl_f1_5; static char gxl_f3_5[3]; static __typeof__(!*pi32) gxl_5; static char gxl_f1_6; static char gxl_f3_6[3]; static __typeof__(!*pi32) gxl_6; static char gxl_f1_7; static char gxl_f3_7[3]; static __typeof__(!*pi32) gxl_7;
static char gxe_f1_0; static char gxe_f3_0[3]; static __typeof__(*pi32 == *pi32) gxe_0; static char gxe_f1_1; static char gxe_f3_1[3]; static __typeof__(*pi32 == *pi32) gxe_1; static char gxe_f1_2; static char gxe_f3_2[3]; static __typeof__(*pi32 == *pi32) gxe_2; static char gxe_f1_3; static char gxe_f3_3[3]; static __typeof__(*pi32 == *pi32) gxe_3;
static char gxe_f1_4; static char gxe_f3_4[3]; static __typeof__(*pi32 == *pi32) gxe_4; static char gxe_f1_5; static char gxe_f3_5[3]; static __typeof__(*pi32 == *pi32) gxe_5; static char gxe_f1_6; static char gxe_f3_6[3]; static __typeof__(*pi32 == *pi32) gxe_6; static char gxe_f1_7; static char gxe_f3_7[3]; static __typeof__(*pi32 == *pi32) gxe_7;
static char gxb_f1_0; static char gxb_f3_0[3]; static __typeof__(1 << *pi32) gxb_0; static char gxb_f1_1; static char gxb_f3_1[3]; static __typeof__(1 << *pi32) gxb_1; static char gxb_f1_2; static char gxb_f3_2[3]; static __typeof__(1 << *pi32) gxb_2; static char gxb_f1_3; static char gxb_f3_3[3]; static __typeof__(1 << *pi32) gxb_3;
static char gxb_f1_4; static char gxb_f3_4[3]; static __typeof__(1 << *pi32) gxb_4; static char gxb_f1_5; static char gxb_f3_5[3]; static __typeof__(1 << *pi32) gxb_5; static char gxb_f1_6; static char gxb_f3_6[3]; static __typeof__(1 << *pi32) gxb_6; static char gxb_f1_7; static char gxb_f3_7[3]; static __typeof__(1 << *pi32) gxb_7;
typedef I16 A16; typedef I16 B16; A16 *pa16; B16 *pb16; int gc2;
static char gxy_f1_0; static char gxy_f3_0[3]; static __typeof__(*pi16 + *pa16) gxy_0; static char gxy_f1_1; static char gxy_f3_1[3]; static __typeof__(*pi16 + *pa16) gxy_1; static char gxy_f1_2; static char gxy_f3_2[3]; static __typeof__(*pi16 + *pa16) gxy_2; static char gxy_f1_3; static char gxy_f3_3[3]; static __typeof__(*pi16 + *pa16) gxy_3;
static char gxy_f1_4; static char gxy_f3_4[3]; static __typeof__(*pi16 + *pa16) gxy_4; static char gxy_f1_5; static char gxy_f3_5[3]; static __typeof__(*pi16 + *pa16) gxy_5; static char gxy_f1_6; static char gxy_f3_6[3]; static __typeof__(*pi16 + *pa16) gxy_6; static char gxy_f1_7; static char gxy_f3_7[3]; static __typeof__(*pi16 + *pa16) gxy_7;
static char gxz_f1_0; static char gxz_f3_0[3]; static __typeof__(gc2 ? *pa16 : *pb16) gxz_0; static char gxz_f1_1; static char gxz_f3_1[3]; static __typeof__(gc2 ? *pa16 : *pb16) gxz_1; static char gxz_f1_2; static char gxz_f3_2[3]; static __typeof__(gc2 ? *pa16 : *pb16) gxz_2; static char gxz_f1_3; static char gxz_f3_3[3]; static __typeof__(gc2 ? *pa16 : *pb16) gxz_3;
static char gxz_f1_4; static char gxz_f3_4[3]; static __typeof__(gc2 ? *pa16 : *pb16) gxz_4; static char gxz_f1_5; static char gxz_f3_5[3]; static __typeof__(gc2 ? *pa16 : *pb16) gxz_5; static char gxz_f1_6; static char gxz_f3_6[3]; static __typeof__(gc2 ? *pa16 : *pb16) gxz_6; static char gxz_f1_7; static char gxz_f3_7[3]; static __typeof__(gc2 ? *pa16 : *pb16) gxz_7;
static int twice(int x) { return x * 2; }
static void block_literal_values(void) {
    int v = (I16){5}; int w = twice((I16){3}); long u = (L8){9};
    printf("block compound literals read as values: %d %d %ld %d\n", v, w, u, (I16){5} + 1);
}
unsigned long gsz = sizeof((T64){{0}}); enum { ESZ = sizeof((I64){1}) };
static __typeof__((T64){{0}}) *gtq;
static __typeof__(&(I64){1}) *gtpp;
static void literal_reads_and_unevaluated_addresses(void) {
    __typeof__((T8[2]){{{1}}} + 0) q = 0;
    int v = (T8[2]){{{1}}, {{2}}}[1].c[0]; int u = (T16){{7}}.c[0]; int w = ((T8[2]){{{3}}, {{4}}})->c[0];
    printf("compound literals read through a subscript, and addressed in unevaluated operands: %d %d %d %d %d %d %d %d\n", v, u, w,
           (int)sizeof(&(I64){1}), (int)sizeof((T8[2]){{{1}}} + 0), (int)sizeof(sizeof(&(I64){1})), (int)sizeof(__typeof__(&(I64){1})),
           q == 0 && gtpp == 0);
}
static void unevaluated_literals(void) {
    __typeof__((I64){1}) *p = 0;
    printf("compound literals in unevaluated operands: %d %d %d %lu %d %d %d\n", (int)sizeof((I64){1}), (int)sizeof((T32){{0}}), (int)sizeof((T64){{1}}.c),
           gsz, (int)ESZ, (int)sizeof(*p), gtq == 0 && p == 0);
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
    { const void *a[8] = {&gxc_0, &gxc_1, &gxc_2, &gxc_3, &gxc_4, &gxc_5, &gxc_6, &gxc_7}; row("file static typeof cast I16 16", a, 1, 16); }
    { const void *a[8] = {&gxk_0, &gxk_1, &gxk_2, &gxk_3, &gxk_4, &gxk_5, &gxk_6, &gxk_7}; row("file static typeof call I16 16", a, 1, 16); }
    { const void *a[8] = {&gxm_0, &gxm_1, &gxm_2, &gxm_3, &gxm_4, &gxm_5, &gxm_6, &gxm_7}; row("file static typeof comma I16 16", a, 1, 16); }
    { const void *a[8] = {&gxo_0, &gxo_1, &gxo_2, &gxo_3, &gxo_4, &gxo_5, &gxo_6, &gxo_7}; row("file static typeof conditional I16 16", a, 1, 16); }
    { const void *a[8] = {&gxx_0, &gxx_1, &gxx_2, &gxx_3, &gxx_4, &gxx_5, &gxx_6, &gxx_7}; row("file static typeof subscript I16 16", a, 1, 16); }
    { const void *a[8] = {&gxs_0, &gxs_1, &gxs_2, &gxs_3, &gxs_4, &gxs_5, &gxs_6, &gxs_7}; row("file static typeof assignment I16 16", a, 1, 16); }
    { const void *a[8] = {&gxp_0, &gxp_1, &gxp_2, &gxp_3, &gxp_4, &gxp_5, &gxp_6, &gxp_7}; row("file static typeof cast to a pointer to a typeof I16 16", a, 1, 16); }
    { const void *a[8] = {&gxa_0, &gxa_1, &gxa_2, &gxa_3, &gxa_4, &gxa_5, &gxa_6, &gxa_7}; row("file static typeof sum of I32, an int 4", a, 1, 4); }
    { const void *a[8] = {&gxi_0, &gxi_1, &gxi_2, &gxi_3, &gxi_4, &gxi_5, &gxi_6, &gxi_7}; row("file static typeof cast of I32 to int 4", a, 1, 4); }
    local_typeof_cast_l8();
    { const void *a[8] = {&gxu_0, &gxu_1, &gxu_2, &gxu_3, &gxu_4, &gxu_5, &gxu_6, &gxu_7}; row("file static typeof unary plus of I16 16", a, 1, 16); }
    { const void *a[8] = {&gxn_0, &gxn_1, &gxn_2, &gxn_3, &gxn_4, &gxn_5, &gxn_6, &gxn_7}; row("file static typeof increment of I16 16", a, 1, 16); }
    { const void *a[8] = {&gxd_0, &gxd_1, &gxd_2, &gxd_3, &gxd_4, &gxd_5, &gxd_6, &gxd_7}; row("file static typeof sum of I16s 16", a, 1, 16); }
    { const void *a[8] = {&gxh_0, &gxh_1, &gxh_2, &gxh_3, &gxh_4, &gxh_5, &gxh_6, &gxh_7}; row("file static typeof shift of I16 16", a, 1, 16); }
    { const void *a[8] = {&gxl_0, &gxl_1, &gxl_2, &gxl_3, &gxl_4, &gxl_5, &gxl_6, &gxl_7}; row("file static typeof negation of I32, an int 4", a, 1, 4); }
    { const void *a[8] = {&gxe_0, &gxe_1, &gxe_2, &gxe_3, &gxe_4, &gxe_5, &gxe_6, &gxe_7}; row("file static typeof comparison of I32s, an int 4", a, 1, 4); }
    { const void *a[8] = {&gxb_0, &gxb_1, &gxb_2, &gxb_3, &gxb_4, &gxb_5, &gxb_6, &gxb_7}; row("file static typeof shift of an int by I32, an int 4", a, 1, 4); }
    { const void *a[8] = {&gxy_0, &gxy_1, &gxy_2, &gxy_3, &gxy_4, &gxy_5, &gxy_6, &gxy_7}; row("file static typeof sum of I16 and a typedef of it 16", a, 1, 16); }
    { const void *a[8] = {&gxz_0, &gxz_1, &gxz_2, &gxz_3, &gxz_4, &gxz_5, &gxz_6, &gxz_7}; row("file static typeof conditional of two typedefs of I16 16", a, 1, 16); }
    block_literal_values();
    literal_reads_and_unevaluated_addresses();
    unevaluated_literals();
    return 0;
}
