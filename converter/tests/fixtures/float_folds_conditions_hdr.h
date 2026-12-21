/* the unit's one FENV_ROUND pragma, at file scope: it holds into the including file */
#pragma STDC FENV_ROUND FE_UPWARD
static int hdr_if(void) { if (1.0 / 3 * 3 != 1) return 1; return 2; }
