/* the header alone spells the pragma: an initializer whose value the default-mode evaluation
   does not read (an enumerator) is clang's fold */
#include <stdio.h>
#include "mode.h"

enum { N1 = 1 };
static double en = N1 / 3.0;

int main(void) {
    printf("%.17g\n", en);
    return 0;
}
