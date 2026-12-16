//! negoce-donnees : télécharge le barème de Bourselourde (ADR 0007, Negoce#116) et l'écrit dans l'add-on Negoce_Donnees,
//! lu par le Négoce au /reload. La clé de lecture est lue à chaque passage dans les SavedVariables du Négoce (champ « Clé
//! du barème » de ses options, Negoce#122). En retour, il envoie les lots et les annonces du Journal de négoce, pour améliorer
//! le barème (Negoce#188) : ce qui part et ce qui ne part jamais est dans journal.rs.
//!
//!     negoce-donnees                  premier lancement : s'installe, s'inscrit au démarrage de la session et se lance en
//!                                     fond ; installé : un passage toutes les 15 min, mise à jour seule une fois par jour
//!     negoce-donnees --une-fois       un seul passage, sur le terminal (atelier, timer systemd)
//!     negoce-donnees --voir-envoi     montre ce qui part du Journal de négoce, sans rien envoyer
//!     negoce-donnees --desinstaller   retire l'entrée de démarrage et l'exécutable installé
//!     negoce-donnees --url <url>      une autre adresse de l'API (gardée dans la config)
//!     negoce-donnees --dossier <d>    le dossier du jeu, s'il n'est pas trouvé seul (gardé dans la config)
//!
//! Journal : journal.txt dans le dossier de config (%APPDATA%, ~/Library/Application Support, ~/.config /negoce-donnees).
#![cfg_attr(not(test), windows_subsystem = "windows")]
mod fond;
mod journal;

use serde_json::{Map, Value};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use std::{env, fs, io, process, thread};

/// L'adresse de l'API (Worker de Bourselourde) ; une autre : --url ou la config.
const URL_DEFAUT: &str = "https://bourselourde.vdauge.workers.dev";
/// Un User-Agent explicite : Cloudflare refuse certains clients par défaut (403, « error code: 1010 »).
const AGENT: &str = concat!("Negoce-client/", env!("CARGO_PKG_VERSION"));
const PERIODE: Duration = Duration::from_secs(15 * 60);
const TOC: &str = "## Interface: 16001\n## Title: Négoce (données)\n\
## Notes: Le barème de Bourselourde, écrit toutes les 15 min par l'exécutable negoce-donnees. Lu par le Négoce au /reload.\n\
Donnees.lua\n";

/// Les noms longs de la question `bareme`, raccourcis comme dans Donnees.lua (le script de l'atelier de l'auteur).
const CLES: &[(&str, &str)] = &[("prix_max", "pm"), ("revente", "rv"), ("debit", "d"), ("debit_lo", "dlo"), ("debit_hi", "dhi"),
    ("tsm", "tsm"), ("drapeau", "dr"), ("plafond_debit", "pd"), ("famille", "fam"), ("unite", "u"), ("sell", "sell"),
    ("plafond", "pl"), ("etiage", "e"), ("crue", "c"), ("heure", "h"), ("afflux", "aff"), ("stock_7j", "q7"),
    ("escalier", "esc"), ("correctif", "cor"), ("sens", "sens")];

const MOTS_LUA: &[&str] = &["and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if", "in",
    "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"];

// ---------------------------------------------------------------------------------------------------------- JSON → Lua

fn chaine(s: &str) -> String {
    let mut o = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            '\n' => o.push_str("\\n"),
            '\r' => o.push_str("\\r"),
            c if (c as u32) < 32 || c as u32 == 127 => o.push_str(&format!("\\{:03}", c as u32)),
            c => o.push(c),
        }
    }
    o.push('"');
    o
}

fn cle(k: &str) -> String {
    let ident = k.chars().next().is_some_and(|c| c.is_ascii_alphabetic() || c == '_')
        && k.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') && !MOTS_LUA.contains(&k);
    if ident { k.to_string() } else if k.parse::<i64>().is_ok() { format!("[{k}]") } else { format!("[{}]", chaine(k)) }
}

