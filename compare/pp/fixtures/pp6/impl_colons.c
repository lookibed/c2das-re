/* clang and gcc disagree on a colon an argument puts beside a colon of the body: clang prints `:::`, which reads back as `::` and `:`, gcc keeps the colons apart */
#define F(x) :x:
F(:)
