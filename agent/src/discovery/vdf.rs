//! Bounded parsers for the subset of Valve KeyValues used by Steam's local files.
//! Never interpret directives, paths, launch strings, or embedded commands.
use anyhow::{bail, ensure, Result};

const MAX_DEPTH: usize = 48;
const MAX_ENTRIES: usize = 250_000;
const MAX_STRING: usize = 256 * 1024;

#[derive(Debug)]
pub enum Value {
    Text(String),
    Number(u64),
    Object(Object),
}
#[derive(Debug, Default)]
pub struct Object(pub Vec<(String, Value)>);
impl Object {
    pub fn get(&self, key: &str) -> Option<&Value> {
        let mut it = self.0.iter().filter(|(k, _)| k.eq_ignore_ascii_case(key));
        let value = &it.next()?.1;
        // Duplicate keys are ambiguous rather than silently taking the last.
        if it.next().is_some() {
            None
        } else {
            Some(value)
        }
    }
    pub fn object(&self, key: &str) -> Option<&Object> {
        self.get(key)?.object()
    }
    pub fn text(&self, key: &str) -> Option<&str> {
        match self.get(key)? {
            Value::Text(x) => Some(x),
            _ => None,
        }
    }
    pub fn number(&self, key: &str) -> Option<u64> {
        match self.get(key)? {
            Value::Text(x) => x.parse().ok(),
            Value::Number(x) => Some(*x),
            _ => None,
        }
    }
}
impl Value {
    pub fn object(&self) -> Option<&Object> {
        match self {
            Self::Object(x) => Some(x),
            _ => None,
        }
    }
}

enum Token {
    Open,
    Close,
    Text(String),
}
struct Text<'a> {
    input: &'a [u8],
    pos: usize,
    entries: usize,
}
impl Text<'_> {
    fn token(&mut self) -> Result<Option<Token>> {
        let bytes = self.input;
        loop {
            while bytes.get(self.pos).is_some_and(u8::is_ascii_whitespace) {
                self.pos += 1;
            }
            if bytes.get(self.pos..self.pos + 2) == Some(b"//") {
                while bytes.get(self.pos).is_some_and(|b| *b != b'\n') {
                    self.pos += 1;
                }
            } else {
                break;
            }
        }
        let Some(&first) = bytes.get(self.pos) else {
            return Ok(None);
        };
        self.pos += 1;
        match first {
            b'{' => Ok(Some(Token::Open)),
            b'}' => Ok(Some(Token::Close)),
            b'"' => {
                let mut out = Vec::new();
                loop {
                    let b = *bytes
                        .get(self.pos)
                        .ok_or_else(|| anyhow::anyhow!("unterminated VDF string"))?;
                    self.pos += 1;
                    match b {
                        b'"' => break,
                        b'\\' => {
                            let next = *bytes
                                .get(self.pos)
                                .ok_or_else(|| anyhow::anyhow!("invalid VDF escape"))?;
                            // Decode only quote and slash. Preserve e.g. Windows \t and \n in paths.
                            if matches!(next, b'"' | b'\\') {
                                out.push(next);
                                self.pos += 1;
                            } else {
                                out.push(b);
                            }
                        }
                        _ => out.push(b),
                    }
                    ensure!(out.len() <= MAX_STRING, "VDF string limit exceeded");
                }
                Ok(Some(Token::Text(String::from_utf8(out)?)))
            }
            _ => {
                let start = self.pos - 1;
                while bytes
                    .get(self.pos)
                    .is_some_and(|b| !b.is_ascii_whitespace() && !matches!(b, b'{' | b'}' | b'"'))
                {
                    self.pos += 1;
                }
                ensure!(self.pos - start <= MAX_STRING, "VDF string limit exceeded");
                let word = std::str::from_utf8(&bytes[start..self.pos])?;
                ensure!(
                    !word.starts_with('#') && !word.starts_with('['),
                    "unsupported VDF directive or conditional"
                );
                Ok(Some(Token::Text(word.to_owned())))
            }
        }
    }
    fn object(&mut self, depth: usize, nested: bool) -> Result<Object> {
        ensure!(depth <= MAX_DEPTH, "VDF nesting limit exceeded");
        let mut out = Object::default();
        loop {
            let key = match self.token()? {
                Some(Token::Text(x)) => x,
                Some(Token::Close) if nested => return Ok(out),
                None if !nested => return Ok(out),
                _ => bail!("invalid VDF object"),
            };
            self.entries += 1;
            ensure!(self.entries <= MAX_ENTRIES, "VDF entry limit exceeded");
            let value = match self.token()? {
                Some(Token::Text(x)) => Value::Text(x),
                Some(Token::Open) => Value::Object(self.object(depth + 1, true)?),
                _ => bail!("invalid VDF value"),
            };
            out.0.push((key, value));
        }
    }
}
pub fn text(input: &[u8]) -> Result<Object> {
    let input = input.strip_prefix(&[0xef, 0xbb, 0xbf]).unwrap_or(input);
    Text {
        input,
        pos: 0,
        entries: 0,
    }
    .object(0, false)
}