/// Une valeur JSON en expression Lua ; les null d'un objet sont omis (nil).
fn lua(v: &Value) -> String {
    match v {
        Value::Null => "nil".into(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => match (n.as_i64(), n.as_u64()) {
            (Some(i), _) => i.to_string(),
            (_, Some(u)) => u.to_string(),
            _ => n.as_f64().unwrap_or(0.0).to_string(), // Display de f64 : le plus court qui relit la même valeur
        },
        Value::String(s) => chaine(s),
        Value::Array(a) => format!("{{{}}}", a.iter().map(|x| lua(x) + ",").collect::<String>()),
        Value::Object(o) => format!("{{{}}}", o.iter().filter(|(_, x)| !x.is_null())
            .map(|(k, x)| format!("{}={},", cle(k), lua(x))).collect::<String>()),
    }
}

/// La réponse de GET /bareme ({t, regle, bareme: {id: {…}}}) en Donnees.lua : une seule table, comme NegoceDonnees.bareme
/// de l'ancien Donnees.lua (t, regle, puis une ligne par objet aux clés courtes ; une clé inconnue garde son nom).
fn donnees(r: &Value) -> Result<(String, usize), String> {
    let lignes = r.get("bareme").and_then(Value::as_object).ok_or("réponse sans « bareme »")?;
    let mut b = Map::new();
    for k in ["t", "regle"] { if let Some(v) = r.get(k) { b.insert(k.into(), v.clone()); } }
    for (id, l) in lignes {
        let l = l.as_object().ok_or("ligne du barème qui n'est pas un objet")?;
        let court = l.iter().map(|(k, v)| (CLES.iter().find(|c| c.0 == k).map_or(k.as_str(), |c| c.1).to_string(), v.clone()));
        b.insert(id.clone(), Value::Object(court.collect()));
    }
    Ok((format!("-- Écrit par negoce-donnees (Negoce#116), ne pas modifier.\nNegoceDonnees_Bareme = {}\n", lua(&Value::Object(b))),
        lignes.len()))
}

// ---------------------------------------------------------------------------------------------------------- fichiers

/// Écriture atomique : un fichier temporaire à côté, puis rename (remplace l'ancien, aussi sous Windows). Une panne en
/// route laisse l'ancien fichier entier. `prive` : droits 600 sous Unix (la config).
fn ecrire(chemin: &Path, contenu: &str, prive: bool) -> io::Result<()> {
    let tmp = chemin.with_extension("tmp");
    let mut o = fs::OpenOptions::new();
    o.write(true).create(true).truncate(true);
    #[cfg(unix)]
    if prive { use std::os::unix::fs::OpenOptionsExt; o.mode(0o600); }
    let _ = prive;
    let mut f = o.open(&tmp)?;
    f.write_all(contenu.as_bytes())?;
    f.sync_all()?;
    drop(f);
    fs::rename(&tmp, chemin)
}

fn dossier_config() -> PathBuf {
    let v = |k| env::var_os(k).filter(|x| !x.is_empty()).map(PathBuf::from);
    let base = if cfg!(windows) { v("APPDATA") }
        else if cfg!(target_os = "macos") { v("HOME").map(|h| h.join("Library/Application Support")) }
        else { v("XDG_CONFIG_HOME").or_else(|| v("HOME").map(|h| h.join(".config"))) };
    base.unwrap_or_else(|| PathBuf::from(".")).join("negoce-donnees")
}

/// Une ancienne config avec une clé (avant Negoce#122) : la clé est ignorée, et retirée au premier `garder`.
struct Config { dossier: String, url: String }

impl Config {
    fn chemin() -> PathBuf { dossier_config().join("config.json") }
    fn lire() -> Config {
        let v: Value = fs::read_to_string(Self::chemin()).ok().and_then(|t| serde_json::from_str(&t).ok()).unwrap_or(Value::Null);
        let s = |k| v.get(k).and_then(Value::as_str).unwrap_or("").to_string();
        Config { dossier: s("dossier"), url: s("url") }
    }
    fn garder(&self) -> io::Result<()> {
        fs::create_dir_all(dossier_config())?;
        let v = serde_json::json!({ "dossier": self.dossier, "url": self.url });
        ecrire(&Self::chemin(), &serde_json::to_string_pretty(&v).unwrap(), true)
    }
}

/// Le dossier AddOns de WoW Forever, à partir d'un chemin saisi (le dossier du jeu, _forever_ ou AddOns lui-même).
fn addons(p: &Path) -> Option<PathBuf> {
    [p.join("_forever_/Interface/AddOns"), p.join("Interface/AddOns"), p.to_path_buf()].into_iter()
        .find(|d| d.is_dir() && d.ends_with("Interface/AddOns"))
}

fn sous(d: PathBuf) -> Vec<PathBuf> {
    fs::read_dir(d).map(|r| r.flatten().map(|e| e.path()).filter(|p| p.is_dir()).collect()).unwrap_or_default()
}

/// Les emplacements habituels du jeu : Windows, macOS, et les préfixes Wine / Proton (Heroic, Lutris, Steam, ~/.wine).
fn candidats() -> Vec<PathBuf> {
    let mut jeux = vec![];
    if cfg!(windows) {
        for l in ["C", "D", "E"] {
            for d in ["Program Files (x86)", "Program Files", "", "Games"] { jeux.push(PathBuf::from(format!("{l}:\\{d}")).join("World of Warcraft")); }
        }
    } else if cfg!(target_os = "macos") {
        jeux.push(PathBuf::from("/Applications/World of Warcraft"));
    } else if let Some(h) = env::var_os("HOME").map(PathBuf::from) {
        // ponytail: deux niveaux sous les dossiers de préfixes connus ; un préfixe ailleurs se saisit à la main
        let mut prefixes = vec![h.join(".wine")];
        for d in [h.join("Games"), h.join("Games/Heroic/Prefixes"), h.join(".local/share/Steam/steamapps/compatdata"),
                  h.join(".steam/steam/steamapps/compatdata")] {
            for p in sous(d) { prefixes.extend(sous(p.clone())); prefixes.push(p.join("pfx")); prefixes.push(p); }
        }
        for p in prefixes { for d in ["Program Files (x86)", "Program Files"] { jeux.push(p.join("drive_c").join(d).join("World of Warcraft")); } }
    }
    let mut v: Vec<PathBuf> = jeux.iter().filter_map(|j| addons(j)).collect();
    v.dedup();
    v
}

/// La clé dans le texte d'un SavedVariables : `["cleBareme"] = "<64 hex>"` (format stable : pas d'interpréteur Lua).
fn cle_dans(texte: &str) -> Option<String> {
    texte.match_indices("[\"cleBareme\"]").find_map(|(i, m)| {
        let r = texte[i + m.len()..].trim_start().strip_prefix('=')?.trim_start().strip_prefix('"')?;
        let k = r.get(..64)?;
        (k.bytes().all(|b| b.is_ascii_hexdigit()) && r[64..].starts_with('"')).then(|| k.to_string())
    })
}

/// La clé gardée en jeu (NegoceDB.cleBareme) : SavedVariables/Negoce.lua sous <_forever_>/WTF/Account/*/, le plus récent
/// qui en porte une (plusieurs comptes), et ce fichier. `addons` : le dossier Interface/AddOns ; _forever_ est deux niveaux au-dessus.
fn cle_en_jeu(addons: &Path) -> Option<(String, PathBuf)> {
    let comptes = addons.parent()?.parent()?.join("WTF/Account");
    let mut f: Vec<(SystemTime, PathBuf)> = sous(comptes).into_iter().map(|a| a.join("SavedVariables/Negoce.lua"))
        .filter_map(|p| Some((fs::metadata(&p).ok()?.modified().ok()?, p))).collect();
    f.sort();
    f.into_iter().rev().find_map(|(_, p)| Some((cle_dans(&String::from_utf8_lossy(&fs::read(&p).ok()?))?, p)))
}

// ---------------------------------------------------------------------------------------------------------- réseau

/// Cle : clé refusée (401) ; Client : ce programme refusé par Cloudflare (403) ; Passagere : réseau, serveur, écriture.
enum Panne { Cle, Client(String), Passagere(String) }

fn telecharger(url: &str, cle: &str) -> Result<Value, Panne> {
    let mut r = ureq::get(&format!("{}/bareme", url.trim_end_matches('/')))
        .config().http_status_as_error(false).timeout_global(Some(Duration::from_secs(60))).build() // sans délai, un serveur muet bloquait le fond
        .header("Authorization", &format!("Bearer {cle}"))
        .header("User-Agent", AGENT)
        .call().map_err(|e| Panne::Passagere(e.to_string()))?;
    let statut = r.status().as_u16();
    let t = r.body_mut().with_config().limit(64 << 20).read_to_string().map_err(|e| Panne::Passagere(e.to_string()))?;
    match statut {
        200 => serde_json::from_str(&t).map_err(|e| Panne::Passagere(format!("réponse illisible ({e})"))),
        401 => Err(Panne::Cle),
        403 => Err(Panne::Client(t.chars().take(200).collect())),
        s => Err(Panne::Passagere(format!("le serveur répond {s} : {}", t.chars().take(200).collect::<String>()))),
    }
}

/// Clé refusée : `NegoceDonnees_Etat = {refus=true,t=…}` ajouté à Donnees.lua, le dernier barème gardé ; le champ des
/// options du Négoce l'affiche. Le prochain barème écrit (sans cette ligne) l'efface.
fn marquer_refus(d: &Path, maintenant: i64) -> io::Result<()> {
    let ancien = fs::read_to_string(d.join("Donnees.lua")).unwrap_or_default();
    let mut t: String = ancien.lines().filter(|l| !l.starts_with("NegoceDonnees_Etat")).map(|l| l.to_string() + "\n").collect();
    t += &format!("NegoceDonnees_Etat = {{refus=true,t={maintenant},}}\n");
    ecrire(&d.join("Negoce_Donnees.toc"), TOC, false)?;
    ecrire(&d.join("Donnees.lua"), &t, false)
}

/// Un passage : télécharge et écrit Negoce_Donnees ; une panne laisse l'ancien fichier en place.
fn passage(c: &Config, cle: &str) -> Result<String, Panne> {
    let d = Path::new(&c.dossier).join("Negoce_Donnees");
    let e = |e: io::Error| Panne::Passagere(format!("écriture dans {} impossible ({e})", d.display()));
    let maintenant = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64);
    let r = match telecharger(if c.url.is_empty() { URL_DEFAUT } else { &c.url }, cle) { // config vide : suit URL_DEFAUT
        Err(Panne::Cle) => {
            fs::create_dir_all(&d).and_then(|_| marquer_refus(&d, maintenant)).map_err(e)?;
            return Err(Panne::Cle);
        }
        r => r?,
    };
    let (texte, n) = donnees(&r).map_err(Panne::Passagere)?;
    fs::create_dir_all(&d).map_err(e)?;
    ecrire(&d.join("Negoce_Donnees.toc"), TOC, false).map_err(e)?;
    ecrire(&d.join("Donnees.lua"), &texte, false).map_err(e)?;
    let age = r.get("t").and_then(Value::as_i64).map_or(String::new(), |t| format!(", instantané d'il y a {} min", (maintenant - t) / 60));
    Ok(format!("barème écrit : {n} objets{age} → {} (/reload en jeu pour le lire)", d.display()))
}

