/* an enum constant named in a `.def` included under two enums defining it, in two functions and
   twice in one function, and named in one macro argument expanded under two */
#include <stdio.h>
int f(void) { enum E { A = 1 }; int r = 0;
#include "p9_instance_enum_refs.def"
return r; }
int g(void) { enum E { Z, A = 2 }; int r = 0;
#include "p9_instance_enum_refs.def"
return r; }
int h(void) { int r = 0;
  { enum E { A = 3 };
#include "p9_instance_enum_refs.def"
  }
  { enum E { Z, Y, X, A = 4 };
#include "p9_instance_enum_refs.def"
  }
  return r; }
#define BOTH(s) { enum E1 { A = 5 }; s } { enum E2 { Z, A = 6 }; s }
int m(void) { int r = 0; BOTH(r = r * 10 + A;) return r; }
int main(void) { printf("%d %d %d %d\n", f(), g(), h(), m()); return 0; }
