/* C99 7.5p3: errno is zero at program startup, on every tier, whatever the host did before
   `main` (fix queue 193 review): read first, then printed by `perror` before any call fails */
#include <errno.h>
#include <stdio.h>

int main(void) {
    int e = errno;
    perror("start");
    printf("errno at start %d\n", e);
    return 0;
}
