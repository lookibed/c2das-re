/* a literal an argument puts beside a name of the body that prefixes a literal (u, U, u8, R, LR): clang's tokens keep the two apart, its -E prints them side by side (`u"s"`), which reads back as one literal; `L` it prints with a blank between */
#define I(x) x
#define J(a, b) I(a)I(b)
J(u, "s") J(U, 'a') J(u, 'a') J(u8, "s") J(R, "(r)") J(LR, "(r)") J(L, "s")
