/* an identity macro over a cast: the expansion's node is its argument's copy, so it stays expanded;
   a cast over the argument's arithmetic is no copy and folds */
#include <stdio.h>

#define ID(x) (x)
#define HALF(x) ((short)((x) / 2))

int main(void) {
    int a = 1, s = 0;
    s += (int)ID((char)a);
    s += HALF(a + 5);
    printf("%d\n", s);
    return 0;
}
