#include <stdio.h>
struct pair { int a; int b; };
int pair_print(struct pair p) { return printf("%d %d\n", p.a, p.b); }
