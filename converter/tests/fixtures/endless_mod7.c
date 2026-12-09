#include <stdio.h>

/* a loop whose controlling expression is a constant and whose body has no side effect: C keeps
   it (C11 6.8.5p6), so the program prints "before" and never ends */
int main(void) {
    int i = 0;
    printf("before\n");
    fflush(stdout);
    for (;;)
        i = (i + 1) % 7;
    printf("after\n");
    return i;
}
