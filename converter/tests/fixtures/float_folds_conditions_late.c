/* A condition over a const object whose initializer comes later in the file (ARCHITECTURE_DUMPER_FOLDS.md,
   condition folds): clang's -O0 build folds it in the FENV_ROUND direction only in a function it generates after
   the initializer - one of internal linkage without `used`; an external function (plain or `extern inline`) and a
   `used` static are generated at their definition and compute it at run time, to nearest. A read of an earlier
   initializer and a function after the initializer fold. The value is 1/3 * 3 != 1 downward and toward zero. */
#include <stdio.h>
#define X(m, v) { int r; if (1 && ((v) * 3 != 1)) r = 1; else r = 2; printf("%s %s r=%d\n", __func__, m, r); }
/* a branch's right operand, a `?:` arm and an `if` over a switch in its dropped arm: ext, sta and late */
#define Y(m) { int r = 0, k = 0; if (one && (gext[0] * 3 != 1)) r = 1; else r = 2; printf("%s %s R r=%d\n", __func__, m, r); \
    r = (one && (1.0 / 3 * 3 != 1)) ? li : 2; printf("%s %s Q r=%d\n", __func__, m, r); \
    if (gext[0] * 3 != 1) r = 1; else switch (k) { case 0: r = 2; } printf("%s %s S r=%d\n", __func__, m, r); }
static volatile int one = 1;
extern const int li;
extern const double gext[2];
static const double ts[2];
extern const double gs;
const double gearly[2] = { 1.0 / 3, 2 };
extern const double hl;
void ext(void); void inl(void); void tent(void); void scal(void); void early(void); void late(void);
void call(void); void blk(void); void hdr(void); void addr(void);
void ext(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gext[0]) Y("d") }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gext[0]) Y("z") }
}
static void sta(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gext[0]) Y("d") }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gext[0]) Y("z") }
}
__attribute__((used)) static void used(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gext[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gext[0]) }
}
__attribute__((__used__, noinline)) static void used2(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gext[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gext[0]) }
}
static inline void sinl(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gext[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gext[0]) }
}
extern inline void inl(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gext[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gext[0]) }
}
static void called(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gext[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gext[0]) }
}
void call(void) { called(); }
static void taken(void);
void (*taken_at)(void) = taken;
static void taken(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gext[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gext[0]) }
}
void tent(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", ts[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", ts[0]) }
}
static void stent(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", ts[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", ts[0]) }
}
void scal(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gs) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gs) }
}
static void sscal(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gs) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gs) }
}
void early(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gearly[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gearly[0]) }
}
void blk(void) {
    extern const double gblk[2];
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gblk[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gblk[0]) }
}
static void sblk(void) {
    extern const double gblk[2];
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gblk[0]) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gblk[0]) }
}
void hdr(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", hl) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", hl) }
}
static void shdr(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", hl) }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", hl) }
}
const double gext[2] = { 1.0 / 3, 2 };
static const double ts[2] = { 1.0 / 3, 2 };
const double gs = 1.0 / 3;
const double gblk[2] = { 1.0 / 3, 2 };
const int li = 1;
#include "float_folds_conditions_late.h"
void late(void) {
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        X("d", gext[0]) Y("d") }
    {
#pragma STDC FENV_ROUND FE_TOWARDZERO
        X("z", gext[0]) Y("z") }
}
int main(void) {
    ext(); sta(); used(); used2(); sinl(); inl(); call(); taken_at(); tent(); stent(); scal(); sscal(); early(); blk();
    sblk(); hdr(); shdr(); late();
    return 0;
}
