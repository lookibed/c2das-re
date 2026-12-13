options gen2
options _nolint = "STYLE042" // the converted C the import splices, not house code (`../ARCHITECTURE.md` section 7)
options solid_context

module import_plain public

require ../c_import.das public

// `plain.c` imported: a C file with no `struct` or `union`, so its splice carries no emitter
// layout check, only the macro's own marker.
%c_import~ plain.c %%
