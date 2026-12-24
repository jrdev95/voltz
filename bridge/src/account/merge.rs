//! Junta o que mudou neste aparelho com o que mudou nos outros.
//!
//! `base` é a cópia da última sincronização deste aparelho. Comparando com ela
//! dá para saber quem mexeu em cada item: o que sumiu daqui e estava na base foi
//! apagado aqui; o que está na nuvem e não na base foi posto por outro aparelho.
//! No primeiro login não há base, e tudo se soma.

use serde_json::{Map, Value};

pub(crate) type Items = Map<String, Value>;

/// `local_wins`: decide quando os dois lados mudaram o mesmo item.
pub(crate) fn merge_items(
    base: &Items,
    local: &Items,
    remote: &Items,
    local_wins: fn(&Value, &Value) -> bool,
) -> Items {
    let mut out = Items::new();
    for key in remote
        .keys()
        .chain(local.keys().filter(|k| !remote.contains_key(*k)))
    {
        let (b, l, r) = (base.get(key), local.get(key), remote.get(key));
        let pick = if l == b {
            r // aqui não mudou
        } else if r == b {
            l // só mudou aqui
        } else {
            match (l, r) {
                (Some(l), Some(r)) => Some(if local_wins(l, r) { l } else { r }),
                // Um apagou e o outro mexeu: perder dado é pior que sobrar.
                (l, r) => l.or(r),
            }
        };
        if let Some(v) = pick {
            out.insert(key.clone(), v.clone());
        }
    }
    out
}

/// A ordem dos addons é um valor só: vale a daqui se alguém mexeu nela aqui.
pub(crate) fn merge_order(
    base: &[String],
    local: &[String],
    remote: &[String],
    ids: &Items,
) -> Vec<String> {
    // Compara só o que existe nos dois: instalar ou remover não é reordenar.
    let common = |a: &[String], b: &[String]| -> Vec<String> {
        a.iter().filter(|x| b.contains(x)).cloned().collect()
    };
    let moved_here = !base.is_empty() && common(local, base) != common(base, local);
    let (first, second) = if moved_here {
        (local, remote)
    } else {
        (remote, local)
    };
    let mut out: Vec<String> = Vec::new();
    for id in first
        .iter()
        .chain(second)
        .chain(ids.keys().collect::<Vec<_>>())
    {
        if ids.contains_key(id) && !out.contains(id) {
            out.push(id.clone());
        }
    }
    out
}

/// O mais recente vence. Empate: o da nuvem, para os aparelhos concordarem.
pub(crate) fn newer(local: &Value, remote: &Value) -> bool {
    let at = |v: &Value| v.get("updatedAt").unwrap_or(v).as_i64().unwrap_or(0);
    at(local) > at(remote)
}

pub(crate) fn remote_wins(_: &Value, _: &Value) -> bool {
    false
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn m(v: Value) -> Items {
        v.as_object().unwrap().clone()
    }

    #[test]
    fn primeiro_login_soma_e_vale_o_ponto_mais_recente() {
        let local = m(
            json!({"serie": {"updatedAt": 5, "p": 1}, "so_aqui": {"updatedAt": 1}, "velha": {"updatedAt": 1}}),
        );
        let remote = m(
            json!({"serie": {"updatedAt": 3, "p": 9}, "so_la": {"updatedAt": 1}, "velha": {"updatedAt": 7}}),
        );
        let got = merge_items(&Items::new(), &local, &remote, newer);
        assert_eq!(got.len(), 4);
        assert_eq!(got["serie"]["p"], 1);
        assert_eq!(got["velha"]["updatedAt"], 7);
    }

    #[test]
    fn apagado_num_aparelho_some_dos_dois_e_nao_volta() {
        let base = m(json!({"a": 1, "b": 1, "c": 1}));
        // Aqui apagou "a"; no outro, "b".
        let got = merge_items(
            &base,
            &m(json!({"b": 1, "c": 1})),
            &m(json!({"a": 1, "c": 1})),
            newer,
        );
        assert_eq!(got, m(json!({"c": 1})));
    }

    #[test]
    fn apagado_la_mas_mudado_aqui_fica() {
        let got = merge_items(
            &m(json!({"a": 1})),
            &m(json!({"a": 2})),
            &Items::new(),
            newer,
        );
        assert_eq!(got, m(json!({"a": 2})));
    }

    #[test]
    fn ordem_dos_addons() {
        let v = |s: &str| s.split_whitespace().map(str::to_owned).collect::<Vec<_>>();
        let ids = m(json!({"a": 1, "b": 1, "c": 1, "d": 1}));
        // Reordenou aqui; no outro entrou o "d".
        let got = merge_order(&v("a b c"), &v("c a b"), &v("a b c d"), &ids);
        assert_eq!(got, v("c a b d"));
        // Reordenou lá; aqui só instalou o "d".
        let got = merge_order(&v("a b c"), &v("a b c d"), &v("b a c"), &ids);
        assert_eq!(got, v("b a c d"));
        // Primeiro login: a ordem da nuvem vem antes.
        let got = merge_order(&[], &v("a d"), &v("c b"), &ids);
        assert_eq!(got, v("c b a d"));
    }
}
