/* A unit in a subfolder and a header whose name starts with the unit's name. */
#include <stdio.h>
#include "a.c.h"
int main(void) {
    printf("a %s %s %d\n", __FILE__, ach, (int) sizeof(ach));
    return 0;
}
