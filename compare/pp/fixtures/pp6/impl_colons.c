/* a colon an argument puts beside a colon of the body: clang's tokens are three colons, its -E prints `:::`, which reads back as `::` and `:` (a known difference, queue row 287) */
#define F(x) :x:
F(:)
