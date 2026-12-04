#include <stdio.h>
#include <stddef.h>
typedef int A1 __attribute__((aligned(1)));
typedef long long L4 __attribute__((aligned(4)));
typedef short H1 __attribute__((aligned(1)));
typedef double D2 __attribute__((aligned(2)));
typedef char *P1 __attribute__((aligned(1)));
enum E { EX = 1 };
typedef enum E E1 __attribute__((aligned(1)));
typedef struct { int x; } T1 __attribute__((aligned(1)));
typedef _Bool B1 __attribute__((aligned(1)));
typedef A1 A1b;
struct N1 { char a; A1 b; };
#pragma ms_struct on
struct M1 { char a; A1 b; };
struct M2 { char a; L4 b; };
struct M3 { char a; long double b; };
struct M4 { char a; A1 b[2]; };
struct M7 { char a; A1 b __attribute__((packed)); };
struct M8 { char a; P1 b; };
struct M9 { char a; E1 b; };
struct M10 { char a; T1 b; };
struct M11 { char a; B1 b; };
struct M12 { char a; H1 b; };
struct M13 { char a; D2 b; };
struct M14 { char a; A1b b; };
struct M15 { char a; int b __attribute__((aligned(1))); };
struct __attribute__((packed)) M16 { char a; A1 b; };
union M17 { char a; A1 b; };
#pragma pack(2)
struct M6 { char a; L4 b; };
#pragma pack()
#pragma ms_struct off
#define SZ(T) printf("%s %d %d\n", #T, (int)sizeof(T), (int)_Alignof(T))
int main(void) {
    SZ(struct N1); SZ(struct M1); SZ(struct M2); SZ(struct M3); SZ(struct M4); SZ(struct M6); SZ(struct M7);
    SZ(struct M8); SZ(struct M9); SZ(struct M10); SZ(struct M11); SZ(struct M12); SZ(struct M13); SZ(struct M14); SZ(struct M15);
    SZ(struct M16); SZ(union M17);
    printf("off %d %d %d %d %d %d %d %d %d %d %d %d %d %d\n", (int)offsetof(struct M1, b), (int)offsetof(struct M2, b), (int)offsetof(struct M3, b), (int)offsetof(struct M4, b),
           (int)offsetof(struct M6, b), (int)offsetof(struct M7, b), (int)offsetof(struct M8, b), (int)offsetof(struct M9, b), (int)offsetof(struct M10, b),
           (int)offsetof(struct M11, b), (int)offsetof(struct M12, b), (int)offsetof(struct M13, b), (int)offsetof(struct M14, b), (int)offsetof(struct M15, b));
    printf("off %d\n", (int)offsetof(struct M16, b));
    return 0;
}
