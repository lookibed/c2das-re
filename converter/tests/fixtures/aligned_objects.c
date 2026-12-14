// row 292: objects of static storage an `aligned` places at 8 or 16 - their own, an `aligned` typedef's, an
// array of one - which das places so on every tier; each row prints `address % N` of eight objects
#include <stdio.h>
#include <stdint.h>
typedef struct { char c[8]; } T8 __attribute__((aligned(8)));
typedef struct { char c[16]; } T16 __attribute__((aligned(16)));
typedef struct { char c[32]; } T32 __attribute__((aligned(32)));
typedef struct { char c[64]; } T64 __attribute__((aligned(64)));
typedef int I16 __attribute__((aligned(16)));
typedef int I64 __attribute__((aligned(64)));
typedef T8 VA8[2];
typedef short IB __attribute__((aligned));
static void row(const char *what, const void *const *p, unsigned long n) {
    printf("%s:", what);
    for (int i = 0; i < 8; i++) {
        printf(" %lu", (unsigned long)((uintptr_t)p[i] % n));
    }
    printf("\n");
}

char gt8_f1_0; char gt8_f3_0[3]; T8 gt8_0;
char gt8_f1_1; char gt8_f3_1[3]; T8 gt8_1;
char gt8_f1_2; char gt8_f3_2[3]; T8 gt8_2;
char gt8_f1_3; char gt8_f3_3[3]; T8 gt8_3;
char gt8_f1_4; char gt8_f3_4[3]; T8 gt8_4;
char gt8_f1_5; char gt8_f3_5[3]; T8 gt8_5;
char gt8_f1_6; char gt8_f3_6[3]; T8 gt8_6;
char gt8_f1_7; char gt8_f3_7[3]; T8 gt8_7;
char gt16_f1_0; char gt16_f3_0[3]; T16 gt16_0;
char gt16_f1_1; char gt16_f3_1[3]; T16 gt16_1;
char gt16_f1_2; char gt16_f3_2[3]; T16 gt16_2;
char gt16_f1_3; char gt16_f3_3[3]; T16 gt16_3;
char gt16_f1_4; char gt16_f3_4[3]; T16 gt16_4;
char gt16_f1_5; char gt16_f3_5[3]; T16 gt16_5;
char gt16_f1_6; char gt16_f3_6[3]; T16 gt16_6;
char gt16_f1_7; char gt16_f3_7[3]; T16 gt16_7;
char gi16_f1_0; char gi16_f3_0[3]; I16 gi16_0;
char gi16_f1_1; char gi16_f3_1[3]; I16 gi16_1;
char gi16_f1_2; char gi16_f3_2[3]; I16 gi16_2;
char gi16_f1_3; char gi16_f3_3[3]; I16 gi16_3;
char gi16_f1_4; char gi16_f3_4[3]; I16 gi16_4;
char gi16_f1_5; char gi16_f3_5[3]; I16 gi16_5;
char gi16_f1_6; char gi16_f3_6[3]; I16 gi16_6;
char gi16_f1_7; char gi16_f3_7[3]; I16 gi16_7;
char go8_f1_0; char go8_f3_0[3]; char go8_0[3] __attribute__((aligned(8)));
char go8_f1_1; char go8_f3_1[3]; char go8_1[3] __attribute__((aligned(8)));
char go8_f1_2; char go8_f3_2[3]; char go8_2[3] __attribute__((aligned(8)));
char go8_f1_3; char go8_f3_3[3]; char go8_3[3] __attribute__((aligned(8)));
char go8_f1_4; char go8_f3_4[3]; char go8_4[3] __attribute__((aligned(8)));
char go8_f1_5; char go8_f3_5[3]; char go8_5[3] __attribute__((aligned(8)));
char go8_f1_6; char go8_f3_6[3]; char go8_6[3] __attribute__((aligned(8)));
char go8_f1_7; char go8_f3_7[3]; char go8_7[3] __attribute__((aligned(8)));
char go16_f1_0; char go16_f3_0[3]; char go16_0[3] __attribute__((aligned(16)));
char go16_f1_1; char go16_f3_1[3]; char go16_1[3] __attribute__((aligned(16)));
char go16_f1_2; char go16_f3_2[3]; char go16_2[3] __attribute__((aligned(16)));
char go16_f1_3; char go16_f3_3[3]; char go16_3[3] __attribute__((aligned(16)));
char go16_f1_4; char go16_f3_4[3]; char go16_4[3] __attribute__((aligned(16)));
char go16_f1_5; char go16_f3_5[3]; char go16_5[3] __attribute__((aligned(16)));
char go16_f1_6; char go16_f3_6[3]; char go16_6[3] __attribute__((aligned(16)));
char go16_f1_7; char go16_f3_7[3]; char go16_7[3] __attribute__((aligned(16)));
static char gs16_f1_0; static char gs16_f3_0[3]; static T16 gs16_0;
static char gs16_f1_1; static char gs16_f3_1[3]; static T16 gs16_1;
static char gs16_f1_2; static char gs16_f3_2[3]; static T16 gs16_2;
static char gs16_f1_3; static char gs16_f3_3[3]; static T16 gs16_3;
static char gs16_f1_4; static char gs16_f3_4[3]; static T16 gs16_4;
static char gs16_f1_5; static char gs16_f3_5[3]; static T16 gs16_5;
static char gs16_f1_6; static char gs16_f3_6[3]; static T16 gs16_6;
static char gs16_f1_7; static char gs16_f3_7[3]; static T16 gs16_7;
char gtl16_f1_0; char gtl16_f3_0[3]; _Thread_local T16 gtl16_0;
char gtl16_f1_1; char gtl16_f3_1[3]; _Thread_local T16 gtl16_1;
char gtl16_f1_2; char gtl16_f3_2[3]; _Thread_local T16 gtl16_2;
char gtl16_f1_3; char gtl16_f3_3[3]; _Thread_local T16 gtl16_3;
char gtl16_f1_4; char gtl16_f3_4[3]; _Thread_local T16 gtl16_4;
char gtl16_f1_5; char gtl16_f3_5[3]; _Thread_local T16 gtl16_5;
char gtl16_f1_6; char gtl16_f3_6[3]; _Thread_local T16 gtl16_6;
char gtl16_f1_7; char gtl16_f3_7[3]; _Thread_local T16 gtl16_7;
char gva_f1_0; char gva_f3_0[3]; VA8 gva_0;
char gva_f1_1; char gva_f3_1[3]; VA8 gva_1;
char gva_f1_2; char gva_f3_2[3]; VA8 gva_2;
char gva_f1_3; char gva_f3_3[3]; VA8 gva_3;
char gva_f1_4; char gva_f3_4[3]; VA8 gva_4;
char gva_f1_5; char gva_f3_5[3]; VA8 gva_5;
char gva_f1_6; char gva_f3_6[3]; VA8 gva_6;
char gva_f1_7; char gva_f3_7[3]; VA8 gva_7;
char gun_f1_0; char gun_f3_0[3]; int gun_0 __attribute__((aligned(1)));
char gun_f1_1; char gun_f3_1[3]; int gun_1 __attribute__((aligned(1)));
char gun_f1_2; char gun_f3_2[3]; int gun_2 __attribute__((aligned(1)));
char gun_f1_3; char gun_f3_3[3]; int gun_3 __attribute__((aligned(1)));
char gun_f1_4; char gun_f3_4[3]; int gun_4 __attribute__((aligned(1)));
char gun_f1_5; char gun_f3_5[3]; int gun_5 __attribute__((aligned(1)));
char gun_f1_6; char gun_f3_6[3]; int gun_6 __attribute__((aligned(1)));
char gun_f1_7; char gun_f3_7[3]; int gun_7 __attribute__((aligned(1)));
char gib_f1_0; char gib_f3_0[3]; IB gib_0 = 0;
char gib_f1_1; char gib_f3_1[3]; IB gib_1 = 1;
char gib_f1_2; char gib_f3_2[3]; IB gib_2 = 2;
char gib_f1_3; char gib_f3_3[3]; IB gib_3 = 3;
char gib_f1_4; char gib_f3_4[3]; IB gib_4 = 4;
char gib_f1_5; char gib_f3_5[3]; IB gib_5 = 5;
char gib_f1_6; char gib_f3_6[3]; IB gib_6 = 6;
char gib_f1_7; char gib_f3_7[3]; IB gib_7 = 7;
static void file_rows(void) {
    { const void *p[8] = {&gt8_0, &gt8_1, &gt8_2, &gt8_3, &gt8_4, &gt8_5, &gt8_6, &gt8_7}; row("file typedef 8", p, 8); }
    { const void *p[8] = {&gt16_0, &gt16_1, &gt16_2, &gt16_3, &gt16_4, &gt16_5, &gt16_6, &gt16_7}; row("file typedef 16", p, 16); }
    { const void *p[8] = {&gi16_0, &gi16_1, &gi16_2, &gi16_3, &gi16_4, &gi16_5, &gi16_6, &gi16_7}; row("file typedef int 16", p, 16); }
    { const void *p[8] = {go8_0, go8_1, go8_2, go8_3, go8_4, go8_5, go8_6, go8_7}; row("file own 8", p, 8); }
    { const void *p[8] = {go16_0, go16_1, go16_2, go16_3, go16_4, go16_5, go16_6, go16_7}; row("file own 16", p, 16); }
    { const void *p[8] = {&gs16_0, &gs16_1, &gs16_2, &gs16_3, &gs16_4, &gs16_5, &gs16_6, &gs16_7}; row("file static typedef 16", p, 16); }
    { const void *p[8] = {&gtl16_0, &gtl16_1, &gtl16_2, &gtl16_3, &gtl16_4, &gtl16_5, &gtl16_6, &gtl16_7}; row("file thread_local typedef 16", p, 16); }
    { const void *p[8] = {gva_0, gva_1, gva_2, gva_3, gva_4, gva_5, gva_6, gva_7}; row("file typedef array of typedef 8", p, 8); }
    { const void *p[8] = {&gun_0, &gun_1, &gun_2, &gun_3, &gun_4, &gun_5, &gun_6, &gun_7}; row("file own 1 on int (not raised)", p, 4); }
    { const void *p[8] = {&gib_0, &gib_1, &gib_2, &gib_3, &gib_4, &gib_5, &gib_6, &gib_7}; row("file typedef bare aligned 16", p, 16); }
}
static void block_static_t8(int depth) {
    static char st8_f1_0; static char st8_f3_0[3]; static T8 st8_0;
    static char st8_f1_1; static char st8_f3_1[3]; static T8 st8_1;
    static char st8_f1_2; static char st8_f3_2[3]; static T8 st8_2;
    static char st8_f1_3; static char st8_f3_3[3]; static T8 st8_3;
    static char st8_f1_4; static char st8_f3_4[3]; static T8 st8_4;
    static char st8_f1_5; static char st8_f3_5[3]; static T8 st8_5;
    static char st8_f1_6; static char st8_f3_6[3]; static T8 st8_6;
    static char st8_f1_7; static char st8_f3_7[3]; static T8 st8_7;
    { const void *p[8] = {&st8_0, &st8_1, &st8_2, &st8_3, &st8_4, &st8_5, &st8_6, &st8_7}; row("block static typedef 8", p, 8); }
    if (depth > 5) { block_static_t8(depth - 1); }
}
static void block_static_t16(int depth) {
    static char st16_f1_0; static char st16_f3_0[3]; static T16 st16_0;
    static char st16_f1_1; static char st16_f3_1[3]; static T16 st16_1;
    static char st16_f1_2; static char st16_f3_2[3]; static T16 st16_2;
    static char st16_f1_3; static char st16_f3_3[3]; static T16 st16_3;
    static char st16_f1_4; static char st16_f3_4[3]; static T16 st16_4;
    static char st16_f1_5; static char st16_f3_5[3]; static T16 st16_5;
    static char st16_f1_6; static char st16_f3_6[3]; static T16 st16_6;
    static char st16_f1_7; static char st16_f3_7[3]; static T16 st16_7;
    { const void *p[8] = {&st16_0, &st16_1, &st16_2, &st16_3, &st16_4, &st16_5, &st16_6, &st16_7}; row("block static typedef 16", p, 16); }
    if (depth > 5) { block_static_t16(depth - 1); }
}
static void block_static_own16(int depth) {
    static char so16_f1_0; static char so16_f3_0[3]; static char so16_0[3] __attribute__((aligned(16)));
    static char so16_f1_1; static char so16_f3_1[3]; static char so16_1[3] __attribute__((aligned(16)));
    static char so16_f1_2; static char so16_f3_2[3]; static char so16_2[3] __attribute__((aligned(16)));
    static char so16_f1_3; static char so16_f3_3[3]; static char so16_3[3] __attribute__((aligned(16)));
    static char so16_f1_4; static char so16_f3_4[3]; static char so16_4[3] __attribute__((aligned(16)));
    static char so16_f1_5; static char so16_f3_5[3]; static char so16_5[3] __attribute__((aligned(16)));
    static char so16_f1_6; static char so16_f3_6[3]; static char so16_6[3] __attribute__((aligned(16)));
    static char so16_f1_7; static char so16_f3_7[3]; static char so16_7[3] __attribute__((aligned(16)));
    { const void *p[8] = {so16_0, so16_1, so16_2, so16_3, so16_4, so16_5, so16_6, so16_7}; row("block static own 16", p, 16); }
    if (depth > 5) { block_static_own16(depth - 1); }
}

int main(void) {
    file_rows();
    block_static_t8(0);
    block_static_t16(0);
    block_static_own16(0);
    return 0;
}
