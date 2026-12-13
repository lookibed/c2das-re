/* what a program wrote to its own file before it ends (queue row 247): `exit` and the return
   from `main` flush every open stream (C99 7.20.4.3, 5.1.2.2.3), `abort` need not (7.20.4.1);
   argv[1] the file, argv[2] the way out: exit, return or abort, printed unterminated on stdout */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc < 3) {
        return 2;
    }
    FILE *f = fopen(argv[1], "w");
    if (!f) {
        return 2;
    }
    fputs("hello\n", f);
    printf("before %s", argv[2]);
    if (strcmp(argv[2], "exit") == 0) {
        exit(0);
    }
    if (strcmp(argv[2], "abort") == 0) {
        abort();
    }
    return 0;
}