// ---------------------------------------------------------------------------------------------------------- un tour

/// Plusieurs installations du jeu : la plus récemment jouée (WTF/Config.wtf, écrit à chaque sortie du jeu ; sinon AddOns).
fn plus_recent(v: Vec<PathBuf>) -> Option<PathBuf> {
    let date = |a: &PathBuf| a.parent().and_then(Path::parent).and_then(|f| fs::metadata(f.join("WTF/Config.wtf")).ok())
        .or_else(|| fs::metadata(a).ok()).and_then(|m| m.modified().ok());
    v.into_iter().max_by_key(date)
}

/// Un passage complet : le dossier du jeu (config, sinon trouvé), la clé en jeu, le barème. Err : (code de sortie, message).
fn tour(c: &Config) -> Result<String, (i32, String)> {
    let jeu = addons(Path::new(&c.dossier)).filter(|_| !c.dossier.is_empty()).or_else(|| plus_recent(candidats()))
        .ok_or((6, "Pas de dossier du jeu trouvé : negoce-donnees --dossier <dossier du jeu>.".to_string()))?;
    let (cle, sv) = cle_en_jeu(&jeu).ok_or((5, "Pas de clé en jeu : colle ta clé dans les options du Négoce, puis /reload.".to_string()))?;
    let r = passage(&Config { dossier: jeu.to_string_lossy().into(), url: c.url.clone() }, &cle);
    if !matches!(r, Err(Panne::Cle)) {
        let url = if c.url.is_empty() { URL_DEFAUT } else { &c.url };
        if let Some(m) = journal::envoyer(url, &cle, &sv, &dossier_config().join("journal_envoye")) { fond::noter(&m); }
    }
    r.map_err(|p| match p {
        Panne::Cle => (3, "Clé refusée par le serveur (le champ des options du Négoce l'affiche après /reload) : colle la bonne, puis /reload.".into()),
        Panne::Client(e) => (4, format!("Le serveur refuse ce programme (403 : {e}) ; ce n'est pas la clé. Préviens l’auteur de Négoce (version {AGENT}).")),
        Panne::Passagere(e) => (1, format!("Barème pas téléchargé ({e}) : l'ancien fichier reste en place.")),
    })
}

