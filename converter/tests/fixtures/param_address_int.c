#include <stdio.h>

/* the address of a parameter turned into an integer, then read back through that integer
   (gcc-torture pr38051's mymemcmp1) */
static unsigned long first_byte(unsigned long a) {
    long p = (long) &a;
    return ((unsigned char *) p)[0];
}

int main(void) {
    printf("%lu\n", first_byte(0x1234UL));
    return 0;
}
