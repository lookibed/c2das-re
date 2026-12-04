/* A file whose name starts with the main file's name (`m.c.h`, `m.c2`, `m.cc`, a folder `m.c.inc`)
   is named as the build from the root names a file beside the main file, `./m.c.h`; a forced
   include and the header beside it, `f.h.in`, as `-include` names them. */
#include <stdio.h>
#include "m.c.h"
#include "m.c2"
#include "m.cc"
#include "m.c.inc/x.h"
int main(void) {
    printf("main %s %d\n", __FILE__, (int) sizeof(__FILE__));
    printf("siblings %s %d %s %s %s\n", mch, (int) sizeof(mch), mc2, mcc, mcinc);
#ifdef FORCED
    printf("forced %s %d %s\n", forced, (int) sizeof(forced), forced_in);
#endif
    return 0;
}
