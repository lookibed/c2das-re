/* `__FILE__` and `__BASE_FILE__` name a file as the program's own build from its root names it: the
   main file, a header the main file's folder resolves, a header beside that header, one spelled
   with `.` and `..` components, a `#line` name, one with `.` and `..` components no prefix starts. */
#include <stdio.h>
#include "inc/where.h"
#include "./inc/../inc/dots.h"
int main(void) {
    printf("main %s %s %s %d\n", __FILE__, __BASE_FILE__, __FILE_NAME__, (int) sizeof(__FILE__));
    printf("header %s %s %s\n", header_file(), beside_file(), dots_file());
#line 40 "renamed.c"
    printf("line %s %d\n", __FILE__, __LINE__);
#line 60 "./x/../y.c"
    printf("dots %s %d\n", __FILE__, __LINE__);
    return 0;
}
