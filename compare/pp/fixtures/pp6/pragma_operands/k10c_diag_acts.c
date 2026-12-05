#pragma GCC diagnostic ignored "-Wbogus-xyz"
int a;
#pragma GCC diagnostic pop
int b;
#pragma GCC diagnostic push x
int c;
#pragma GCC diagnostic ignored "-Wunused" x
int d;
#pragma GCC diagnostic ignored "bad"
int e;
#pragma GCC diagnostic pop x
int f;
#pragma clang diagnostic ignored "-Wunused"
int g;
#pragma GCC diagnostic
int h;
