/* the index cases of converter/tests/fixtures/offsetof_index.c as static initializers and a function's
   return: clang sign-extends the index from its own width; Dumper A writes clang's offset, the
   builder the same, under both dialects */
#include <stddef.h>
struct Cell { short s; int x; };
struct T { char c; struct Cell cells[5]; };
enum E { E0, E1 };
unsigned long long v0 = offsetof(struct T, cells[(unsigned char)200].x);
unsigned long long v1 = offsetof(struct T, cells[(unsigned char)127].x);
unsigned long long v2 = offsetof(struct T, cells[(unsigned char)128].s);
unsigned long long v3 = offsetof(struct T, cells[(unsigned char)-1].s);
unsigned long long v4 = offsetof(struct T, cells[(unsigned short)65535].s);
unsigned long long v5 = offsetof(struct T, cells[(unsigned short)32767].s);
unsigned long long v6 = offsetof(struct T, cells[(unsigned short)32768].s);
unsigned long long v7 = offsetof(struct T, cells[0x80000000u].s);
unsigned long long v8 = offsetof(struct T, cells[0x7fffffffu].s);
unsigned long long v9 = offsetof(struct T, cells[-1u].x);
unsigned long long v10 = offsetof(struct T, cells[-1ul].x);
unsigned long long v11 = offsetof(struct T, cells[200u].s);
unsigned long long v12 = offsetof(struct T, cells[0xffffffffffffffffull].x);
unsigned long long v13 = offsetof(struct T, cells[-1].x);
unsigned long long v14 = offsetof(struct T, cells[-3].s);
unsigned long long v15 = offsetof(struct T, cells[(signed char)-128].s);
unsigned long long v16 = offsetof(struct T, cells[(short)-2].x);
unsigned long long v17 = offsetof(struct T, cells[-1ll].x);
unsigned long long v18 = offsetof(struct T, cells[5000000000ll].s);
unsigned long long v19 = offsetof(struct T, cells[-5000000000ll].s);
unsigned long long v20 = offsetof(struct T, cells[(char)200].x);
unsigned long long v21 = offsetof(struct T, cells[(char)1].x);
unsigned long long v22 = offsetof(struct T, cells[(enum E)1].x);
unsigned long long v23 = offsetof(struct T, cells[(enum E)0xffffffffu].x);
unsigned long long v24 = offsetof(struct T, cells[E1].s);
unsigned long long v25 = offsetof(struct T, cells[(_Bool)1].x);
unsigned long long v26 = offsetof(struct T, cells[(_Bool)0].x);
unsigned long r(void) { return offsetof(struct T, cells[(unsigned char)200].x) + offsetof(struct T, cells[-1u].x); }
