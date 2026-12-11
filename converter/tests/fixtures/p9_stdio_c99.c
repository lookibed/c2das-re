/* the C99 <stdio.h> calls the crt module binds beside fputs and fputc (fix queue 193): `setbuf`
   unbuffers stdout so `perror`'s line on stderr lands in order, `puts`, `putchar` and `putc` on
   stdout, `getchar` reads back what `ungetc` pushed onto stdin, `rewind` on a temporary file;
   `errno` is set first, so `perror` prints one message whatever the host did before `main`;
   `scanf` and `vscanf` read stdin reopened on a file the program writes and removes */
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>

static int scan_list(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = vscanf(fmt, ap);
    va_end(ap);
    return r;
}

int main(void) {
    setbuf(stdout, NULL);
    int a = puts("puts line");
    int b = putchar('p');
    int c = putc('\n', stdout);
    errno = ERANGE;
    perror("perror prefix");
    ungetc('z', stdin);
    int g = getchar();
    FILE *f = tmpfile();
    fputs("xy", f);
    rewind(f);
    int first = fgetc(f);
    fclose(f);
    printf("%d %d %d %c %c\n", a >= 0, b, c, g, first);
    char name[L_tmpnam];
    tmpnam(name);
    FILE *w = fopen(name, "w");
    fputs("12 word 7", w);
    fclose(w);
    freopen(name, "r", stdin);
    int n = 0, m = 0;
    char text[8];
    int one = scanf("%d", &n);
    int two = scan_list(" %7s %d", text, &m);
    int end = scanf("%d", &n);
    remove(name);
    printf("%d %d %d %s %d %d\n", one, n, two, text, m, end);
    return 0;
}
