int not_defined_here(int x);
int calls_it(int x) { return not_defined_here(x); }
