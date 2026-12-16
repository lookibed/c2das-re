// A union initializer naming an anonymous member: gcc-torture pr87053's form (the first of two
// anonymous structs, through a const object), the second one by its designator, nested anonymous
// members, a volatile object, a union inside a record's and an array's initializer, a compound
// literal passed to a call, and constant expressions as the member's values.
#include <stdio.h>
#include <string.h>

const union {
    struct { char x[4]; char y[4]; };
    struct { char z[8]; };
} torture = {{"1234", "567"}};

union pair { struct { char x[4]; char y[4]; }; struct { char z[8]; }; };
union pair by_z = { .z = "1234567" };
union pair by_y = { .y = "ab" };
union pair both = { { .y = "cd", .x = "ef" } };

union nested { struct { union { int a; float f; }; int b; }; long long w; };
union nested outer = { { { 5 }, 6 } };

union two { struct { short a, b; }; int w; };
static volatile union two shared = { { 3, 4 } };

struct holder { int t; union { struct { int a, b; }; long long w; } u; };
struct holder held = { 1, { { 2, 3 } } };
union two row[2] = { { { 4, 5 } }, { { 6, 7 } } };
struct tagged { int tag; union { struct { short x, y; }; int whole; }; };
struct tagged tagged = { 9, { { 10, 11 } } };

int target = 41;
enum { WIDTH = 3 << 2 };
union pointed { struct { int *p; int k; }; long long w[2]; };
union pointed pointed = { { &target, (int)sizeof(union pointed) * 2 + 1 } };
union text { struct { char c[WIDTH]; }; int i; } text = { { "abc" } };

static int sum(union two u) { return u.a + u.b; }

int main(void) {
    union nested local = { { { 7 }, 8 } };
    const volatile union two fixed = { { 5, 6 } };
    struct holder inner = { 1, { { 12, 13 } } };
    // the volatile objects are read whole, into copies
    union two seen_shared = shared;
    union two seen_fixed = fixed;
    printf("%d %c %s\n", (int)strlen(torture.z), torture.x[3], torture.y);
    printf("%d %s %s %s %c\n", (int)strlen(by_z.z), by_y.y, both.x, both.y, by_z.x[0]);
    printf("%d %d %d %d\n", outer.a, outer.b, local.a, local.b);
    printf("%d %d %d %d\n", seen_shared.a, seen_shared.b, seen_fixed.a, seen_fixed.b);
    printf("%d %d %d %d %d %d %d %d %d %d\n", held.t, held.u.a, held.u.b, row[0].a, row[1].b, tagged.tag, tagged.x, tagged.y, inner.u.a, inner.u.b);
    printf("%d %d %s %d\n", *pointed.p, pointed.k, text.c, (int)sizeof text);
    printf("%d\n", sum((union two){ { 20, 22 } }));
    return 0;
}
