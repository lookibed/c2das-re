const unsigned char all[] = {
#embed "blob.bin"
};
const unsigned char none[] = { 0,
#embed "limited.bin" limit(0)
};
const unsigned char fallback[] = { 0,
#embed "empty.bin" if_empty(1)
};
