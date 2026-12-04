/* a block typedef `typedef T *T` in a `.def` included under six outer types `T`, twice in one
   function, from a buffer under two types of one size, and one macro argument expanded under two */
#include <stdio.h>
static unsigned char buf[4] = { 0xF9, 0xFF, 0xFF, 0xFF };
long long ti(void) { typedef int T; T v = -7; long long r = 0;
#include "p9_instance_typedefs.def"
return r; }
long long tu(void) { typedef unsigned T; T v = -7; long long r = 0;
#include "p9_instance_typedefs.def"
return r; }
long long td(void) { typedef double T; T v = 4.5; long long r = 0;
#include "p9_instance_typedefs.def"
return r; }
long long ts(void) { typedef short T; T v = -1; long long r = 0;
#include "p9_instance_typedefs.def"
return r; }
long long tus(void) { typedef unsigned short T; T v = 65535; long long r = 0;
#include "p9_instance_typedefs.def"
return r; }
long long tll(void) { typedef long long T; T v = -9; long long r = 0;
#include "p9_instance_typedefs.def"
return r; }
long long both(void) { long long q = 0, r = 0;
  { typedef int T; T v = -7;
#include "p9_instance_typedefs.def"
    q = r; }
  { typedef unsigned T; T v = -7;
#include "p9_instance_typedefs.def"
  }
  return q * 10000000000LL + r; }
long long bi(void) { typedef int T; long long r = 0;
#include "p9_instance_buffer.def"
return r; }
long long bu(void) { typedef unsigned T; long long r = 0;
#include "p9_instance_buffer.def"
return r; }
#define BOTH(s) { typedef int T; T v = -7; s } { typedef unsigned T; T v = -7; s }
void macro(void) { BOTH({ typedef T *T; T w = (T) &v; printf("%lld ", (long long) *w); }) printf("\n"); }
int main(void) {
  printf("%lld %lld %lld %lld %lld %lld\n", ti(), tu(), td(), ts(), tus(), tll());
  printf("%lld %lld %lld\n", both(), bi(), bu());
  macro();
  return 0; }
