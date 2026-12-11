#include <stdio.h>

/* A record store runs its target's operands first, as clang does, whatever its right side: a comma,
   a conditional, a dereferenced call, a store through a pointer, an element, a chained store whose
   value is read back */
int g;
struct S { int x, y; } sa[4], s9 = {9, 9};
static struct S setgs(void) { g = 3; struct S s = {8, 8}; return s; }
static struct S *setgp(void) { g = 3; return &s9; }
static int setg(void) { g = 3; return 1; }
static void clr(void) { for (int j = 0; j < 4; j++) sa[j].x = sa[j].y = 0; g = 0; }
int main(void) {
  clr(); sa[g] = (setg(), s9); printf("comma %d %d\n", sa[0].x, sa[3].x);
  clr(); sa[g] = setg() ? setgs() : s9; printf("cond %d %d\n", sa[0].x, sa[3].x);
  clr(); sa[g] = *setgp(); printf("deref %d %d\n", sa[0].x, sa[3].x);
  clr(); struct S *p = &sa[g]; *p = setgs(); printf("viap %d %d\n", sa[0].x, sa[3].x);
  clr(); sa[g] = sa[setg()]; printf("idx %d %d\n", sa[0].x, sa[3].x);
  clr(); struct S t = sa[g] = setgs(); printf("chain %d %d %d\n", sa[0].x, sa[3].x, t.x);
  return 0;
}
