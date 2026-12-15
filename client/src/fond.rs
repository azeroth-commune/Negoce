//! Installation, démarrage avec la session, journal, instance unique et mise à jour seule (Negoce#123).
use crate::{dossier_config, AGENT};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};
use std::{env, fs, io};

pub const VERSION: &str = env!("CARGO_PKG_VERSION");
pub const RELEASES: &str = "https://api.github.com/repos/azeroth-commune/Negoce/releases";
/// Le nom du binaire de cette plateforme dans une Release (le même que dans .github/workflows/client.yml).
const NOM: &str = if cfg!(windows) { "negoce-donnees-windows-x86_64.exe" }
    else if cfg!(target_os = "macos") { "negoce-donnees-macos-arm64" } else { "negoce-donnees-linux-x86_64" };
const ID_MAC: &str = "fr.azeroth-commune.negoce-donnees";

/// Où l'exécutable s'installe, et son entrée de démarrage (fichier .desktop ou plist ; None sous Windows : le registre).
pub struct Lieux { pub exe: PathBuf, pub entree: Option<PathBuf> }

impl Lieux {
    pub fn du_systeme() -> Lieux {
        let v = |k| env::var_os(k).filter(|x| !x.is_empty()).map(PathBuf::from);
        let home = v("HOME").unwrap_or_else(|| PathBuf::from("."));
        if cfg!(windows) {
            let d = v("LOCALAPPDATA").unwrap_or_else(|| PathBuf::from(".")).join("negoce-donnees");
            Lieux { exe: d.join("negoce-donnees.exe"), entree: None }
        } else if cfg!(target_os = "macos") {
            Lieux { exe: home.join("Library/Application Support/negoce-donnees/negoce-donnees"),
                    entree: Some(home.join(format!("Library/LaunchAgents/{ID_MAC}.plist"))) }
        } else {
            let config = v("XDG_CONFIG_HOME").unwrap_or_else(|| home.join(".config"));
            Lieux { exe: home.join(".local/bin/negoce-donnees"), entree: Some(config.join("autostart/negoce-donnees.desktop")) }
        }
    }
}

// ---------------------------------------------------------------------------------------------------------- journal

/// Une date UTC lisible depuis des secondes Unix (jours → date civile, algorithme de H. Hinnant).
fn horodatage(s: u64) -> String {
    let (z, r) = ((s / 86400) as i64 + 719468, s % 86400);
    let doe = z.rem_euclid(146097);
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let (d, m) = (doy - (153 * mp + 2) / 5 + 1, if mp < 10 { mp + 3 } else { mp - 9 });
    format!("{:04}-{m:02}-{d:02} {:02}:{:02} UTC", yoe + z.div_euclid(146097) * 400 + (m <= 2) as i64, r / 3600, r % 3600 / 60)
}

/// Ajoute une ligne horodatée au journal et n'en garde que les 300 dernières.
// ponytail: relit et réécrit tout le fichier à chaque ligne (≈ 100 lignes par jour) ; un vrai journal tournant si ça grossit
fn noter_dans(f: &Path, m: &str, t: u64) -> io::Result<()> {
    fs::create_dir_all(f.parent().unwrap_or(Path::new(".")))?;
    let tout = fs::read_to_string(f).unwrap_or_default() + &format!("{} {m}\n", horodatage(t));
    let lignes: Vec<&str> = tout.lines().collect();
    fs::write(f, lignes[lignes.len().saturating_sub(300)..].join("\n") + "\n")
}

/// Sur stderr (rien sous Windows en fond) et dans journal.txt du dossier de config.
pub fn noter(m: &str) {
    eprintln!("{m}");
    let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs());
    let _ = noter_dans(&dossier_config().join("journal.txt"), m, t);
}

// ---------------------------------------------------------------------------------------------------------- instance unique

/// Le verrou d'instance : `verrou` pris par flock (Unix) / LockFileEx (Windows), relâché par le système à la sortie,
/// même sur un plantage. None : une autre instance le tient. Garder le File ouvert tant que l'instance tourne.
pub fn verrou(f: &Path) -> Option<fs::File> {
    fs::create_dir_all(f.parent()?).ok()?;
    let mut v = fs::OpenOptions::new().create(true).truncate(false).write(true).open(f).ok()?;
    v.try_lock().ok()?;
    let _ = v.set_len(0).and_then(|_| write!(v, "{}", std::process::id()));
    Some(v)
}

