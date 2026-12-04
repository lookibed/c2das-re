#include <stdio.h>

static void done(int *p) { printf("cleanup %d\n", *p); }

int g_ctor __attribute__((constructor)) = 5;
int g_cleanup __attribute__((cleanup(done))) = 3;
int g_naked __attribute__((naked)) = 6;
int g_ms __attribute__((ms_struct)) = 7;
struct TU { char c; int i; } __attribute__((transparent_union));
typedef struct { int a; } NotUnion __attribute__((transparent_union));
__thread int t_model __attribute__((tls_model("initial-exec"))) = 4;
int g_weak __attribute__((weak)) = 2;
int g_section __attribute__((section(".data.fixture"), used)) = 8;

enum __attribute__((enum_extensibility(open))) Open { O1 = 1, O2 = 2 };
enum __attribute__((flag_enum)) Flags { F1 = 1, F2 = 2, F4 = 4 };
struct __attribute__((gcc_struct)) Bits { char a : 4; int b : 4; };

__attribute__((annotate("x"))) static int annotated(int x) { return x + 1; }
__attribute__((format_arg(1))) static const char *tr(const char *s) { return s; }
__attribute__((no_sanitize("address"))) static int unsanitized(int x) { return x + 2; }
static int no_escape(int *p __attribute__((noescape))) { return *p + 3; }
__attribute__((overloadable)) static int overloaded(int x) { return x + 4; }
__attribute__((returns_twice)) static int twice(int x) { return x + 5; }
static int never_called(void) __attribute__((unavailable));
__attribute__((cold, noinline)) static int cold_one(int x) { return x + 6; }
__attribute__((__always_inline__, __unused__)) static inline int hot_one(int x) { return x + 7; }
__attribute__((weak)) int weak_defined(void) { return 9; }

int main(void) {
    int __attribute__((constructor)) v_ctor = 4;
    int v_packed __attribute__((packed)) = 5;
    static int v_static_cleanup __attribute__((cleanup(done))) = 6;
    int x = 41;
    struct TU tu = { 1, 2 };
    enum Open o = O2;
    enum Flags f = F4;
    t_model++;
    printf("%d %d %d %d %d\n", g_ctor, g_cleanup, g_naked, g_ms, g_weak + g_section);
    printf("%d %d %d %d\n", (int)sizeof(struct TU), tu.c, tu.i, (int)sizeof(NotUnion));
    printf("%d %d %d %d\n", t_model, (int)o, (int)f, (int)sizeof(struct Bits));
    printf(tr("%d %d %d %d %d\n"), annotated(x), unsanitized(x), no_escape(&x), overloaded(x), twice(x));
    printf("%d %d %d\n", cold_one(x), hot_one(x), weak_defined());
    printf("%d %d %d\n", v_ctor, v_packed, v_static_cleanup);
    return 0;
}
