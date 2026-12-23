/* A condition folds where the only rounding pragma of the unit is an included header's, at file scope: the
   main file spells none (ARCHITECTURE_DUMPER_FOLDS.md, condition folds). */
#include <stdio.h>
#include "float_folds_conditions_hdr.h"
int main(void) {
    int r, w;
    if (1 && (1.0 / 3 * 3 != 1)) r = 5; else r = 6;
    w = (1.0 / 3 * 3 != 1) ? 7 : 8;
    printf("r=%d w=%d hdr_if=%d\n", r, w, hdr_if());
    return 0;
}
