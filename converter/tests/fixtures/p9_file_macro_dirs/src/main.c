/* `__FILE__` names a file as the program's own build from its root names it when the file is
   reached through an include folder under the root: the main file in a subfolder, a header and a
   `.c` file each found in an include folder, an assert-like macro expanding in each. */
#include <stdio.h>
#include "check.h"
#include "unit.c"
int main(void) {
    printf("main %s %s\n", __FILE__, __BASE_FILE__);
    printf("unit %s header %s\n", unit_file(), check_file());
    CHECK(1);
    return 0;
}
