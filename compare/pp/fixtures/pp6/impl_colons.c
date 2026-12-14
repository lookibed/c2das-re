/* a colon an argument puts beside a colon of the body, and one beside a `::`: clang's tokens are three colons and `:` `::`, its -E prints `:::` for both, which reads back as `::` `:`; the oracle reads clang's own tokens (ARCHITECTURE_TOKEN_ORACLE.md#pp6) */
#define F(x) :x:
F(:)
#define I(x) x
#define J(a, b) I(a)I(b)
J(:, ::)
