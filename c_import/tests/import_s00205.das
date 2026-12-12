options gen2
options _nolint = "STYLE011" // the converted C the import splices, not house code (`../ARCHITECTURE.md` section 7)
options solid_context

module import_s00205 public

require ../c_import.das public

// The c-testsuite file 00205 (`suites/c_testsuite/fetch.sh` fetches it) imported: its conversion
// needs more than the default stack of the macro's context.
%c_import~ ../../suites/c_testsuite/fetch/c-testsuite/tests/single-exec/00205.c %%
