#include <stdio.h>
int main_g = 3;
int other_g = 5;
static int read_main(void) { return main_g; }
static int read_other(void) { return other_g; }
int main(void) {
    printf("read_main %d read_other %d\n", read_main(), read_other());
    return 0;
}
