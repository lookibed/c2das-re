/* two designated items ending at one token, their first tokens apart (`A TAIL`, `B TAIL`): each is
   paired with its own fold, not the other's */
#include <stdio.h>
enum { A = 1, B = 2 };
#define TAIL << 40
static int t[2] = { [1] = A TAIL, [0] = B TAIL };
static int u[2] = { [1] = A TAIL };
int main(void) {
  printf("%d %d %d %d\n", t[0], t[1], u[0], u[1]);
  return 0;
}
