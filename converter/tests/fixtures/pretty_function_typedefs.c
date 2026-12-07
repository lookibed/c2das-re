#include <stdio.h>

typedef int I;
typedef const I CI;
typedef volatile int VI;
typedef int *IP;
typedef int *const PC;
typedef int *restrict RIP;
typedef unsigned char byte;
typedef byte buf8[8];
typedef buf8 buf8b;
typedef byte m8[2][8];
typedef int fn_t(int);

static buf8 g_buf;

static int twice(int v) { return 2 * v; }

int p_qualified(CI a, VI b, PC c) { printf("[%s]\n", __PRETTY_FUNCTION__); return a + b + *c; }
int p_requalified(const CI a, volatile CI b, const volatile CI c, CI *d) { printf("[%s]\n", __PRETTY_FUNCTION__); return a + b + c + *d; }
CI r_qualified(void) { printf("[%s]\n", __PRETTY_FUNCTION__); return 1; }
const CI r_requalified(void) { printf("[%s]\n", __PRETTY_FUNCTION__); return 2; }
int p_array(buf8 a, const buf8 b, buf8 *c, const buf8 *d) { printf("[%s]\n", __PRETTY_FUNCTION__); return a[0] + b[1] + (*c)[2] + (*d)[3]; }
buf8 *r_array_ptr(void) { printf("[%s]\n", __PRETTY_FUNCTION__); return &g_buf; }
const buf8 *r_const_array_ptr(void) { printf("[%s]\n", __PRETTY_FUNCTION__); return &g_buf; }
int p_nested(m8 a, buf8b b, const buf8b *c, volatile buf8 *d) { printf("[%s]\n", __PRETTY_FUNCTION__); return a[1][2] + b[3] + (*c)[4] + (*d)[5]; }
int p_function(fn_t f, fn_t *g) { printf("[%s]\n", __PRETTY_FUNCTION__); return f(1) + g(2); }
int p_restrict(RIP a, const RIP b, IP restrict c, restrict RIP d) { printf("[%s]\n", __PRETTY_FUNCTION__); return *a + *b + *c + *d; }

int main(void) {
    int x = 3;
    CI ci = 4;
    m8 m = {{0}};
    for (int i = 0; i < 8; i++) {
        g_buf[i] = (byte)(i + 1);
    }
    int sum = p_qualified(1, 2, &x);
    sum += p_requalified(1, 2, 3, &ci);
    sum += r_qualified() + r_requalified();
    sum += p_array(g_buf, g_buf, &g_buf, &g_buf);
    sum += (*r_array_ptr())[0] + (*r_const_array_ptr())[1];
    m[1][2] = 9;
    sum += p_nested(m, g_buf, &g_buf, &g_buf);
    sum += p_function(twice, twice);
    sum += p_restrict(&x, &x, &x, &x);
    printf("%d\n", sum);
    return 0;
}
