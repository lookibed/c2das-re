/* the value of every va_list twin the emitter maps (fix queue 193 audit B3): vprintf, vfprintf,
   vsprintf, vsnprintf, vscanf, vfscanf and vsscanf each called through a pointer with a va_list */
#include <stdarg.h>
#include <stdio.h>

static int with_fmt(int (*f)(const char *, va_list), const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = f(fmt, ap);
    va_end(ap);
    return r;
}

static int with_file(int (*f)(FILE *, const char *, va_list), FILE *s, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = f(s, fmt, ap);
    va_end(ap);
    return r;
}

static int with_buf(int (*f)(char *, const char *, va_list), char *buf, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = f(buf, fmt, ap);
    va_end(ap);
    return r;
}

static int with_size(int (*f)(char *, size_t, const char *, va_list), char *buf, size_t n, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = f(buf, n, fmt, ap);
    va_end(ap);
    return r;
}

static int with_src(int (*f)(const char *, const char *, va_list), const char *src, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = f(src, fmt, ap);
    va_end(ap);
    return r;
}

int main(void) {
    char buf[32];
    int a = with_fmt(vprintf, "vprintf %d\n", 1);
    int b = with_file(vfprintf, stdout, "vfprintf %s\n", "two");
    int c = with_buf(vsprintf, buf, "vsprintf %d", 3);
    printf("%s\n", buf);
    int d = with_size(vsnprintf, buf, 6, "vsnprintf %d", 4);
    printf("%s\n", buf);
    int n = 0, m = 0, k = 0;
    int e = with_src(vsscanf, "5", "%d", &n);
    FILE *t = tmpfile();
    fputs("6", t);
    rewind(t);
    int f = with_file(vfscanf, t, "%d", &m);
    fclose(t);
    char name[L_tmpnam];
    tmpnam(name);
    FILE *w = fopen(name, "w");
    fputs("7", w);
    fclose(w);
    freopen(name, "r", stdin);
    int g = with_fmt(vscanf, "%d", &k);
    remove(name);
    printf("%d %d %d %d %d %d %d %d %d %d\n", a, b, c, d, e, n, f, m, g, k);
    return 0;
}
