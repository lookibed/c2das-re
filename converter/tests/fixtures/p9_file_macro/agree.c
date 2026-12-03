/* The C-IR both dumpers give a unit whose `__FILE__` and `__BASE_FILE__` name its files, a `#line` name with `.` and `..` components too. */
#include <stdio.h>
#include "inc/where.h"
int main(void) {
    printf("%s %s %s %s\n", __FILE__, __BASE_FILE__, header_file(), beside_file());
#line 60 "./x/../y.c"
    printf("%s\n", __FILE__);
    return 0;
}
