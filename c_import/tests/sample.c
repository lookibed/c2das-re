#include <stdio.h>
struct point { int x; int y; };
union bits { int i; float f; };
static int counter;
int add_points(struct point *a, struct point b) {
    counter++;
    a->x += b.x;
    a->y += b.y;
    return a->x + a->y;
}
int float_bits(float f) { union bits u; u.f = f; return u.i; }
int calls(void) { return counter; }
int main(void) {
    struct point p = {1, 2};
    struct point q = {3, 4};
    printf("sum=%d calls=%d bits=%d\n", add_points(&p, q), calls(), float_bits(1.0f));
    return 0;
}
