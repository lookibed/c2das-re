struct S { char c; _Pragma("pack(2)") int i; };
_Static_assert(sizeof(struct S) == 8, "");
