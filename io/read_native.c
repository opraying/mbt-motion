#include <moonbit.h>
#include <stdio.h>

MOONBIT_FFI_EXPORT moonbit_bytes_t motion_read_file(moonbit_bytes_t path) {
  FILE *f = fopen((const char *)path, "rb");
  if (f == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  fseek(f, 0, SEEK_END);
  long n = ftell(f);
  fseek(f, 0, SEEK_SET);
  moonbit_bytes_t out = moonbit_make_bytes((int32_t)n, 0);
  size_t got = fread(out, 1, (size_t)n, f);
  fclose(f);
  (void)got;
  return out;
}
