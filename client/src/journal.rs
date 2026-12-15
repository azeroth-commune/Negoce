//! Le Journal de négoce envoyé à Bourselourde (Negoce#188) : les lots et les annonces, pour mesurer ce qui se vend vraiment.
//! Part : achats d'un lot, mises en vente, ventes, retours du perso de négoce ; objet, quantités, prix, dates, identifiant
//! d'annonce (NATURES, NOMBRES). Ne part jamais : courriers et destinataires, noms et identifiants de persos, achats pour
//! soi, fabrications, marchands, or possédé. Le serveur refuse tout champ hors de ces listes.
use crate::{fond, AGENT};
use serde_json::{json, Map, Value};
use std::{fs, path::Path, time::Duration};

const NATURES: &[&str] = &["achat_hv", "mise_hv", "vente_hv", "retour_hv", "annonce_finie"];
const NOMBRES: &[&str] = &["t", "id", "qty", "money", "unit", "annonce", "seance", "revente", "pm", "qo", "duration", "terme",
    "deposit", "devant", "memePrix"];
const CAUSES: &[&str] = &["annule", "expire"];

// ------------------------------------------------------------------------------------------- SavedVariables → Value

/// Un lecteur des SavedVariables, telles que le jeu les écrit : `Nom = {…}`, clés ["texte"] ou [nombre] ou aucune (liste),
/// textes, nombres, booléens, commentaires de fin de ligne. Une table devient toujours un objet (clés en texte).
struct Lecteur<'a> { t: &'a [u8], i: usize }

impl Lecteur<'_> {
    fn blancs(&mut self) {
        loop {
            while self.t.get(self.i).is_some_and(u8::is_ascii_whitespace) { self.i += 1; }
            if !self.t[self.i..].starts_with(b"--") { return; }
            while self.t.get(self.i).is_some_and(|c| *c != b'\n') { self.i += 1; }
        }
    }
    fn prendre(&mut self, c: u8) -> Option<()> {
        self.blancs();
        (self.t.get(self.i) == Some(&c)).then(|| self.i += 1)
    }
    fn texte(&mut self) -> Option<String> {
        self.prendre(b'"')?;
        let mut o = vec![];
        loop {
            let c = *self.t.get(self.i)?;
            self.i += 1;
            match c {
                b'"' => return Some(String::from_utf8_lossy(&o).into_owned()),
                b'\\' => {
                    let e = *self.t.get(self.i)?;
                    self.i += 1;
                    match e {
                        b'n' => o.push(b'\n'),
                        b'r' => o.push(b'\r'),
                        b't' => o.push(b'\t'),
                        b'0'..=b'9' => {
                            let mut n = (e - b'0') as u32;
                            for _ in 0..2 {
                                let Some(d) = self.t.get(self.i).filter(|d| d.is_ascii_digit()) else { break };
                                n = n * 10 + (d - b'0') as u32;
                                self.i += 1;
                            }
                            o.push(u8::try_from(n).ok()?);
                        }
                        e => o.push(e), // \" \\ et le saut de ligne échappé
                    }
                }
                c => o.push(c),
            }
        }
    }
    fn mot(&mut self) -> Option<&str> {
        self.blancs();
        let d = self.i;
        while self.t.get(self.i).is_some_and(|c| c.is_ascii_alphanumeric() || b"+-._#()".contains(c)) { self.i += 1; }
        std::str::from_utf8(&self.t[d..self.i]).ok().filter(|m| !m.is_empty())
    }
    /// `prof` : profondeur restante (une table sans fin ne fait pas déborder la pile).
    fn valeur(&mut self, prof: u32) -> Option<Value> {
        self.blancs();
        match *self.t.get(self.i)? {
            b'"' => self.texte().map(Value::String),
            b'{' => {
                self.i += 1;
                let (mut m, mut rang) = (Map::new(), 0u64);
                let prof = prof.checked_sub(1)?;
                while self.prendre(b'}').is_none() {
                    let cle = if self.prendre(b'[').is_some() {
                        self.blancs();
                        let k = if self.t.get(self.i) == Some(&b'"') { self.texte()? } else { self.mot()?.to_string() };
                        self.prendre(b']')?;
                        self.prendre(b'=')?;
                        k
                    } else { rang += 1; rang.to_string() };
                    let v = self.valeur(prof)?;
                    if !v.is_null() { m.insert(cle, v); }
                    let _ = self.prendre(b',');
                }
                Some(Value::Object(m))
            }
            _ => match self.mot()? {
                "true" => Some(json!(true)),
                "false" => Some(json!(false)),
                "nil" => Some(Value::Null),
                // un nombre que JSON ne sait pas écrire (inf, nan) : absent
                n => Some(n.parse::<i64>().map(|x| json!(x)).or_else(|_| n.parse::<f64>().map(|x| json!(x))).unwrap_or(Value::Null)),
            },
        }
    }
}