// ---------------------------------------------------------------------------------------------------------- versions

/// « 0.2.0 » ou « client-v0.2.0 » → [0, 2, 0] ; une pré-version (« 0.2.0-beta ») n'est pas une version.
pub fn version(v: &str) -> Option<Vec<u64>> {
    v.trim().trim_start_matches("client-v").split('.').map(|n| n.parse().ok()).collect()
}

/// La version d'un exécutable installé (`--version`), ou None (absent, muet, ou plus de 5 s : une version sans --version).
fn version_installee(exe: &Path) -> Option<Vec<u64>> {
    let mut p = Command::new(exe).arg("--version").stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn().ok()?;
    let debut = Instant::now();
    while p.try_wait().ok()?.is_none() {
        if debut.elapsed() > Duration::from_secs(5) { let _ = p.kill(); return None; }
        std::thread::sleep(Duration::from_millis(50));
    }
    let mut s = String::new();
    p.stdout.take()?.read_to_string(&mut s).ok()?;
    version(&s)
}

// ---------------------------------------------------------------------------------------------------------- fichiers

/// Pose `octets` à `cible` : écrits à côté (.neuf, exécutable sous Unix), l'exécutable en place renommé en .old
/// (permis même en cours d'exécution, aussi sous Windows), puis le neuf renommé ; un échec remet l'ancien.
pub fn remplacer(cible: &Path, octets: &[u8]) -> io::Result<()> {
    let (neuf, vieux) = (cible.with_extension("neuf"), cible.with_extension("old"));
    let _ = fs::remove_file(&neuf);
    let mut o = fs::OpenOptions::new();
    o.write(true).create_new(true);
    #[cfg(unix)]
    { use std::os::unix::fs::OpenOptionsExt; o.mode(0o755); }
    let mut f = o.open(&neuf)?;
    f.write_all(octets)?;
    f.sync_all()?;
    drop(f);
    let _ = fs::remove_file(&vieux);
    if cible.exists() { fs::rename(cible, &vieux)?; }
    fs::rename(&neuf, cible).inspect_err(|_| { let _ = fs::rename(&vieux, cible); })
}

// ---------------------------------------------------------------------------------------------------------- démarrage

/// L'entrée XDG (~/.config/autostart) : le chemin entre guillemets (espaces).
// ponytail: pas d'échappement des " ` $ \ dans le chemin (un dossier personnel n'en a pas)
pub fn desktop(exe: &Path) -> String {
    format!("[Desktop Entry]\nType=Application\nName=Négoce (données)\nComment=Barème de Bourselourde pour l'add-on Négoce\n\
             Exec=\"{}\"\nNoDisplay=true\nX-GNOME-Autostart-enabled=true\n", exe.display())
}

/// Le LaunchAgent macOS : lancé à l'ouverture de session (RunAtLoad), pas relancé s'il s'arrête.
pub fn plist(exe: &Path) -> String {
    let p = exe.display().to_string().replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;");
    format!("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n\
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n\
<plist version=\"1.0\">\n<dict>\n\t<key>Label</key>\n\t<string>{ID_MAC}</string>\n\
\t<key>ProgramArguments</key>\n\t<array>\n\t\t<string>{p}</string>\n\t</array>\n\t<key>RunAtLoad</key>\n\t<true/>\n</dict>\n</plist>\n")
}

/// Les arguments de `reg` : inscrire `exe` dans HKCU\…\Run (Some) ou l'en retirer (None). Pas de droits admin.
pub fn commande_run(exe: Option<&Path>) -> Vec<String> {
    let mut a: Vec<String> = ["HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run", "/v", "negoce-donnees", "/f"]
        .iter().map(|s| s.to_string()).collect();
    match exe {
        Some(e) => { a.insert(0, "add".into()); a.extend(["/t".into(), "REG_SZ".into(), "/d".into(), format!("\"{}\"", e.display())]); }
        None => a.insert(0, "delete".into()),
    }
    a
}

fn reg(args: &[String]) -> io::Result<()> {
    let mut c = Command::new("reg");
    c.args(args).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
    #[cfg(windows)]
    { use std::os::windows::process::CommandExt; c.creation_flags(0x0800_0000); } // CREATE_NO_WINDOW : pas de console qui clignote
    let s = c.status()?;
    if s.success() { Ok(()) } else { Err(io::Error::other(format!("reg {} : {s}", args[0]))) }
}

