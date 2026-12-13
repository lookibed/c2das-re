/* a static _Bool folded under FE_UPWARD, 0 and 1, an int_lit of type _Bool (row 269) */
#include <stdio.h>
#pragma STDC FENV_ROUND FE_UPWARD
static _Bool b0 = 0.0 * 3.0;
static _Bool b1 = 0.5 * 3.0;
int main(void) {
    printf("b0 %d b1 %d\n", b0, b1);
    return 0;
}
