/* a static signaling NaN of type `double` keeps its quiet bit clear, as clang's fold has it: its
   C-IR literal is `nans(0x...)`, which strtod would read quiet; an operation on it gives the quiet
   NaN clang's fold gives */
#include <stdio.h>
#include <string.h>
static double a = __builtin_nans("");
static double c = __builtin_nans("0x5");
static double d = -__builtin_nans("");
static double e = __builtin_nans("") + 0.0;
static double g = __builtin_nan("0x5");
static double h = (double)__builtin_nansf("");
static struct { double x; } s = { __builtin_nans("3") };
static double arr[] = { __builtin_nans("7"), 1.0 };
int main(void) {
  double v[] = { a, c, d, e, g, h, s.x, arr[0] };
  for (int i = 0; i < 8; i++) {
    unsigned long long b;
    memcpy(&b, &v[i], 8);
    printf("%llx ", b);
  }
  printf("\n");
  return 0;
}