/// Copie `source` à l'emplacement fixe, sauf si une version plus récente ou égale y est déjà ; puis l'entrée de démarrage.
pub fn installer(l: &Lieux, source: &Path) -> io::Result<String> {
    fs::create_dir_all(l.exe.parent().unwrap_or(Path::new(".")))?;
    let deja = version_installee(&l.exe);
    let m = if deja.is_some() && deja >= version(VERSION) {
        format!("version installée gardée ({}) dans {}", deja.unwrap_or_default().iter().map(u64::to_string).collect::<Vec<_>>().join("."), l.exe.display())
    } else {
        remplacer(&l.exe, &fs::read(source)?)?;
        format!("version {VERSION} installée dans {}", l.exe.display())
    };
    match &l.entree {
        Some(e) => {
            fs::create_dir_all(e.parent().unwrap_or(Path::new(".")))?;
            fs::write(e, if cfg!(target_os = "macos") { plist(&l.exe) } else { desktop(&l.exe) })?;
        }
        None => reg(&commande_run(Some(&l.exe)))?,
    }
    Ok(m)
}

pub fn desinstaller(l: &Lieux) -> String {
    let entree = match &l.entree { Some(e) => fs::remove_file(e), None => reg(&commande_run(None)) };
    let _ = fs::remove_file(l.exe.with_extension("old"));
    format!("{} ; {}", match entree { Ok(_) => "plus lancé à l'ouverture de session", Err(_) => "pas d'entrée de démarrage à retirer" },
        match fs::remove_file(&l.exe) { Ok(_) => format!("{} retiré", l.exe.display()),
            Err(e) => format!("{} gardé ({e}) : à retirer à la main", l.exe.display()) })
}

/// Lance l'exécutable installé, détaché (son propre groupe de processus sous Unix : survit au terminal fermé).
pub fn lancer(exe: &Path) -> io::Result<()> {
    let mut c = Command::new(exe);
    c.stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
    #[cfg(unix)]
    { use std::os::unix::process::CommandExt; c.process_group(0); }
    c.spawn().map(|_| ())
}

// ---------------------------------------------------------------------------------------------------------- mise à jour

fn get(url: &str) -> Result<Vec<u8>, String> {
    let mut r = ureq::get(url).config().timeout_global(Some(Duration::from_secs(600))).build() // un binaire de quelques Mo, même lentement
        .header("User-Agent", AGENT).header("Accept", "application/vnd.github+json")
        .call().map_err(|e| format!("{url} : {e}"))?;
    r.body_mut().with_config().limit(128 << 20).read_to_vec().map_err(|e| format!("{url} : {e}"))
}

/// La Release `client-v*` la plus récente (ni brouillon ni pré-version) : (version, release).
pub fn derniere(liste: &Value) -> Option<(Vec<u64>, &Value)> {
    liste.as_array()?.iter()
        .filter(|r| !r["draft"].as_bool().unwrap_or(false) && !r["prerelease"].as_bool().unwrap_or(false))
        .filter_map(|r| { let t = r["tag_name"].as_str()?; Some((version(t.strip_prefix("client-v")?)?, r)) })
        .max_by(|a, b| a.0.cmp(&b.0))
}

pub fn empreinte(octets: &[u8]) -> String {
    Sha256::digest(octets).iter().map(|b| format!("{b:02x}")).collect()
}

