//! Leitor de bencode só com o necessário para respostas de scrape.
//!
//! Limites contra respostas maliciosas: profundidade máxima e tamanho já
//! limitado por quem chama (o corpo HTTP é cortado antes).

use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Value {
    Int(i64),
    Bytes(Vec<u8>),
    List(Vec<Value>),
    Dict(BTreeMap<Vec<u8>, Value>),
}

impl Value {
    pub fn get(&self, key: &[u8]) -> Option<&Value> {
        match self {
            Value::Dict(d) => d.get(key),
            _ => None,
        }
    }

    pub fn as_int(&self) -> Option<i64> {
        match self {
            Value::Int(i) => Some(*i),
            _ => None,
        }
    }
}

const MAX_DEPTH: usize = 16;

/// Decodifica um valor completo; sobra de bytes no fim é erro.
pub fn decode(input: &[u8]) -> Option<Value> {
    let mut pos = 0;
    let v = parse(input, &mut pos, 0)?;
    (pos == input.len()).then_some(v)
}

fn parse(s: &[u8], pos: &mut usize, depth: usize) -> Option<Value> {
    if depth > MAX_DEPTH {
        return None;
    }
    match *s.get(*pos)? {
        b'i' => {
            *pos += 1;
            let end = *pos + s[*pos..].iter().position(|&c| c == b'e')?;
            let n = std::str::from_utf8(&s[*pos..end]).ok()?.parse().ok()?;
            *pos = end + 1;
            Some(Value::Int(n))
        }
        b'l' => {
            *pos += 1;
            let mut items = Vec::new();
            while *s.get(*pos)? != b'e' {
                items.push(parse(s, pos, depth + 1)?);
            }
            *pos += 1;
            Some(Value::List(items))
        }
        b'd' => {
            *pos += 1;
            let mut dict = BTreeMap::new();
            while *s.get(*pos)? != b'e' {
                let Value::Bytes(k) = parse_bytes(s, pos)? else {
                    return None;
                };
                let v = parse(s, pos, depth + 1)?;
                dict.insert(k, v);
            }
            *pos += 1;
            Some(Value::Dict(dict))
        }
        b'0'..=b'9' => parse_bytes(s, pos),
        _ => None,
    }
}

fn parse_bytes(s: &[u8], pos: &mut usize) -> Option<Value> {
    let colon = *pos + s.get(*pos..)?.iter().position(|&c| c == b':')?;
    let len: usize = std::str::from_utf8(&s[*pos..colon]).ok()?.parse().ok()?;
    let start = colon + 1;
    let end = start.checked_add(len)?;
    let bytes = s.get(start..end)?.to_vec();
    *pos = end;
    Some(Value::Bytes(bytes))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resposta_de_scrape() {
        let mut raw = b"d5:filesd20:".to_vec();
        raw.extend_from_slice(&[7u8; 20]);
        raw.extend_from_slice(b"d8:completei12e10:downloadedi50e10:incompletei3eeee");
        let v = decode(&raw).unwrap();
        let file = v.get(b"files").unwrap().get(&[7u8; 20]).unwrap();
        assert_eq!(file.get(b"complete").unwrap().as_int(), Some(12));
        assert_eq!(file.get(b"incomplete").unwrap().as_int(), Some(3));
    }

    #[test]
    fn rejeita_lixo_e_truncado() {
        assert_eq!(decode(b"d5:files"), None);
        assert_eq!(decode(b"i12"), None);
        assert_eq!(decode(b"99999999999:a"), None);
        assert_eq!(decode(b"i1ei2e"), None); // sobra
        assert_eq!(decode(b"di1ei2ee"), None); // chave não é texto
        let deep = "l".repeat(100) + &"e".repeat(100);
        assert_eq!(decode(deep.as_bytes()), None);
    }
}
