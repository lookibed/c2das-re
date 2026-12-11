/* the entry of the two-unit program of converter/tests/test_aot_cxx_names.das */
#include <stdio.h>

int lex_sum(int n);

int main(void) {
    printf("%d\n", lex_sum(5));
    return 0;
}
