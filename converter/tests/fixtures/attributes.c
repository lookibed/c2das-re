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
int g_aligned1 __attribute__((aligned(1))) = 10;
int g_section_cat __attribute__((section(".data." "cat"))) = 11;
_Thread_local int t_c11 __attribute__((tls_model("initial-exec"))) = 12;
typedef int WeakInt __attribute__((weak));
__attribute__((annotate("a", 3))) static int annotated2(int x) { return x + 13; }
static int param_attrs(int x __attribute__((weak)), int y __attribute__((cleanup(done)))) { return x + y; }
static void lg_plain(const char *f) __attribute__((format(printf, 1, 0)));
static void lg_plain(const char *f) { printf("%s", f); }
static void lg_two(const char *f) __attribute__((format(printf, 1, 2)));
static void lg_two(const char *f) { printf("%s", f); }
static int nn_var(int *p, ...) __attribute__((nonnull(2)));
static int nn_var(int *p, ...) { return *p + 1; }
static int wr_unused __attribute__((weakref("wr_missing")));
static int wr_sized __attribute__((weakref("wr_missing")));
static int wr_fn(void) __attribute__((weakref("wr_fn_missing")));
static int al_target(void) { return 12; }
int al_fn(void) __attribute__((alias("al_target")));
static int al_obj __attribute__((alias("g_aligned1")));
static int al_chain __attribute__((alias("al_obj")));
static int wr_dead __attribute__((weakref("wr_missing")));
static int wr_dead;
static int wr_redecl(void) __attribute__((weakref("wr_fn_missing")));
static int wr_redecl(void);
static int wr_shadow __attribute__((weakref("wr_missing")));
static int wr_unreached(void) { return wr_dead; }
static int wr_external __attribute__((weakref("wr_missing")));
inline int wr_inline_declared(void) { return &wr_external != 0; }
int wr_inline_declared(void);
int wr_external_unreached(void) { return wr_external + wr_inline_declared(); }
static int (*wr_unread_hook)(void) __attribute__((section("hk"))) = wr_external_unreached;
static int fall(int r) {
    switch (r) {
    case 0: r = 1; __attribute__((fallthrough));
    case 1: r += 3; __attribute__((fallthrough));
    default: { r *= 2; __attribute__((fallthrough)); }
    case 5: r++;
    }
    return r;
}

int main(void) {
    int __attribute__((constructor)) v_ctor = 4;
    int v_packed __attribute__((packed)) = 5;
    static int v_static_cleanup __attribute__((cleanup(done))) = 6;
    static int s_section __attribute__((section(".data.local"))) = 14;
    static int s_nosan __attribute__((no_sanitize("address"))) = 15;
    static __thread int s_tls __attribute__((tls_model("local-exec"))) = 16;
    WeakInt w = 17;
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
    printf("%d %d %d %d %d %d\n", g_aligned1, g_section_cat, t_c11, annotated2(x), param_attrs(1, 2), nn_var(&x));
    lg_plain("p\n");
    lg_two("q\n");
    printf("%d %d %d %d %d\n", fall(0), fall(5), s_section, s_nosan, s_tls + w);
    printf("%d %d %d\n", (int)sizeof(wr_sized), (int)sizeof(wr_fn()), al_target());
    if (0) printf("%d\n", wr_dead);
    {
        int wr_shadow = 18;
        printf("%d %d %d\n", wr_shadow, 0 && wr_dead, 1 ? 19 : wr_dead);
    }
    return 0;
}
