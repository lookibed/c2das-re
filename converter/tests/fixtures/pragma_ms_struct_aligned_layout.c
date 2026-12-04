#include <stdio.h>
#include <stddef.h>
#include <string.h>
typedef int A8 __attribute__((aligned(8)));
typedef int B8 __attribute__((aligned(8)));
typedef int A1 __attribute__((aligned(1)));
typedef char C4 __attribute__((aligned(4)));
#pragma ms_struct on
struct S1 { char a; A8 b; char c; };
struct S2 { char a; int b __attribute__((aligned(16))); char c; };
struct S3 { char a : 4; int b : 4 __attribute__((aligned(8))); char c; };
struct __attribute__((aligned(16))) S4 { char a : 3; int b : 5; };
struct S5 { char a : 2; B8 b : 6; char c; };
struct S6 { char a : 3; int : 0; int b : 4 __attribute__((aligned(8))); char c; };
struct S7 { char a; B8 : 0; char b; };
struct S12 { char a; A1 b; };
struct S13 { char a : 4; long long b : 4 __attribute__((aligned(2))); char c; };
union U14 { char a : 3; int b __attribute__((aligned(8))); };
struct S15 { char a; struct S1 in; char b : 4; short c : 4; };
struct S16 { char a : 4; C4 b : 4; char c : 4; };
struct __attribute__((packed)) S17 { char a; int b __attribute__((aligned(4))); };
struct S22 { char a; A1 b : 3; char c; };
struct S19 { short a : 3; A8 b : 3; short c : 3; };
#pragma pack(2)
struct S8 { char a; int b __attribute__((aligned(8))); char c; };
struct S11 { char a; short b : 3; } __attribute__((aligned(8)));
#pragma pack(1)
struct S9 { char a; A8 b; };
struct S20 { char a : 4; B8 b : 4; char c; };
#pragma pack(4)
struct S10 { char a : 4; long long b : 40 __attribute__((aligned(16))); char c; };
struct S21 { char a; B8 : 0; char b; };
#pragma pack()
#pragma ms_struct off
#define SZ(T) printf("%s %d %d\n", #T, (int)sizeof(T), (int)_Alignof(T))
int main(void) {
    SZ(struct S1); SZ(struct S2); SZ(struct S3); SZ(struct S4); SZ(struct S5); SZ(struct S6); SZ(struct S7);
    SZ(struct S8); SZ(struct S9); SZ(struct S10); SZ(struct S11); SZ(struct S12); SZ(struct S13); SZ(union U14);
    SZ(struct S15); SZ(struct S16); SZ(struct S17); SZ(struct S19); SZ(struct S20); SZ(struct S21);
    printf("off %d %d %d %d %d %d %d\n", (int)offsetof(struct S1, b), (int)offsetof(struct S1, c), (int)offsetof(struct S2, b), (int)offsetof(struct S2, c), (int)offsetof(struct S3, c), (int)offsetof(struct S5, c), (int)offsetof(struct S6, c));
    printf("off %d %d %d %d %d %d %d\n", (int)offsetof(struct S7, b), (int)offsetof(struct S8, b), (int)offsetof(struct S8, c), (int)offsetof(struct S9, b), (int)offsetof(struct S10, c), (int)offsetof(struct S12, b), (int)offsetof(struct S13, c));
    printf("off %d %d %d %d\n", (int)offsetof(struct S15, in), (int)offsetof(struct S17, b), (int)offsetof(struct S20, c), (int)offsetof(struct S21, b));
    return 0;
}
