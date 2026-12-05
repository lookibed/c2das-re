/* `__FILE__` names a file as the build from the root spells it, the include folders spelled as the
   sidecar spells them: `.` (`./top.h`), a symlinked folder by its own name, `./inc`, `inc/`,
   `inc/../inc` and `inc/.` as written, a quote include stepping out of the main file's folder, and
   a macro of a header outside the root expanding `__FILE__` in the program. */
#include <stdio.h>
#include "top.h"
#include "x.h"
#include "../include/check.h"
#include "where.h"
int main(void) {
    printf("%s %s %s %s %s\n", __FILE__, top_file(), x_file(), check_file(), WHERE);
    return 0;
}
