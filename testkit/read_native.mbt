///|
#borrow(path)
extern "C" fn read_file_ffi(path : Bytes) -> Bytes = "motion_read_file"

///|
/// Reads a UTF-8 text file; an empty string when it cannot be read.
pub fn read_text(path : String) -> String {
  let c_path = @utf8.encode(path + "\u{0}")
  decode(read_file_ffi(c_path))
}
