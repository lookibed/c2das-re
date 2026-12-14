options gen2
options _nolint = "STYLE042" // the converted C the import splices, not house code (`../ARCHITECTURE.md` section 7)
options solid_context

module import_defines public

require ../c_import.das public

// `scaled.c` imported with `SCALE` defined for its preprocessor.
%c_import~ scaled.c | SCALE=3 %%