/// L'attente après un tour : 15 min ; après une panne passagère (le réseau pas encore là à l'ouverture de session),
/// 30 s, puis le double à chaque panne de suite, 15 min au plus.
fn attente(pannes: u32) -> Duration {
    if pannes == 0 { PERIODE } else { Duration::from_secs(30 << (pannes - 1).min(5)).min(PERIODE) }
}

/// L'exécutable installé, lancé à l'ouverture de session : une seule instance, un tour toutes les 15 min (plus tôt
/// après une panne, voir `attente`), une vérification de mise à jour par jour (jusqu'à une version posée, prise au
/// prochain démarrage ; ratée, elle est refaite au tour suivant).
fn en_fond(l: &fond::Lieux) {
    let _ = fs::remove_file(l.exe.with_extension("old"));
    let Some(_verrou) = fond::verrou(&dossier_config().join("verrou")) else { return }; // déjà en marche
    fond::noter(&format!("démarré (version {}, {})", fond::VERSION, l.exe.display()));
    let mut maj: Option<Instant> = None;
    let mut pannes = 0u32;
    loop {
        let r = tour(&Config::lire());
        pannes = if matches!(r, Err((1, _))) { pannes.saturating_add(1) } else { 0 };
        fond::noter(&r.unwrap_or_else(|e| e.1));
        if maj.is_none_or(|t| t.elapsed() >= Duration::from_secs(24 * 3600)) {
            maj = Some(Instant::now());
            match fond::mettre_a_jour(fond::RELEASES, &l.exe) {
                Ok((posee, m)) => { fond::noter(&format!("mise à jour : {m}")); if posee { maj = Some(Instant::now() + Duration::from_secs(1 << 40)); } }
                Err(e) => { maj = None; fond::noter(&format!("mise à jour ratée, version {} gardée : {e}", fond::VERSION)); }
            }
        }
        thread::sleep(attente(pannes));
    }
}