struct Binary<'a> {
    input: &'a [u8],
    pos: usize,
    entries: usize,
}
impl Binary<'_> {
    fn take(&mut self, n: usize) -> Result<&[u8]> {
        let end = self
            .pos
            .checked_add(n)
            .ok_or_else(|| anyhow::anyhow!("binary VDF overflow"))?;
        let value = self
            .input
            .get(self.pos..end)
            .ok_or_else(|| anyhow::anyhow!("truncated binary VDF"))?;
        self.pos = end;
        Ok(value)
    }
    fn zstr(&mut self) -> Result<String> {
        let rest = &self.input[self.pos..];
        let n = rest
            .iter()
            .take(MAX_STRING + 1)
            .position(|&b| b == 0)
            .ok_or_else(|| anyhow::anyhow!("invalid binary VDF string"))?;
        let out = std::str::from_utf8(self.take(n)?)?.to_owned();
        self.take(1)?;
        Ok(out)
    }
    fn object(&mut self, depth: usize) -> Result<Object> {
        ensure!(depth <= MAX_DEPTH, "binary VDF depth limit exceeded");
        let mut out = Object::default();
        loop {
            let kind = self.take(1)?[0];
            if kind == 8 {
                return Ok(out);
            }
            self.entries += 1;
            ensure!(
                self.entries <= MAX_ENTRIES,
                "binary VDF entry limit exceeded"
            );
            let key = self.zstr()?;
            let value = match kind {
                0 => Value::Object(self.object(depth + 1)?),
                1 => Value::Text(self.zstr()?),
                2 => Value::Number(u32::from_le_bytes(self.take(4)?.try_into()?) as u64),
                7 => Value::Number(u64::from_le_bytes(self.take(8)?.try_into()?)),
                // Unsupported values cause the whole file, not other sources, to be skipped.
                _ => bail!("unsupported binary VDF value type"),
            };
            out.0.push((key, value));
        }
    }
}
pub fn binary(input: &[u8]) -> Result<Object> {
    let mut parser = Binary {
        input,
        pos: 0,
        entries: 0,
    };
    let out = parser.object(0)?;
    ensure!(parser.pos == input.len(), "trailing binary VDF data");
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn text_duplicates_escapes_and_comments() {
        let obj = text(
            br#"// hello
        "Root" { "PaTh" "D:\\SteamLibrary" "x" "1" "X" "2" "name" "a\"b" } "#,
        )
        .unwrap();
        let r = obj.object("root").unwrap();
        assert_eq!(r.text("path"), Some(r"D:\SteamLibrary"));
        assert_eq!(r.text("name"), Some("a\"b"));
        assert!(r.get("x").is_none());
        assert!(text(br#""a" { "x" "1""#).is_err());
        assert!(text(b"#include \"other\"").is_err());
    }
    #[test]
    fn binary_unsigned_id_and_truncation() {
        let mut raw = vec![2, b'a', 0];
        raw.extend(u32::MAX.to_le_bytes());
        raw.push(8);
        assert_eq!(binary(&raw).unwrap().number("A"), Some(u32::MAX as u64));
        raw.pop();
        assert!(binary(&raw).is_err());
        assert!(binary(&[9, 0, 8]).is_err());
    }
}
