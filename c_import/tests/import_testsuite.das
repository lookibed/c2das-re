options gen2
options _nolint = "LINT014,STYLE024,STYLE034,STYLE042" // the converted C the import splices, not house code (`../ARCHITECTURE.md` section 7)
options solid_context

module import_testsuite public

require ../c_import.das public

// The c-testsuite file 00170 (`suites/c_testsuite/fetch.sh` fetches it) imported.
%c_import~ ../../suites/c_testsuite/fetch/c-testsuite/tests/single-exec/00170.c %%
