/* `fgetpos` and `fsetpos` over the own header's `fpos_t` (fix queue 193 review): a position saved,
   read on, restored, read again; one saved after `ungetc` and one at the end of the file; an array
   of positions, one inside a struct, one assigned from another; and `sizeof(fpos_t)` */
#include <stdio.h>

struct mark {
    int tag;
    fpos_t at;
};

int main(void) {
    FILE *f = tmpfile();
    fputs("abcdefgh", f);
    rewind(f);
    fpos_t start;
    fpos_t marks[3];
    struct mark m;
    int got = fgetpos(f, &start);
    int a = fgetc(f);
    fgetpos(f, &marks[0]);
    int b = fgetc(f);
    fgetc(f);
    m.tag = 7;
    fgetpos(f, &m.at);
    int set = fsetpos(f, &start);
    int again = fgetc(f);
    fsetpos(f, &marks[0]);
    int b2 = fgetc(f);
    fsetpos(f, &m.at);
    int d = fgetc(f);
    ungetc('Z', f);
    fgetpos(f, &marks[1]);
    int z = fgetc(f);
    while (fgetc(f) != EOF) {
    }
    fgetpos(f, &marks[2]);
    int eof_before = feof(f) != 0;
    fpos_t copy = marks[0];
    fsetpos(f, &copy);
    int eof_after = feof(f) != 0;
    int b3 = fgetc(f);
    fsetpos(f, &marks[2]);
    int end = fgetc(f);
    fclose(f);
    printf("%d %c %c %d %c %c %c %c %d %d %c %d %d %d\n", got, a, b, set, again, b2, d, z, eof_before, eof_after, b3, end, m.tag, (int)sizeof(fpos_t));
    return 0;
}
