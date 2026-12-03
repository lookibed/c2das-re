/* A record a `sizeof` defines in a selection or iteration statement's substatement or controlling expression
   ends with that statement (C99 6.8.4p3, 6.8.5p5): a member of the file-scope record's tag elsewhere in the
   statement is the file's record, in an `if`'s then and else arms and condition, a `while`, a `do`, a `for` and a
   `switch`. A record nested in a record a block defines is that block's too: a later member of its tag in the block
   is the nested record. */
#include <stdio.h>
struct T { int a; };
int if_then(int c) {
    if (c) return (int) sizeof(struct U1 { struct T m; });
    else (void) sizeof(struct T { char x[7]; });
    return 0;
}
int if_else(int c) {
    if (c) (void) sizeof(struct T { char x[7]; });
    else return (int) sizeof(struct U2 { struct T m; });
    return 0;
}
int if_cond(int c) {
    if (sizeof(struct U3 { struct T m; }) == 4 && c) (void) sizeof(struct T { char x[7]; });
    else return 1;
    return 2;
}
int while_body(int c) {
    int n = 0;
    while (sizeof(struct U4 { struct T m; }) == 4 && c--) n += (int) sizeof(struct T { char x[7]; });
    return n;
}
int do_body(int c) {
    int n = 0;
    do n += (int) sizeof(struct T { char x[7]; }); while (sizeof(struct U5 { struct T m; }) == 4 && --c);
    return n;
}
int for_body(int c) {
    int n = 0;
    for (; sizeof(struct U6 { struct T m; }) == 4 && c; c--) n += (int) sizeof(struct T { char x[7]; });
    return n;
}
int switch_body(void) {
    switch (sizeof(struct U7 { struct T m; })) case 4: return (int) sizeof(struct T { char x[7]; });
    return 0;
}
int nested(void) {
    (void) sizeof(struct O { struct T { char c[7]; } in; });
    return (int) sizeof(struct U { struct T m; });
}
int main(void) {
    printf("%d %d %d %d %d %d %d\n", if_then(1), if_else(0), if_cond(1), while_body(2), do_body(2), for_body(2), switch_body());
    printf("%d %d\n", nested(), (int) sizeof(struct T));
    return 0;
}
