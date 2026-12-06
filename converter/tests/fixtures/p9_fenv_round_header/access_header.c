/* a header sets FENV_ROUND and FENV_ACCESS: the main file's static folds in its mode */
#include <stdio.h>
#include "access_mode.h"
static double third = 1.0 / 3.0;
int main(void) {
  printf("%.17g\n", third);
  return 0;
}
