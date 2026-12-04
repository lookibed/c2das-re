/* A header a quote include finds beside a header whose path has `.` parts keeps them, as clang
   names it; a `#pragma once` header and a guarded one reached by several spellings are one file. */
#include <stdio.h>
#include "sub/./h2.h"
#include "./inc/../sub/h4.h"
#include "inc/once.h"
#include "./inc/once.h"
#include "inc/../inc/once.h"
#include "sub/guarded.h"
#include "sub/./guarded.h"
#include "./sub/../sub/guarded.h"
int main(void) {
    printf("m %s\n", __FILE__);
    printf("h2 %s h3 %s\n", h2, h3);
    printf("h4 %s h5 %s\n", h4, h5);
    printf("once %d %s guarded %d %s\n", once_count, once_name, guarded_count, guarded_name);
    return 0;
}
