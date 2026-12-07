#include <stdio.h>

enum E { E0, E1 };
struct S { int x; };

void r_void(void) { printf("[%s] %d\n", __PRETTY_FUNCTION__, (int)sizeof(__PRETTY_FUNCTION__)); }
static void *r_void_ptr(void) { printf("[%s] %d\n", __PRETTY_FUNCTION__, (int)sizeof(__PRETTY_FUNCTION__)); return 0; }
const void *r_const_void_ptr(void *a, const void *b) { printf("[%s]\n", __PRETTY_FUNCTION__); return a ? a : b; }
void p_void_ptrs(void *a, const void *b, void **c, volatile void *d) { printf("[%s]\n", __PRETTY_FUNCTION__); }
long double r_long_double(long double a) { printf("[%s]\n", __PRETTY_FUNCTION__); return a; }
_Bool r_bool(_Bool a) { printf("[%s]\n", __PRETTY_FUNCTION__); return a; }
unsigned char r_uchar(unsigned char a) { printf("[%s]\n", __PRETTY_FUNCTION__); return a; }
signed char r_schar(signed char a) { printf("[%s]\n", __PRETTY_FUNCTION__); return a; }
char r_char(char a) { printf("[%s]\n", __PRETTY_FUNCTION__); return a; }
long long r_llong(unsigned long long a, long b, unsigned short c) { printf("[%s]\n", __PRETTY_FUNCTION__); return 0; }
float r_float(double a) { printf("[%s]\n", __PRETTY_FUNCTION__); return 0; }
enum E r_enum(enum E a) { printf("[%s]\n", __PRETTY_FUNCTION__); return a; }
struct S r_struct(struct S a) { printf("[%s]\n", __PRETTY_FUNCTION__); return a; }
struct S *r_struct_ptr(const struct S *a) { printf("[%s]\n", __PRETTY_FUNCTION__); return 0; }

int main(void) {
    struct S s = {1};
    r_void();
    r_void_ptr();
    r_const_void_ptr(0, 0);
    p_void_ptrs(0, 0, 0, 0);
    r_long_double(1.0L);
    r_bool(1);
    r_uchar(1);
    r_schar(1);
    r_char(1);
    r_llong(1, 1, 1);
    r_float(1.0);
    r_enum(E1);
    r_struct(s);
    r_struct_ptr(&s);
    return 0;
}
