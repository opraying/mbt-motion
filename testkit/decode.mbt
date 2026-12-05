///|
/// Decodes UTF-8 bytes, replacing malformed sequences.
pub fn decode(bytes : Bytes) -> String {
  @utf8.decode_lossy(bytes)
}
