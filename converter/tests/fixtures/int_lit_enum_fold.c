/* an unsigned enum's static folded under FE_UPWARD past INT_MAX: Dumper A's int_lit of type
   unsigned int converted to the enum (row 269) */
#include <stdio.h>
enum U { UA = 3000000000u, UB = 1 };
#pragma STDC FENV_ROUND FE_UPWARD
static enum U u = 3e9 * 1.0;
static enum U v = 1.0 * 1.0;
int main(void) {
    printf("u %u v %u\n", (unsigned)u, (unsigned)v);
    return 0;
}
