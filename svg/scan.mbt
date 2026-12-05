///|
/// A cursor over the numbers of path data, point lists and transforms.
priv struct Scanner {
  chars : Array[Char]
  mut pos : Int32
}

///|
fn Scanner::new(s : String) -> Scanner {
  { chars: s.to_array(), pos: 0, }
}

///|
fn Scanner::done(self : Scanner) -> Bool {
  self.pos >= self.chars.length()
}

///|
fn Scanner::peek(self : Scanner) -> Char? {
  if self.done() {
    None
  } else {
    Some(self.chars[self.pos])
  }
}

///|
/// Skips whitespace and at most one comma.
fn Scanner::skip_sep(self : Scanner) -> Unit {
  let mut comma = false
  while !self.done() {
    let c = self.chars[self.pos]
    if is_space(c) {
      self.pos += 1
    } else if c == ',' && !comma {
      comma = true
      self.pos += 1
    } else {
      break
    }
  }
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn Scanner::digits(self : Scanner) -> Int32 {
  let start = self.pos
  while !self.done() && is_digit(self.chars[self.pos]) {
    self.pos += 1
  }
  self.pos - start
}

///|
/// A number: sign, digits, fraction, exponent. `1.5.5` is two numbers and
/// `1-2` is two numbers, as in path data.
fn Scanner::number(self : Scanner) -> Double? {
  self.skip_sep()
  let start = self.pos
  if self.done() {
    return None
  }
  if self.chars[self.pos] == '-' || self.chars[self.pos] == '+' {
    self.pos += 1
  }
  let mut count = self.digits()
  if !self.done() && self.chars[self.pos] == '.' {
    self.pos += 1
    count += self.digits()
  }
  if count == 0 {
    self.pos = start
    return None
  }
  if !self.done() &&
    (self.chars[self.pos] == 'e' || self.chars[self.pos] == 'E') {
    let mark = self.pos
    self.pos += 1
    if !self.done() &&
      (self.chars[self.pos] == '-' || self.chars[self.pos] == '+') {
      self.pos += 1
    }
    if self.digits() == 0 {
      self.pos = mark
    }
  }
  let text = String::from_array(self.chars[start:self.pos])
  let text = if text.has_prefix("+") { text[1:].to_owned() } else { text }
  Some(@string.parse_double(text) catch { _ => 0.0 })
}

///|
/// An arc flag: a single `0` or `1`, possibly glued to what follows.
fn Scanner::flag(self : Scanner) -> Bool? {
  self.skip_sep()
  match self.peek() {
    Some('0') => {
      self.pos += 1
      Some(false)
    }
    Some('1') => {
      self.pos += 1
      Some(true)
    }
    _ => None
  }
}

///|
/// Every number in `s`, or whatever precedes the first stray character.
fn numbers(s : String) -> Array[Double] {
  let sc = Scanner::new(s)
  let out = []
  while sc.number() is Some(x) {
    out.push(x)
  }
  out
}

///|
fn length_unit(unit : String) -> Double? {
  match unit {
    "" | "px" => Some(1.0)
    "pt" => Some(4.0 / 3.0)
    "pc" => Some(16.0)
    "mm" => Some(96.0 / 25.4)
    "cm" => Some(96.0 / 2.54)
    "in" => Some(96.0)
    _ => None
  }
}

///|
/// A length in user units (`12`, `12px`, `3mm`); a percentage resolves
/// against `whole`.
fn parse_length(s : String, whole~ : Double = 1.0) -> Double? {
  let sc = Scanner::new(s.trim().to_owned())
  guard sc.number() is Some(x) else { return None }
  let rest = String::from_array(sc.chars[sc.pos:]).trim().to_owned()
  if rest == "%" {
    return Some(x / 100.0 * whole)
  }
  match length_unit(rest) {
    Some(k) => Some(x * k)
    None => None
  }
}