/// Une vérification : une version plus récente que celle qui tourne → téléchargée, vérifiée, posée à `cible` (prise au
/// prochain démarrage). Ok(true) si posée ; Err : rien n'a changé (réseau, 404 du repo privé, empreinte fausse).
pub fn mettre_a_jour(api: &str, cible: &Path) -> Result<(bool, String), String> {
    let liste: Value = serde_json::from_slice(&get(api)?).map_err(|e| format!("liste des Releases illisible ({e})"))?;
    let Some((v, r)) = derniere(&liste) else { return Ok((false, "aucune Release client-v*".into())) };
    if Some(&v) <= version(VERSION).as_ref() { return Ok((false, format!("à jour ({VERSION})"))); }
    let lien = |n: &str| r["assets"].as_array().and_then(|a| a.iter().find(|x| x["name"] == n))
        .and_then(|x| x["browser_download_url"].as_str()).map(str::to_string).ok_or(format!("{n} absent de la Release"));
    let (bin, sha) = (get(&lien(NOM)?)?, get(&lien(&format!("{NOM}.sha256"))?)?);
    let attendu = String::from_utf8_lossy(&sha).split_whitespace().next().unwrap_or("").to_lowercase();
    if empreinte(&bin) != attendu { return Err(format!("empreinte fausse pour {NOM} (attendu {attendu})")); }
    remplacer(cible, &bin).map_err(|e| format!("pose de {} impossible ({e})", cible.display()))?;
    Ok((true, format!("{} posée, prise au prochain démarrage", r["tag_name"].as_str().unwrap_or("?"))))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::io::{BufRead, BufReader};
    use std::net::TcpListener;

    fn tmp(n: &str) -> PathBuf {
        let d = env::temp_dir().join(format!("negoce-donnees-{n}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn versions_et_releases() {
        assert!(version("0.10.0") > version("0.9.3"));
        assert_eq!(version("client-v1.2.3"), Some(vec![1, 2, 3]));
        assert_eq!(version("0.2.0-beta"), None);
        let l = json!([{"tag_name": "client-v0.3.0", "prerelease": true}, {"tag_name": "v9.0.0"},
                       {"tag_name": "client-v0.10.0", "draft": false}, {"tag_name": "client-v0.9.0"}]);
        assert_eq!(derniere(&l).unwrap().1["tag_name"], "client-v0.10.0");
        assert!(derniere(&json!({"message": "Not Found"})).is_none());
    }

    #[test]
    fn horodatage_lisible() {
        assert_eq!(horodatage(1700687600), "2023-11-22 21:13 UTC");
        assert_eq!(horodatage(0), "1970-01-01 00:00 UTC");
        assert_eq!(horodatage(951782400), "2000-02-29 00:00 UTC");
    }

    #[test]
    fn journal_court() {
        let f = tmp("journal").join("journal.txt");
        for i in 0..310 { noter_dans(&f, &format!("ligne {i}"), 0).unwrap(); }
        let t = fs::read_to_string(&f).unwrap();
        assert_eq!(t.lines().count(), 300);
        assert!(t.starts_with("1970-01-01 00:00 UTC ligne 10\n") && t.ends_with("ligne 309\n"));
    }

    #[test]
    fn empreinte_et_remplacement() {
        assert_eq!(empreinte(b"abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
        let d = tmp("remplacer");
        let c = d.join("negoce-donnees");
        remplacer(&c, b"v1").unwrap();
        remplacer(&c, b"v2").unwrap();
        assert_eq!(fs::read(&c).unwrap(), b"v2");
        assert_eq!(fs::read(c.with_extension("old")).unwrap(), b"v1");
        #[cfg(unix)]
        { use std::os::unix::fs::PermissionsExt; assert_eq!(fs::metadata(&c).unwrap().permissions().mode() & 0o777, 0o755); }
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn entrees_de_demarrage() {
        let e = Path::new("/home/a b/.local/bin/negoce-donnees");
        assert!(desktop(e).contains("\nExec=\"/home/a b/.local/bin/negoce-donnees\"\n"));
        let p = plist(Path::new("/Users/a&b/x"));
        assert!(p.contains("<string>/Users/a&amp;b/x</string>") && p.contains("<key>RunAtLoad</key>\n\t<true/>"));
        let w = commande_run(Some(Path::new(r"C:\Users\a b\AppData\Local\negoce-donnees\negoce-donnees.exe")));
        assert_eq!(w.join(" "), r#"add HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v negoce-donnees /f /t REG_SZ /d "C:\Users\a b\AppData\Local\negoce-donnees\negoce-donnees.exe""#);
        assert_eq!(commande_run(None).join(" "), r"delete HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v negoce-donnees /f");
    }

    #[test]
    #[cfg(target_os = "linux")] // l'entrée testée est le .desktop de Linux (plist sous macOS, registre sous Windows)
    fn installation_dans_un_dossier_temporaire() {
        let d = tmp("installer");
        let source = d.join("telecharge");
        fs::write(&source, "binaire").unwrap();
        let l = Lieux { exe: d.join("bin/negoce-donnees"), entree: Some(d.join("autostart/negoce-donnees.desktop")) };
        assert!(installer(&l, &source).unwrap().starts_with("version "), "rien d'installé : copié");
        assert_eq!(fs::read(&l.exe).unwrap(), b"binaire");
        assert!(fs::read_to_string(l.entree.as_ref().unwrap()).unwrap().contains(&format!("Exec=\"{}\"", l.exe.display())));
        #[cfg(unix)]
        {   // une version installée plus récente est gardée ; une plus ancienne est remplacée
            fs::write(&l.exe, "x").unwrap();
            remplacer(&l.exe, b"#!/bin/sh\necho 99.0.0\n").unwrap();
            assert!(installer(&l, &source).unwrap().starts_with("version installée gardée (99.0.0)"));
            remplacer(&l.exe, b"#!/bin/sh\necho 0.0.1\n").unwrap();
            installer(&l, &source).unwrap();
            assert_eq!(fs::read(&l.exe).unwrap(), b"binaire");
        }
        assert!(desinstaller(&l).contains("retiré"));
        assert!(!l.exe.exists() && !l.entree.as_ref().unwrap().exists());
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn une_seule_instance() {
        let f = tmp("verrou").join("verrou");
        let v = verrou(&f).expect("premier verrou");
        assert!(verrou(&f).is_none(), "deuxième instance refusée");
        drop(v);
        // un fork d'un autre test (sh, lua5.4) peut tenir le descripteur un instant, jusqu'à son exec
        assert!((0..20).any(|_| verrou(&f).is_some() || { std::thread::sleep(Duration::from_millis(50)); false }), "repris après la sortie");
    }

    /// Un serveur local : rend son adresse et sert `n` demandes, chemin → corps (404 sinon). `routes` reçoit l'adresse.
    fn serveur(n: usize, routes: impl FnOnce(&str) -> Vec<(&'static str, Vec<u8>)>) -> String {
        let l = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://{}", l.local_addr().unwrap());
        let routes = routes(&base);
        std::thread::spawn(move || for _ in 0..n {
            let (mut s, _) = l.accept().unwrap();
            let mut r = BufReader::new(s.try_clone().unwrap());
            let mut premiere = String::new();
            r.read_line(&mut premiere).unwrap();
            loop { let mut x = String::new(); r.read_line(&mut x).unwrap(); if x == "\r\n" { break; } }
            let route = routes.iter().find(|r| premiere.split(' ').nth(1) == Some(r.0));
            let (statut, corps) = route.map_or(("404 Not Found", &b""[..]), |r| ("200 OK", &r.1[..]));
            write!(s, "HTTP/1.1 {statut}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", corps.len()).unwrap();
            s.write_all(corps).unwrap();
        });
        base
    }

    #[test]
    fn mise_a_jour_contre_un_serveur_local() {
        let d = tmp("maj");
        let cible = d.join("negoce-donnees");
        fs::write(&cible, "ancien").unwrap();
        let bonne = format!("{}  {NOM}\n", empreinte(b"neuf")).into_bytes();
        let release = |tag: &'static str, bin: &'static [u8]| { let sha = bonne.clone(); move |base: &str| vec![
            ("/releases", json!([{"tag_name": tag, "assets": [
                {"name": NOM, "browser_download_url": format!("{base}/bin")},
                {"name": format!("{NOM}.sha256"), "browser_download_url": format!("{base}/sha")}]}]).to_string().into_bytes()),
            ("/bin", bin.to_vec()), ("/sha", sha)] };
        // repo privé : 404 ; empreinte fausse ; même version : on garde l'ancien
        assert!(mettre_a_jour(&(serveur(1, |_| vec![]) + "/releases"), &cible).unwrap_err().contains("404"));
        assert!(mettre_a_jour(&(serveur(3, release("client-v99.0.0", b"autre")) + "/releases"), &cible).unwrap_err().starts_with("empreinte fausse"));
        assert!(!mettre_a_jour(&(serveur(1, release(concat!("client-v", env!("CARGO_PKG_VERSION")), b"neuf")) + "/releases"), &cible).unwrap().0);
        assert_eq!(fs::read(&cible).unwrap(), b"ancien");
        // plus récente et bonne empreinte : posée, l'ancien en .old
        let r = mettre_a_jour(&(serveur(3, release("client-v99.0.0", b"neuf")) + "/releases"), &cible);
        assert_eq!(r, Ok((true, "client-v99.0.0 posée, prise au prochain démarrage".into())));
        assert_eq!(fs::read(&cible).unwrap(), b"neuf");
        assert_eq!(fs::read(cible.with_extension("old")).unwrap(), b"ancien");
        fs::remove_dir_all(&d).unwrap();
    }
}
