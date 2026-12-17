#include <stdio.h>
/* a comparison, `!`, `&&`, `||`, a `?:` condition and a conversion to _Bool of float, double and
   long double operands, const locals and statics, in each FENV_ROUND direction clang supports: the
   operands round in the direction, the truth test itself is exact. 1/3*3-1 is zero to nearest only */
static void p(const char *n, int v) { printf("%s %d\n", n, v); }
#define CASES(P, A, B, C, O, T3) \
    const _Bool lt = (A + B) < C, gt = (A + B) > C, le = (A + B) <= C, ge = (A + B) >= C; \
    const _Bool eq = (A + B) == C, ne = (A + B) != C, eq3 = O / T3 * T3 == O; \
    const _Bool nt = !(A + B - C), n3 = !(O / T3 * T3 - O); \
    const _Bool an = (A + B - C) && 1, an3 = (O / T3 * T3 - O) && 1, or3 = (O / T3 * T3 - O) || 0, ar3 = 1 && (O / T3 * T3 - O); \
    const int cd = (A + B) > C ? 7 : 9, cd3 = (O / T3 * T3 - O) ? 7 : 9; \
    const _Bool cv = (_Bool)(O / T3 * T3 - O), cvi = A + B - C; \
    const unsigned char uc = (A + B) >= C; \
    static const _Bool s_lt = (A + B) < C; \
    static _Bool s_n3 = !(O / T3 * T3 - O), s_cv = O / T3 * T3 - O; \
    static int s_an = (O / T3 * T3 - O) && 1, s_or = (O / T3 * T3 - O) || 0, s_cd = (A + B) > C ? 7 : 9; \
    p(P "_lt", lt); p(P "_gt", gt); p(P "_le", le); p(P "_ge", ge); p(P "_eq", eq); p(P "_ne", ne); p(P "_eq3", eq3); \
    p(P "_nt", nt); p(P "_n3", n3); p(P "_an", an); p(P "_an3", an3); p(P "_or3", or3); p(P "_ar3", ar3); p(P "_cd", cd); p(P "_cd3", cd3); \
    p(P "_cv", cv); p(P "_cvi", cvi); p(P "_uc", uc); p(P "_lt_mem", *&lt); p(P "_n3_mem", *&n3); \
    p(P "_s_lt", s_lt); p(P "_s_n3", s_n3); p(P "_s_cv", s_cv); p(P "_s_an", s_an); p(P "_s_or", s_or); p(P "_s_cd", s_cd)
#define TYPES(P) \
    { CASES(P "_f", 0.1f, 0.2f, 0.3f, 1.0f, 3.0f); } \
    { CASES(P "_d", 0.1, 0.2, 0.3, 1.0, 3.0); } \
    { CASES(P "_ld", 0.1L, 0.2L, 0.3L, 1.0L, 3.0L); }
static void up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    TYPES("u")
    const _Bool cmp_bd = (0.1 + 0.2) > 0.3, cmp_bl = (0.1L + 0.2L) > 0.3;
    p("cmp_bd", cmp_bd); p("cmp_bl", cmp_bl);
}
static void down(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    TYPES("d")
    const _Bool cmpd_bl = (0.1L + 0.2L) < 0.3, cmpd_bd = (0.1 + 0.2) < 0.3;
    p("cmpd_bl", cmpd_bl); p("cmpd_bd", cmpd_bd);
}
static void zero(void) {
#pragma STDC FENV_ROUND FE_TOWARDZERO
    TYPES("z")
}
static void nearest(void) {
    TYPES("n")
}
int main(void) { up(); down(); zero(); nearest(); return 0; }
