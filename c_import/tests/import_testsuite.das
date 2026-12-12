options gen2
options solid_context

module import_testsuite public

require ../c_import.das

// The c-testsuite file 00170 (`suites/c_testsuite/fetch.sh` fetches it) imported.
%c_import~ ../../suites/c_testsuite/fetch/c-testsuite/tests/single-exec/00170.c %%
