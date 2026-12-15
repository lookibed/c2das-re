options gen2
options _nolint = "STYLE042" // the converted C the import splices, not house code (`../ARCHITECTURE.md` section 7)
options solid_context

module import_pair public

require ../c_import.das public

// Two C files imported as one program, the first calling the second.
%c_import~ pair_a.c pair_b.c %%
