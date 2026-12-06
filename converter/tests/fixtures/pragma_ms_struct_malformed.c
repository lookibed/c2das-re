#include <stdio.h>
#pragma ms_struct=on
struct S { char a; int b:3; short c:2; };
int main(void){printf("%d\n",(int)sizeof(struct S));return 0;}
