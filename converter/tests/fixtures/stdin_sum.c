/* the sum of the bytes on stdin (queue row 242): what `main.das --run` is piped reaches getc(stdin) */
#include <stdio.h>

int main(void) {
    int c, n = 0, count = 0;
    while ((c = getc(stdin)) != EOF) {
        n += c;
        count++;
    }
    printf("%d %d\n", n, count);
    return 0;
}