fn variable(texte: &str, nom: &str) -> Option<Value> {
    let debut = format!("{nom} = ");
    let i = if texte.starts_with(&debut) { 0 } else { texte.find(&format!("\n{debut}"))? + 1 };
    Lecteur { t: texte.as_bytes(), i: i + debut.len() }.valeur(64)
}

// ------------------------------------------------------------------------------------------- ce qui part

/// Le corps de PUT /journal tiré des SavedVariables du Négoce, et son nombre d'opérations ; None : illisible ou rien à envoyer.
pub fn corps(texte: &str) -> Option<(String, usize)> {
    let db = variable(texte, "NegoceDB")?;
    let negoce = |who: &str| db["marchand"][who]["actif"] == json!(true);
    let mut ops: Vec<(u64, &Map<String, Value>)> = db["ledger"].as_object()?.iter()
        .filter_map(|(k, o)| Some((k.parse().ok()?, o.as_object()?))).collect();
    ops.sort_by_key(|o| o.0);
    let ops: Vec<Value> = ops.into_iter().filter_map(|(_, o)| {
        let kind = o.get("kind")?.as_str().filter(|k| NATURES.contains(k))?;
        if !negoce(o.get("who")?.as_str()?) || !o.get("t")?.is_number() { return None; }
        if kind == "achat_hv" && (!o.contains_key("seance") || o.get("soi") == Some(&json!(true))) { return None; } // un lot seulement
        let mut r = Map::from_iter([("kind".to_string(), json!(kind))]);
        for k in NOMBRES { if let Some(v) = o.get(*k).filter(|v| v.is_number()) { r.insert(k.to_string(), v.clone()); } }
        if let Some(c) = o.get("cause").filter(|c| c.as_str().is_some_and(|c| CAUSES.contains(&c))) { r.insert("cause".into(), c.clone()); }
        Some(Value::Object(r))
    }).collect();
    (!ops.is_empty()).then(|| (json!({ "v": 1, "ops": ops }).to_string(), ops.len()))
}

