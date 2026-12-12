options gen2

module import_pair public

require ../c_import.das

// Two C files imported as one program, the first calling the second.
%c_import~ pair_a.c pair_b.c %%
