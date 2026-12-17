// row 269: const unsigned locals whose direct reads clang folds under FE_UPWARD to a value das's
// arithmetic to nearest does not compute; Dumper C writes each read as a decimal int_lit
#include <stdio.h>
static void reads(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const unsigned u = 4294967040.0 + (1.0 / 3.0 * 3.0 > 1.0 ? 255.0 : 0.0);
    const unsigned long long ul = 9223372036854775808.0 + (1.0 / 3.0 * 3.0 > 1.0 ? 4096.0 : 0.0);
    const unsigned char uc = 1.0 / 3.0 * 3.0 > 1.0;
    const _Bool ub = 1.0 / 3.0 * 3.0 > 1.0;
    printf("u %u ul %llu uc %d ub %d\n", u, ul, uc, ub);
}
int main(void) { reads(); return 0; }
