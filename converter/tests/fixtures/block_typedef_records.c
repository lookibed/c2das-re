/* one typedef name naming an untagged struct in two functions: two records */
#include <stdio.h>
int f(void) { typedef struct { short a; char b; } R; return (int)sizeof(R); }
int g(void) { typedef struct { long a; char b; } R; return (int)sizeof(R); }
int main(void) { printf("%d %d\n", f(), g()); return 0; }
