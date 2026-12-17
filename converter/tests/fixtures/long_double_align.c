#include <stdio.h>
#include <stddef.h>
/* long double is the C-IR's 64-bit double: its size, its alignment under _Alignof and GNU's
   __alignof__, and the layout of a record or union holding one equal its double twin's, as the
   -mlong-double-64 native build prints them; one named line per value, the long double one first */
typedef long double LD;
typedef double D;
struct SL { char c; long double v; };
struct SD { char c; double v; };
union UL { char c; long double v; };
union UD { char c; double v; };
long double vl = 1.5L;
double vd = 1.5;
int main(void) {
    printf("galign_ld %d\n", (int)__alignof__(long double));
    printf("galign_d %d\n", (int)__alignof__(double));
    printf("c11align_ld %d\n", (int)_Alignof(long double));
    printf("c11align_d %d\n", (int)_Alignof(double));
    printf("galign_var_ld %d\n", (int)__alignof__(vl));
    printf("galign_var_d %d\n", (int)__alignof__(vd));
    printf("galign_exprsum_ld %d\n", (int)__alignof__(vl + 1));
    printf("galign_exprsum_d %d\n", (int)__alignof__(vd + 1));
    printf("sizeof_ld %d\n", (int)sizeof(long double));
    printf("sizeof_d %d\n", (int)sizeof(double));
    printf("arr_sizeof_ld %d\n", (int)sizeof(long double[3]));
    printf("arr_sizeof_d %d\n", (int)sizeof(double[3]));
    printf("arr_galign_ld %d\n", (int)__alignof__(long double[3]));
    printf("arr_galign_d %d\n", (int)__alignof__(double[3]));
    printf("arr_c11align_ld %d\n", (int)_Alignof(long double[3]));
    printf("arr_c11align_d %d\n", (int)_Alignof(double[3]));
    printf("td_galign_ld %d\n", (int)__alignof__(LD));
    printf("td_galign_d %d\n", (int)__alignof__(D));
    printf("td_c11align_ld %d\n", (int)_Alignof(LD));
    printf("td_c11align_d %d\n", (int)_Alignof(D));
    printf("st_galign_ld %d\n", (int)__alignof__(struct SL));
    printf("st_galign_d %d\n", (int)__alignof__(struct SD));
    printf("st_c11align_ld %d\n", (int)_Alignof(struct SL));
    printf("st_c11align_d %d\n", (int)_Alignof(struct SD));
    printf("st_offsetof_ld %d\n", (int)offsetof(struct SL, v));
    printf("st_offsetof_d %d\n", (int)offsetof(struct SD, v));
    printf("st_sizeof_ld %d\n", (int)sizeof(struct SL));
    printf("st_sizeof_d %d\n", (int)sizeof(struct SD));
    printf("un_galign_ld %d\n", (int)__alignof__(union UL));
    printf("un_galign_d %d\n", (int)__alignof__(union UD));
    printf("un_sizeof_ld %d\n", (int)sizeof(union UL));
    printf("un_sizeof_d %d\n", (int)sizeof(union UD));
    struct SL sl = {'a', 2.5L};
    struct SD sd = {'a', 2.5};
    union UL ul;
    union UD ud;
    ul.v = 3.25L;
    ud.v = 3.25;
    long double al[3] = {1.0L, 2.0L, 4.0L};
    double ad[3] = {1.0, 2.0, 4.0};
    printf("st_value_ld %c %.17g\n", sl.c, (double)sl.v);
    printf("st_value_d %c %.17g\n", sd.c, sd.v);
    printf("un_value_ld %.17g\n", (double)ul.v);
    printf("un_value_d %.17g\n", ud.v);
    printf("arr_step_ld %d %.17g\n", (int)((char *)&al[2] - (char *)&al[0]), (double)al[2]);
    printf("arr_step_d %d %.17g\n", (int)((char *)&ad[2] - (char *)&ad[0]), ad[2]);
    return 0;
}
