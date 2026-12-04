#include <stdio.h>
enum E { EA = 1, EB = 2 };
struct BF { int x : 5; unsigned y : 3; long long z : 40; };
static int s1 = 1 << 40, n1 = 1 << -1, n2 = -8 >> -1, n3 = 256 >> 99;
static unsigned s2 = 1u << 33, u = 0u - (1u << 32);
static long long s3 = 3ll << 70, n4 = 5ll >> -3, sl = 1LL << 64;
static unsigned long long big = (0ull - 1) << 64 | 5;
static unsigned char uc = (unsigned char)(1 << 40);
static signed char sc = (signed char)(3 << 33) - 1;
static short sh = (short)(1 << 47);
static _Bool bo = 1 << 40;
static enum E e = (enum E)(1 << 33);
static struct BF bf = { 1 << 4, 1 << 2 | 9, ((long long)1 << 39) + 7 };
static int qq = (1 << 40) ? 3 : 4, qz = (1 << 40) == 0;
static const int cb = 1 << 33;
static int qc = (1 << 64 >> 63) ? 3 : 4, q2 = 1 + (1 << 40), m = 2 + 40;
static int ptr_dep[4];
static int *pp = &ptr_dep[(1 << 32 >> 31) + 3];
static char g[16];
static char *gp = (char *)&g + (1LL << 40 >> 38);
int main(void) {
  static int loc = 1 << 34;
  const int k = 1 << 40;
  const long long kk = 1ll << 70;
  int arr[2] = { 1 << 40, 3 << -1 };
  const int ke = __builtin_expect(1 << 40, 0);
  int ae[2] = { __builtin_expect(1 << 40, 0), 1 };
  printf("%d %d %d %d %u %u %lld %lld %lld %llu\n", s1, n1, n2, n3, s2, u, s3, n4, sl, big);
  printf("%d %d %d %d %d %d %d %lld %d %d %d\n", uc, sc, sh, bo, (int)e, bf.x, bf.y, bf.z, qq, qz, cb);
  printf("%d %d %d %d %lld %d %d\n", (int)(pp - ptr_dep), (int)(gp - g), loc, k, kk, arr[0], arr[1]);
  printf("%d %d %d %d %d\n", qc, q2, m, ke, ae[0]);
  return 0;
}
