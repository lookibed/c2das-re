options gen2
options _nolint = "STYLE042" // the converted C the import splices, not house code (`../ARCHITECTURE.md` section 7)

module import_unsolid public

require ../c_import.das

// `unsolid.c` imported by a module that writes no `options solid_context` and requires c_import
// without `public`.
%c_import~ unsolid.c %%
