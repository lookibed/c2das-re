#include <stdio.h>
unsigned char atoi();
short strlen();
unsigned short abs();
static char big[400];
static int take(int v) { return v; }
static int ret_atoi(void) { return atoi("70000"); }
static long ret_strlen(void) { return strlen(big); }
static int ret_abs(void) { return abs(-70000); }
int main(void) {
  int i;
  for (i = 0; i < 300; i++) big[i] = 'x';
  int a = atoi("70000");
  long b = strlen(big);
  int c = abs(-70000);
  printf("%d %ld %d\n", a, b, c);
  a = atoi("-40000"); b = strlen(big); c = abs(-40000);
  printf("%d %ld %d\n", a, b, c);
  printf("%d %d %d\n", take(atoi("70000")), take(strlen(big)), take(abs(-70000)));
  printf("%d %ld %d\n", ret_atoi(), ret_strlen(), ret_abs());
  printf("%d %d %d\n", atoi("70000") + 1, (int)strlen(big) * 2, abs(-70000) - 1);
  printf("%d\n", atoi("200") == 200);
  atoi("1"); strlen(big); abs(-3);
  return 0;
}
