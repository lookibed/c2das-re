/* clang reads a named UCN in a name and prints the name in UTF-8, gcc as the UCN \U000000e9; the
   preprocessor reads no named UCN */
int caf\N{LATIN SMALL LETTER E WITH ACUTE} = 1;
