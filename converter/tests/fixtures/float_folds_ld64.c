/* long double is the C-IR's double: an integer constant expression with a long double operand, the
   layout of the type and a long double literal under each FENV_ROUND direction, FENV_ACCESS ON or not,
   are what the -mlong-double-64 native build gives */
#include <stdio.h>
#include <string.h>

static void b(const char *n, double d) {
    unsigned long long u;
    memcpy(&u, &d, 8);
    printf("%s %016llx\n", n, u);
}

enum { E_BIG = (long long)(9007199254740993.0L) == 9007199254740993LL };

static void ints(void) {
    int a[(long long)(9007199254740993.0L) == 9007199254740993LL ? 2 : 3];
    long double ld[sizeof(long double)];
    long long w = 0;
    int words = (int)(sizeof(long double) * 3 + sizeof(ld));
    switch (w + 9007199254740992LL) {
    case (long long)(9007199254740992.0L + 1.0L):
        printf("i_case 992\n");
        break;
    case 9007199254740994LL:
        printf("i_case 994\n");
        break;
    default:
        printf("i_case none\n");
        break;
    }
    printf("i_enum %d\ni_bound %d\ni_ld_items %d\ni_words %d\n", (int)E_BIG, (int)(sizeof a / sizeof a[0]), (int)(sizeof ld / sizeof ld[0]), words);
}

static void up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    long double v = 0.33333333333333333333L;
    b("u_third", (double)v);
}

static void down(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    long double v = 0.1L;
    b("d_tenth", (double)v);
}

static void zero(void) {
#pragma STDC FENV_ROUND FE_TOWARDZERO
    long double v = 0.1L;
    b("z_tenth", (double)v);
}

static void acc_up(void) {
#pragma STDC FENV_ACCESS ON
#pragma STDC FENV_ROUND FE_UPWARD
    long double v = 0.33333333333333333333L;
    b("au_third", (double)v);
}

static void acc_down(void) {
#pragma STDC FENV_ACCESS ON
#pragma STDC FENV_ROUND FE_DOWNWARD
    long double v = 0.1L;
    b("ad_tenth", (double)v);
}

static void acc_zero(void) {
#pragma STDC FENV_ACCESS ON
#pragma STDC FENV_ROUND FE_TOWARDZERO
    long double v = 0.1L;
    b("az_tenth", (double)v);
}

int main(void) {
    ints();
    up();
    down();
    zero();
    acc_up();
    acc_down();
    acc_zero();
    return 0;
}
