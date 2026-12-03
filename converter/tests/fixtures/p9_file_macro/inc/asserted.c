/* The file the own `assert` names: the main file by its path under the program root, its folder. */
#include <assert.h>
int main(void) {
    int n = 1;
    assert(n > 0);
    return n - 1;
}
