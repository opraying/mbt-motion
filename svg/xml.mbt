///|
priv struct Element {
  name : String
  attrs : Map[String, String]
  children : Array[Element]
}

///|
priv suberror XmlError {
  Bad(String)
}

///|
priv struct Reader {
  chars : Array[Char]
  mut pos : Int32
}

///|
fn is_space(c : Char) -> Bool {
  c == ' ' || c == '\n' || c == '\t' || c == '\r'
}

///|
fn Reader::done(self : Reader) -> Bool {
  self.pos >= self.chars.length()
}

///|
fn Reader::starts(self : Reader, lit : String) -> Bool {
  let n = lit.length()
  if self.pos + n > self.chars.length() {
    return false
  }
  let mut i = 0
  for c in lit {
    if self.chars[self.pos + i] != c {
      return false
    }
    i += 1
  }
  true
}

///|
/// Moves past the next occurrence of `lit`.
fn Reader::skip_past(self : Reader, lit : String) -> Unit raise XmlError {
  while !self.done() {
    if self.starts(lit) {
      self.pos += lit.length()
      return
    }
    self.pos += 1
  }
  raise Bad("unterminated markup, expected \{lit}")
}

///|
fn Reader::skip_space(self : Reader) -> Unit {
  while !self.done() && is_space(self.chars[self.pos]) {
    self.pos += 1
  }
}

///|
fn Reader::name(self : Reader) -> String {
  let start = self.pos
  while !self.done() {
    let c = self.chars[self.pos]
    if is_space(c) || c == '=' || c == '>' || c == '/' || c == '<' {
      break
    }
    self.pos += 1
  }
  String::from_array(self.chars[start:self.pos])
}

///|
fn decode_entities(s : String) -> String {
  if !s.contains("&") {
    return s
  }
  s
  .replace(old="&lt;", new="<")
  .replace(old="&gt;", new=">")
  .replace(old="&quot;", new="\"")
  .replace(old="&apos;", new="'")
  .replace(old="&amp;", new="&")
}

///|
fn Reader::element(self : Reader) -> Element raise XmlError {
  self.pos += 1
  let raw = self.name()
  let name = match raw.strip_prefix("svg:") {
    Some(rest) => rest.to_owned()
    None => raw
  }
  let attrs : Map[String, String] = Map([])
  let children = []
  while true {
    self.skip_space()
    if self.done() {
      raise Bad("unterminated tag <\{name}>")
    }
    if self.starts("/>") {
      self.pos += 2
      return { name, attrs, children, }
    }
    if self.starts(">") {
      self.pos += 1
      break
    }
    let key = self.name()
    if key.is_empty() {
      raise Bad("bad attribute in <\{name}>")
    }
    self.skip_space()
    if self.starts("=") {
      self.pos += 1
      self.skip_space()
      if self.done() {
        raise Bad("unterminated tag <\{name}>")
      }
      let quote = self.chars[self.pos]
      if quote != '"' && quote != '\'' {
        raise Bad("unquoted attribute \{key} in <\{name}>")
      }
      self.pos += 1
      let start = self.pos
      while !self.done() && self.chars[self.pos] != quote {
        self.pos += 1
      }
      if self.done() {
        raise Bad("unterminated attribute \{key} in <\{name}>")
      }
      attrs[key] = decode_entities(
        String::from_array(self.chars[start:self.pos]),
      )
      self.pos += 1
    } else {
      attrs[key] = ""
    }
  }
  while true {
    while !self.done() && self.chars[self.pos] != '<' {
      self.pos += 1
    }
    if self.done() {
      raise Bad("missing </\{name}>")
    }
    if self.starts("<!--") {
      self.skip_past("-->")
    } else if self.starts("<![CDATA[") {
      self.skip_past("]]>")
    } else if self.starts("<?") {
      self.skip_past("?>")
    } else if self.starts("</") {
      self.skip_past(">")
      return { name, attrs, children, }
    } else if self.starts("<!") {
      self.skip_past(">")
    } else {
      children.push(self.element())
    }
  }
  abort("unreachable")
}

///|
/// The root element of an XML document; prologs, comments and doctypes are
/// skipped.
fn parse_xml(source : String) -> Element raise XmlError {
  let r : Reader = { chars: source.to_array(), pos: 0, }
  while !r.done() {
    if r.starts("<!--") {
      r.skip_past("-->")
    } else if r.starts("<?") {
      r.skip_past("?>")
    } else if r.starts("<!") {
      // A doctype may hold an internal subset in brackets.
      let mut depth = 0
      while !r.done() {
        let c = r.chars[r.pos]
        r.pos += 1
        if c == '[' {
          depth += 1
        } else if c == ']' {
          depth -= 1
        } else if c == '>' && depth <= 0 {
          break
        }
      }
    } else if r.starts("<") {
      return r.element()
    } else {
      r.pos += 1
    }
  }
  raise Bad("no root element")
}
