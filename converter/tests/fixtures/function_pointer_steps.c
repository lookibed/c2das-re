// GNU pointer arithmetic over a function and over `void` steps by 1 byte in a size clang folds; an
// array of function pointers steps by 8 (fix queue row 422)
#include <stdio.h>

static int fn(void) { return 1; }
static int gn(void) { return 2; }
typedef int (*fp_t)(void);
static int (*farr[3])(void) = { fn, gn, fn };
static char cb[8];

static int eq_step[((char *)(fn + 1) == (char *)fn + 1) + 1];
static int eq_back[((char *)(fn - 1) == (char *)fn - 1) + 1];
static int bytes[(char *)(fn + 2) - (char *)fn];
static int bytes_addr[(char *)(&fn + 2) - (char *)fn];
static int bytes_left[(char *)(2 + fn) - (char *)fn];
static int bytes_typedef[(char *)((fp_t)fn + 2) - (char *)fn];
static int bytes_back[(char *)fn - (char *)(fn - 2) + 1];
static int count[(fn + 3) - fn];
static int other_fn[(fn + 1 == gn) + 2];
static int ordered[(fn >= fn) + 1];
static int fn_array[(char *)(farr + 1) - (char *)farr];
static int fn_array_count[(farr + 2) - farr];
static int fn_pointer_size[sizeof(fp_t)];
static int void_count[(void *)(cb + 4) - (void *)cb];
static int void_bytes[(char *)((void *)cb + 3) - cb];
static int void_ordered[((void *)cb + 1 > (void *)cb) + 1];

#define N(a) printf("%s %d\n", #a, (int)(sizeof a / sizeof a[0]))

int main(void) {
    N(eq_step);
    N(eq_back);
    N(bytes);
    N(bytes_addr);
    N(bytes_left);
    N(bytes_typedef);
    N(bytes_back);
    N(count);
    N(other_fn);
    N(ordered);
    N(fn_array);
    N(fn_array_count);
    N(fn_pointer_size);
    N(void_count);
    N(void_bytes);
    N(void_ordered);
    printf("call %d\n", farr[1]());
    return 0;
}