/// Envoie le Journal du fichier `sv` s'il a changé depuis le dernier envoi réussi (son empreinte dans `etat`). Jamais bloquant
/// pour le barème : rend ce qu'il y a à noter, None s'il n'y avait rien à faire.
// ponytail: deux comptes WoW avec la même clé se remplacent au serveur (le dernier joué l'emporte) ; une clé par compte si ça arrive
pub fn envoyer(url: &str, cle: &str, sv: &Path, etat: &Path) -> Option<String> {
    let texte = String::from_utf8_lossy(&fs::read(sv).ok()?).into_owned();
    let Some((corps, n)) = corps(&texte) else {
        return variable(&texte, "NegoceDB").is_none().then(|| "journal pas envoyé : SavedVariables du Négoce illisibles".to_string());
    };
    let empreinte = fond::empreinte(format!("{url} {cle} {corps}").as_bytes());
    if fs::read_to_string(etat).is_ok_and(|e| e == empreinte) { return None; }
    let r = ureq::put(&format!("{}/journal", url.trim_end_matches('/'))).config()
        .http_status_as_error(false).timeout_global(Some(Duration::from_secs(60))).build() // un serveur muet ne bloque pas le fond
        .header("Authorization", &format!("Bearer {cle}")).header("User-Agent", AGENT).header("Content-Type", "application/json")
        .send(corps.as_str());
    Some(match r {
        Ok(r) if r.status().as_u16() == 200 => match fs::write(etat, empreinte) {
            Ok(()) => format!("journal envoyé : {n} opérations de négoce (lots et annonces)"),
            Err(e) => format!("journal envoyé, état non gardé ({e}) : il repartira au prochain passage"),
        },
        Ok(r) => format!("journal pas envoyé (le serveur répond {}), nouvel essai au prochain passage", r.status().as_u16()),
        Err(e) => format!("journal pas envoyé ({e}), nouvel essai au prochain passage"),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{BufRead, Read, Write};

    const SV: &str = r#"
AutreDB = {
["x"] = 1,
}
NegoceDB = {
["fantomes"] = {
[644304703] = 1797328115,
},
["cleBareme"] = "secret-cle",
["marchand"] = {
["Player-1-NEGOCE"] = {
["actif"] = true,
},
["Player-1-AUTRE"] = {
["actif"] = false,
},
},
["ledger"] = {
{
["kind"] = "achat_hv",
["who"] = "Player-1-NEGOCE",
["name"] = "Étoffe \"fine\"\n\195\169",
["t"] = 100,
["id"] = 2589,
["qty"] = 20,
["money"] = -1000.5,
["seance"] = 90,
["mail"] = true,
}, -- [1]
{ ["kind"] = "achat_hv", ["who"] = "Player-1-NEGOCE", ["t"] = 101, ["id"] = 1, ["qty"] = 1, ["seance"] = 90, ["soi"] = true },
{ ["kind"] = "achat_hv", ["who"] = "Player-1-NEGOCE", ["t"] = 102, ["id"] = 666 },
{ ["kind"] = "courrier_envoye", ["who"] = "Player-1-NEGOCE", ["t"] = 103, ["dest"] = "Copine", ["sujet"] = "Coucou", ["objets"] = { { ["id"] = 5 } } },
{ ["kind"] = "constat", ["who"] = "Player-1-NEGOCE", ["t"] = 104, ["money"] = 777777 },
{ ["kind"] = "mise_hv", ["who"] = "Player-1-AUTRE", ["t"] = 105, ["id"] = 667 },
{ ["kind"] = "mise_hv", ["who"] = "Player-1-NEGOCE", ["t"] = 106, ["id"] = 2589, ["annonce"] = 7, ["unit"] = "Durgan", ["devant"] = 0 },
{ ["kind"] = "retour_hv", ["who"] = "Player-1-NEGOCE", ["t"] = 107, ["id"] = 2589, ["annonce"] = 7, ["cause"] = "expire", ["src"] = "boite" },
{ ["kind"] = "retour_hv", ["who"] = "Player-1-NEGOCE", ["t"] = 108, ["id"] = 2589, ["cause"] = "un nom" },
},
}
"#;

    #[test]
    fn seuls_les_lots_et_les_annonces() {
        let (c, n) = corps(SV).unwrap();
        assert_eq!(n, 4);
        assert_eq!(serde_json::from_str::<Value>(&c).unwrap(), json!({ "v": 1, "ops": [
            { "kind": "achat_hv", "t": 100, "id": 2589, "qty": 20, "money": -1000.5, "seance": 90 },
            { "kind": "mise_hv", "t": 106, "id": 2589, "annonce": 7, "devant": 0 },
            { "kind": "retour_hv", "t": 107, "id": 2589, "annonce": 7, "cause": "expire" },
            { "kind": "retour_hv", "t": 108, "id": 2589 }] }));
        for prive in ["Player", "Durgan", "Copine", "Coucou", "toffe", "secret", "777777", "666", "un nom"] { assert!(!c.contains(prive), "{prive} est parti"); }
    }

    #[test]
    fn lecture_des_savedvariables() {
        assert_eq!(variable(SV, "NegoceDB").unwrap()["ledger"]["1"]["name"], "Étoffe \"fine\"\né");
        assert_eq!(variable(SV, "AutreDB").unwrap(), json!({ "x": 1 }));
        assert_eq!(variable("A = { 1.5, nil, \"}\", [4] = 1e+3, [\"i\"] = inf }", "A").unwrap(), json!({ "1": 1.5, "3": "}", "4": 1000.0 }));
        for casse in ["A = {", "A = { [\"x\"] = ", "A = { [1 = 2 }", "A = \"x", "B = 1", "A = ", "A = { } --"] {
            let v = variable(casse, "A"); // coupé ou abîmé : rien, jamais de plantage
            assert!(v.is_none() || casse == "A = { } --", "{casse} → {v:?}");
        }
        assert!(variable(&format!("A = {}", "{".repeat(100_000)), "A").is_none(), "trop profond");
        assert_eq!(variable("A = { [\"n\"] = -nan(ind), 2 }", "A").unwrap(), json!({ "1": 2 }));
        assert!(corps("NegoceDB = {\n[\"ledger\"] = {\n},\n}\n").is_none(), "rien à envoyer");
    }

    /// Un serveur local qui répond `statuts` dans l'ordre ; rend l'URL et les demandes reçues (en-têtes, corps).
    fn serveur(statuts: &'static [&'static str]) -> (String, std::thread::JoinHandle<Vec<(String, String)>>) {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}", l.local_addr().unwrap());
        (url, std::thread::spawn(move || statuts.iter().map(|s| {
            let (mut c, _) = l.accept().unwrap();
            let mut r = std::io::BufReader::new(c.try_clone().unwrap());
            let (mut tete, mut long) = (String::new(), 0);
            loop {
                let mut x = String::new();
                r.read_line(&mut x).unwrap();
                if x == "\r\n" { break; }
                if let Some(n) = x.to_lowercase().strip_prefix("content-length:") { long = n.trim().parse().unwrap(); }
                tete += &x;
            }
            let mut corps = vec![0; long];
            r.read_exact(&mut corps).unwrap();
            write!(c, "HTTP/1.1 {s}\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{{}}").unwrap();
            (tete, String::from_utf8(corps).unwrap())
        }).collect()))
    }

    #[test]
    fn envoye_seulement_s_il_a_change() {
        let d = std::env::temp_dir().join(format!("negoce-donnees-envoi-{}", std::process::id()));
        fs::create_dir_all(&d).unwrap();
        let (sv, etat) = (d.join("Negoce.lua"), d.join("journal_envoye"));
        assert_eq!(envoyer("http://127.0.0.1:1", "k", &sv, &etat), None, "pas de fichier");
        fs::write(&sv, "NegoceDB = {\n[\"ledger\"] = {").unwrap();
        assert!(envoyer("http://127.0.0.1:1", "k", &sv, &etat).unwrap().contains("illisibles"), "coupé : dit");
        fs::write(&sv, SV).unwrap();
        assert!(envoyer("http://127.0.0.1:1", "k", &sv, &etat).unwrap().contains("nouvel essai"), "réseau en panne");
        let (url, h) = serveur(&["503 Service Unavailable", "200 OK", "200 OK"]);
        assert!(envoyer(&url, "k", &sv, &etat).unwrap().contains("503"));
        assert!(envoyer(&url, "k", &sv, &etat).unwrap().starts_with("journal envoyé : 4"));
        assert_eq!(envoyer(&url, "k", &sv, &etat), None, "inchangé");
        fs::write(&sv, SV.replace("[\"t\"] = 106", "[\"t\"] = 109")).unwrap();
        assert!(envoyer(&url, "k", &sv, &etat).unwrap().starts_with("journal envoyé"));
        let recu = h.join().unwrap();
        assert!(recu[1].0.to_lowercase().starts_with("put /journal http/1.1") && recu[1].0.contains("Bearer k"), "{}", recu[1].0);
        assert_eq!(recu[1].1, corps(SV).unwrap().0);
        fs::remove_dir_all(&d).unwrap();
    }
}