/// Lancé sans fenêtre (sous-système « windows ») : la console du terminal qui l'a lancé, s'il y en a un, pour --une-fois.
#[cfg(windows)]
fn console() {
    extern "system" { fn AttachConsole(pid: u32) -> i32; }
    unsafe { AttachConsole(u32::MAX); } // ATTACH_PARENT_PROCESS
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let a = |n: &str| args.iter().any(|x| x == n);
    let valeur = |n: &str| args.iter().position(|x| x == n).and_then(|i| args.get(i + 1)).cloned();
    #[cfg(windows)]
    if !args.is_empty() { console(); }
    if a("--version") { return println!("{}", fond::VERSION); }
    let l = fond::Lieux::du_systeme();
    if a("--desinstaller") { return println!("{}", fond::desinstaller(&l)); }
    let mut c = Config::lire();
    if let Some(u) = valeur("--url") { c.url = u; }
    if let Some(d) = valeur("--dossier") {
        match addons(Path::new(&d)) { Some(x) => c.dossier = x.to_string_lossy().into(), None => { eprintln!("Pas de dossier Interface/AddOns de WoW Forever là : {d}"); process::exit(2); } }
    }
    if let Err(e) = c.garder() { eprintln!("Config non gardée dans {} : {e}", Config::chemin().display()); }
    if a("--voir-envoi") {
        let sv = addons(Path::new(&c.dossier)).filter(|_| !c.dossier.is_empty()).or_else(|| plus_recent(candidats())).and_then(|j| cle_en_jeu(&j));
        return match sv.and_then(|(_, f)| journal::corps(&String::from_utf8_lossy(&fs::read(f).ok()?))) {
            Some((t, _)) => println!("{t}"),
            None => eprintln!("Rien à envoyer."),
        };
    }
    if a("--une-fois") {
        match tour(&c) { Ok(m) => println!("{m}"), Err((code, m)) => { eprintln!("{m}"); process::exit(code); } }
        return;
    }
    let ici = |p: &Path| fs::canonicalize(p).ok();
    let moi = env::current_exe().unwrap_or_default();
    if ici(&moi).is_some() && ici(&moi) == ici(&l.exe) { return en_fond(&l); }
    // ponytail: une instance plus ancienne déjà en fond garde la main jusqu'à la prochaine session (le fichier est remplacé)
    match fond::installer(&l, &moi).and_then(|m| fond::lancer(&l.exe).map(|_| m)) {
        Ok(m) => fond::noter(&format!("{m} ; lancé en fond, et à chaque ouverture de session")),
        Err(e) => { fond::noter(&format!("installation ratée ({e})")); process::exit(1); }
    }
}

