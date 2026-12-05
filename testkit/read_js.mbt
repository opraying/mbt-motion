///|
extern "js" fn read_file_js(path : String) -> String =
  #|(p) => { try { return globalThis.process.getBuiltinModule("fs").readFileSync(p, "utf8") } catch (e) { return "" } }

///|
/// Reads a UTF-8 text file; an empty string when it cannot be read.
pub fn read_text(path : String) -> String {
  read_file_js(path)
}
