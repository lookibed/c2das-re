/* A file-scope enum tag defined again in blocks: each block's enum is its own type from its
   definition to the end of its scope (a block, an if, a for), an earlier use in the same statement
   names the outer enum, and the block's constants hide the file's until the block ends. */
#include <stdio.h>
enum E { A, B };
static int outer(enum E e) { return e == B ? 100 : 200; }
static int take(int x) { return x; }
static void shapes(void) {
    enum E o = B;
    printf("%d %d\n", (int) sizeof(enum E), A + B);
    {
        enum E { A = 5, X = 12, B = 30 };
        enum E in = X;
        typeof(in) t2 = B;
        int c = (int) (enum E) 31;
        typedef enum E TE;
        TE te = A;
        printf("%d %d %d %d %d %d %d\n", in, A, B, t2, c, te, outer(o));
        {
            enum E { B = 77 } third = B;
            printf("%d %d\n", third, B);
        }
        printf("%d\n", B);
        for (enum E { F1 = 40, F2 } i = F1; i <= F2; i++) {
            printf("f %d\n", i);
        }
        {
            int k = take(sizeof(enum E) + sizeof(enum E { Q = 3 }));
            typedef enum E TQ;
            TQ z = Q;
            printf("%d %d %d\n", k, Q + B, z);
        }
    }
    printf("%d %d %d\n", o, A, B);
}
static void param(void) {
    int r = 0;
    {
        enum E { B = 9 };
        int (*fp)(enum E x) = 0;
        r = fp == 0 ? B : 0;
    }
    printf("%d %d\n", r, B);
}
static void statements(void) {
    int n = (int) sizeof(enum E) + (int) sizeof(enum E { X = 12 });
    enum E after = B;
    if (sizeof(enum E { Y = 7, Z }) == 4) {
        enum E w = B;
        printf("w %d\n", w);
    }
    for (int i = (int) sizeof(enum E { P = 3 }); i < 4; i++) {
        printf("i %d %d\n", i, (int) B);
    }
    printf("%d %d %d\n", n, after, B);
}
int main(void) {
    shapes();
    param();
    statements();
    return 0;
}