// ---------------------------------------------------------------------------------------------------------- tests

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::io::BufRead;
    use std::net::TcpListener;

    fn exemple() -> Value {
        json!({"t": 1700687600, "regle": {"cut": 0.05, "jours": 3, "taux_24h": 0.6},
               "bareme": {"2589": {"marchandise": true, "prix_max": 824, "revente": 1000, "debit": 240.5, "drapeau": "inc",
                                   "famille": "Trade Goods/7/30", "unite": true, "sell": 10, "correctif": 1700518380, "sens": "baisse"},
                          "4306": {"debit": 0.0, "sell": 1}}})
    }

    #[test]
    fn attente_courte_apres_une_panne() {
        let s: Vec<u64> = (0..8).map(|n| attente(n).as_secs()).collect();
        assert_eq!(s, [900, 30, 60, 120, 240, 480, 900, 900]);
        assert_eq!(attente(u32::MAX), PERIODE);
    }

    #[test]
    fn conversion() {
        assert_eq!(lua(&json!("a\"b\\c\nd\u{1}é")), "\"a\\\"b\\\\c\\nd\\001é\"");
        assert_eq!(lua(&json!({"12": 1, "end": 2, "a b": 3, "x": null, "_y": [1, 2.5, -3, 1e-7]})),
                   "{[12]=1,_y={1,2.5,-3,0.0000001,},[\"a b\"]=3,[\"end\"]=2,}");
        assert_eq!(lua(&json!(18446744073709551615u64)), "18446744073709551615");
        let (t, n) = donnees(&exemple()).unwrap();
        assert_eq!(n, 2);
        assert!(t.contains("[2589]={cor=1700518380,d=240.5,dr=\"inc\",fam=\"Trade Goods/7/30\",marchandise=true,pm=824,rv=1000,sell=10,sens=\"baisse\",u=true,}"), "{t}");
    }

    /// Le texte écrit, relu par lua5.4 (sauté s'il n'est pas installé).
    #[test]
    fn relu_par_lua() {
        let (t, _) = donnees(&exemple()).unwrap();
        let prog = t + "local b = NegoceDonnees_Bareme print(b.t, b.regle.cut, b.regle.jours, b[2589].pm, b[2589].d, b[2589].dr, \
            b[2589].fam, b[2589].u, b[2589].cor, b[4306].pm, b[4306].d, math.type(b[2589].pm), math.type(b[2589].d))\n\
            print(" + &lua(&json!("é\"\\\n\u{1}")) + " == \"é\\\"\\\\\\n\\1\")";
        let mut p = match process::Command::new("lua5.4").arg("-").stdin(process::Stdio::piped())
            .stdout(process::Stdio::piped()).stderr(process::Stdio::piped()).spawn() {
            Ok(p) => p,
            Err(_) => return eprintln!("lua5.4 absent : relecture sautée"),
        };
        p.stdin.take().unwrap().write_all(prog.as_bytes()).unwrap();
        let o = p.wait_with_output().unwrap();
        assert!(o.status.success(), "{}", String::from_utf8_lossy(&o.stderr));
        assert_eq!(String::from_utf8_lossy(&o.stdout),
                   "1700687600\t0.05\t3\t824\t240.5\tinc\tTrade Goods/7/30\ttrue\t1700518380\tnil\t0\tinteger\tfloat\ntrue\n");
    }

    #[test]
    fn ecriture_atomique() {
        let d = env::temp_dir().join(format!("negoce-donnees-test-{}", process::id()));
        fs::create_dir_all(&d).unwrap();
        let f = d.join("Donnees.lua");
        ecrire(&f, "ancien", false).unwrap();
        ecrire(&f, "nouveau", true).unwrap();
        assert_eq!(fs::read_to_string(&f).unwrap(), "nouveau");
        assert_eq!(fs::read_dir(&d).unwrap().count(), 1, "pas de fichier temporaire laissé");
        #[cfg(unix)]
        { use std::os::unix::fs::PermissionsExt; assert_eq!(fs::metadata(&f).unwrap().permissions().mode() & 0o777, 0o600); }
        fs::remove_dir_all(&d).unwrap();
    }

    /// Un serveur local qui répond une fois `statut` et `corps` ; rend l'URL.
    fn serveur(statut: &'static str, corps: String) -> (String, thread::JoinHandle<String>) {
        let l = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}", l.local_addr().unwrap());
        (url, thread::spawn(move || {
            let (mut s, _) = l.accept().unwrap();
            let mut r = io::BufReader::new(s.try_clone().unwrap());
            let mut demande = String::new();
            loop { let mut x = String::new(); r.read_line(&mut x).unwrap(); if x == "\r\n" { break; } demande += &x.to_lowercase(); }
            write!(s, "HTTP/1.1 {statut}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{corps}", corps.len()).unwrap();
            demande
        }))
    }

    #[test]
    fn passage_contre_un_serveur_local() {
        let d = env::temp_dir().join(format!("negoce-donnees-passage-{}", process::id()));
        fs::create_dir_all(&d).unwrap();
        let (url, h) = serveur("200 OK", exemple().to_string());
        let c = Config { dossier: d.to_string_lossy().into(), url };
        assert!(passage(&c, "abc").is_ok());
        let demande = h.join().unwrap();
        assert!(demande.starts_with("get /bareme http/1.1") && demande.contains("authorization: bearer abc"), "{demande}");
        assert!(fs::read_to_string(d.join("Negoce_Donnees/Donnees.lua")).unwrap().contains("[2589]={"));
        assert!(fs::read_to_string(d.join("Negoce_Donnees/Negoce_Donnees.toc")).unwrap().starts_with("## Interface: 16001"));
        // clé refusée : Panne::Cle, l'état de refus écrit sans effacer le barème (une seule fois s'il revient)
        for _ in 0..2 {
            let (url, _) = serveur("401 Unauthorized", "{\"erreur\":\"clé absente ou inconnue\"}".into());
            assert!(matches!(passage(&Config { url, dossier: c.dossier.clone() }, "abc"), Err(Panne::Cle)));
        }
        let t = fs::read_to_string(d.join("Negoce_Donnees/Donnees.lua")).unwrap();
        assert!(t.contains("[2589]={") && t.matches("NegoceDonnees_Etat = {refus=true,t=").count() == 1, "{t}");
        // un barème de nouveau : l'état de refus disparaît
        let (url, _) = serveur("200 OK", exemple().to_string());
        assert!(passage(&Config { url, dossier: c.dossier.clone() }, "abc").is_ok());
        assert!(!fs::read_to_string(d.join("Negoce_Donnees/Donnees.lua")).unwrap().contains("NegoceDonnees_Etat"));
        // serveur en panne : l'ancien fichier reste
        let (url, h) = serveur("403 Forbidden", "error code: 1010".into());
        assert!(matches!(passage(&Config { dossier: d.to_string_lossy().into(), url }, "abc"), Err(Panne::Client(e)) if e == "error code: 1010"));
        assert!(h.join().unwrap().contains("user-agent: negoce-client/"), "User-Agent explicite");
        let (url, _) = serveur("500 Internal Server Error", "{}".into());
        assert!(matches!(passage(&Config { dossier: d.to_string_lossy().into(), url }, "abc"), Err(Panne::Passagere(_))));
        assert!(fs::read_to_string(d.join("Negoce_Donnees/Donnees.lua")).unwrap().contains("[2589]={"));
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn cle_lue_en_jeu() {
        let en_jeu = |a: &Path| cle_en_jeu(a).map(|c| c.0);
        let d = env::temp_dir().join(format!("negoce-donnees-cle-{}", process::id()));
        let a = d.join("_forever_/Interface/AddOns");
        fs::create_dir_all(&a).unwrap();
        let (k1, k2) = ("ab".repeat(32), "0F".repeat(32));
        let sv = |compte: &str, texte: &str, age: u64| {
            let s = d.join("_forever_/WTF/Account").join(compte).join("SavedVariables");
            fs::create_dir_all(&s).unwrap();
            let mut f = fs::File::create(s.join("Negoce.lua")).unwrap();
            f.write_all(texte.as_bytes()).unwrap();
            f.set_modified(SystemTime::now() - Duration::from_secs(age)).unwrap();
        };
        assert_eq!(en_jeu(&a), None, "pas de compte");
        sv("ANCIEN", "NegoceDB = {\n\t[\"ledger\"] = {\n\t},\n}\n", 100);
        assert_eq!(en_jeu(&a), None, "pas de clé");
        sv("ANCIEN", &format!("NegoceDB = {{\n\t[\"arrete\"] = {{\n\t\t[\"mise\"] = 1,\n\t}},\n\t[\"cleBareme\"] = \"{k1}\",\n}}\n"), 100);
        assert_eq!(en_jeu(&a), Some(k1.clone()));
        sv("RECENT", &format!("NegoceDB = {{\n[\"cleBareme\"] = \"{k2}\",\n}}\n"), 10);
        assert_eq!(en_jeu(&a), Some(k2.clone()), "plusieurs comptes : le plus récent");
        sv("RECENT", "NegoceDB = {\n[\"cleBareme\"] = \"trop courte\",\n}\n", 10);
        assert_eq!(en_jeu(&a), Some(k1), "le plus récent qui porte une clé valable");
        assert_eq!(cle_dans(&format!("[\"cleBareme\"] = \"{k2}0\"")), None, "65 caractères");
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn installation_la_plus_recente() {
        let d = env::temp_dir().join(format!("negoce-donnees-recente-{}", process::id()));
        let jeu = |n: &str, age: u64| {
            let f = d.join(n).join("_forever_");
            fs::create_dir_all(f.join("Interface/AddOns")).unwrap();
            fs::create_dir_all(f.join("WTF")).unwrap();
            fs::File::create(f.join("WTF/Config.wtf")).unwrap().set_modified(SystemTime::now() - Duration::from_secs(age)).unwrap();
            f.join("Interface/AddOns")
        };
        let (vieux, recent) = (jeu("vieux", 1000), jeu("recent", 10));
        assert_eq!(plus_recent(vec![vieux.clone(), recent.clone()]), Some(recent));
        assert_eq!(plus_recent(vec![]), None);
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn dossier_saisi() {
        let d = env::temp_dir().join(format!("negoce-donnees-jeu-{}", process::id()));
        fs::create_dir_all(d.join("_forever_/Interface/AddOns")).unwrap();
        let a = d.join("_forever_/Interface/AddOns");
        assert_eq!(addons(&d), Some(a.clone()));
        assert_eq!(addons(&d.join("_forever_")), Some(a.clone()));
        assert_eq!(addons(&a), Some(a.clone()));
        assert_eq!(addons(&d.join("ailleurs")), None);
        fs::remove_dir_all(&d).unwrap();
    }
}
