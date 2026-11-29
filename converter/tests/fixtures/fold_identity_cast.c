/* an identity macro over a cast: the expansion's node is its argument's copy, so it stays expanded */
#include <stdio.h>

#define ID(x) (x)

int main(void) {
    int a = 1, s = 0;
    s += (int)ID((char)a);
    printf("%d\n", s);
    return 0;
}
