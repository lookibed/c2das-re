/* a static conversion of a floating operand to an integer or enum type is clang's fold, which
   saturates a value outside the type and takes a NaN as 0, in a unit without a rounding pragma
   too: the hardware's conversion gives the least value or 0 there */
#include <stdio.h>
#define P(x) printf("%s %lld %llx\n", #x, (long long)(x), (unsigned long long)(x))
static int i1 = (int)2147483647.0, i2 = (int)2147483648.0, i3 = (int)2147483648.5, i4 = (int)-2147483648.0, i5 = (int)-2147483649.0, i6 = (int)1e19, i7 = (int)3e9f;
static unsigned u1 = (unsigned)4294967295.0, u2 = (unsigned)4294967296.0, u3 = (unsigned)1e19, u4 = (unsigned)-0.5, u5 = (unsigned)-1.0;
static long long l1 = (long long)9223372036854775808.0, l2 = (long long)-9223372036854775808.0, l3 = (long long)1e19, l4 = (long long)-1e19;
static unsigned long long q1 = (unsigned long long)1e19, q2 = (unsigned long long)18446744073709551616.0, q3 = (unsigned long long)-1.0;
static signed char c1 = (signed char)200.0, c2 = (signed char)-129.0;
static unsigned char c3 = (unsigned char)255.9, c4 = (unsigned char)-1.0, c5 = (unsigned char)1e300;
static short s1 = (short)40000.0;
static unsigned short s2 = (unsigned short)70000.0;
static int t1 = (int)-2.5;
static _Bool b1 = (_Bool)(0.0 / 0.0), b2 = (_Bool)0.5;
static int n1 = (int)(0.0 / 0.0), n2 = (int)__builtin_inf(), n3 = (int)-__builtin_inf();
static long long n4 = (long long)__builtin_nan("");
static int n5 = (int)1e30L;
enum U { UA = 3 };
enum S { SA = -1 };
static enum U e1 = (enum U)1e19, e2 = (enum U)3e9, e3 = (enum U)(0.0 / 0.0);
static enum S e4 = (enum S)1e19, e5 = (enum S)-3e9, e6 = (enum S)-2.5;
static struct { int a : 5; unsigned b : 3; long long c; } bf = { (int)7.9, (unsigned)9.5, (long long)1e19 };
static long long arr[] = { (long long)1e19, (long long)1.5, (int)-1e300 };
#define X(T, v) static T x_##T = (T)(v);
typedef unsigned char uc;
typedef long long ll;
X(uc, 1e300) X(int, 1.5) X(ll, 1e19)
#define Y(v) (unsigned char)(v),
static unsigned char ys[] = { Y(1e300) Y(1.5) Y(-1.0) Y(255.9) };
int main(void) {
  static long long blk = (long long)1e19 + 1;
  static int blk2 = (int)1e10 - 1;
  P(i1); P(i2); P(i3); P(i4); P(i5); P(i6); P(i7); P(u1); P(u2); P(u3); P(u4); P(u5);
  P(l1); P(l2); P(l3); P(l4); P(q1); P(q2); P(q3); P(c1); P(c2); P(c3); P(c4); P(c5); P(s1); P(s2); P(t1);
  P(b1); P(b2); P(n1); P(n2); P(n3); P(n4); P(n5); P(e1); P(e2); P(e3); P(e4); P(e5); P(e6);
  P(bf.a); P(bf.b); P(bf.c); P(arr[0]); P(arr[1]); P(arr[2]); P(blk); P(blk2);
  P(x_uc); P(x_int); P(x_ll); P(ys[0]); P(ys[1]); P(ys[2]); P(ys[3]);
  return 0;
}
