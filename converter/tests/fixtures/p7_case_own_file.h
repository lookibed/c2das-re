/* The length of this comment places the `__builtin_constant_p` of the macro below at offsets of this header
   that lie inside the case label's offsets in p7_case_own_file.c: a rewrite read by its offsets alone, not
   by its file, would take the macro's body for the label's own text. Lengthen or shorten it and the
   two sets of offsets no longer meet. */
#define CPB(x) (__builtin_constant_p(x) + 1)
