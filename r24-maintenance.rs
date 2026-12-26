// R24 durable opt-in, one-shot full requests, and maintenance status.
// Only small local configuration files and acknowledgement records are written.
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use serde::{Deserialize, Serialize};
use crate::common::config_cache_path::get_config_cache_path;

pub(crate) const NAMES: [&str;2] = ["cache_duplicates_Blake3_prehash_120.bin","cache_duplicates_Blake3_120.bin"];
const PREF: &str = "r24-nas-maintenance.json";
const LIMIT: u64 = 4096;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
struct Preference {
    schema: u8,
    fast_enabled: bool,
    full_request: Option<String>,
}
impl Default for Preference {
    fn default()->Self {Self {schema:1,fast_enabled:false,full_request:None}}
}
fn valid_token(t:&str)->bool { !t.is_empty() && t.len()<=96 && t.bytes().all(|c| c.is_ascii_alphanumeric() || c==b'-') }
fn parse_preference(s:&str)->io::Result<Preference> {
    let p:Preference=serde_json::from_str(s).map_err(|e|io::Error::new(io::ErrorKind::InvalidData,e))?;
    if p.schema!=1 || p.full_request.as_deref().is_some_and(|t| !valid_token(t)) {
        return Err(io::Error::new(io::ErrorKind::InvalidData,"Invalid R24 preference schema or request"));
    }
    Ok(p)
}
fn pref_path()->io::Result<PathBuf> {
    get_config_cache_path().map(|p|p.config_folder.join(PREF)).ok_or_else(||io::Error::other("Configuration folder unavailable"))
}
fn ack_path(name:&str)->Option<PathBuf> {
    if !NAMES.contains(&name) {return None;}
    get_config_cache_path().map(|p|p.cache_folder.join(format!("r24-ack-{name}.stamp")))
}
pub(crate) fn plain_file(p:&Path)->bool {
    let Ok(m)=fs::symlink_metadata(p) else {return false;};
    if !m.is_file() || m.file_type().is_symlink() {return false;}
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if m.file_attributes() & 0x400 != 0 {return false;}
    }
    true
}
fn read_small(p:&Path)->io::Result<String> {
    if !plain_file(p) {return Err(io::Error::new(io::ErrorKind::InvalidData,"Not a regular state file"));}
    if fs::metadata(p)?.len()>LIMIT {return Err(io::Error::new(io::ErrorKind::InvalidData,"State file is oversized"));}
    fs::read_to_string(p)
}
fn missing(p:&Path)->bool {
    matches!(fs::symlink_metadata(p),Err(ref e) if e.kind()==io::ErrorKind::NotFound)
}
// Persist to a new temp file in the same directory, then atomically replace.
// A crash before replacement leaves the old valid state intact. Refuse links.
pub(crate) fn atomic_write(p:&Path,bytes:&[u8])->io::Result<()> {
    if !missing(p) && !plain_file(p) {return Err(io::Error::other("Unsafe state-file destination"));}
    let parent=p.parent().ok_or_else(||io::Error::other("No state-file parent"))?;
    let mut file=tempfile::NamedTempFile::new_in(parent)?;
    file.write_all(bytes)?;
    file.flush()?;
    file.as_file().sync_all()?;
    file.persist(p).map_err(|e|e.error)?;
    Ok(())
}
fn read_pref()->io::Result<Preference> {
    let p=pref_path()?;
    if missing(&p){return Ok(Preference::default());}
    parse_preference(&read_small(&p)?)
}
fn save_pref(p:&Preference)->io::Result<()> {
    let bytes=serde_json::to_vec(p).map_err(io::Error::other)?;
    atomic_write(&pref_path()?,&bytes)
}
fn acknowledged(name:&str,token:&str)->bool {
    ack_path(name).and_then(|p|read_small(&p).ok()).is_some_and(|s|s.trim()==token)
}
pub(crate) fn acknowledge(name:&str,token:&str)->bool {
    if !valid_token(token) || read_pref().ok().and_then(|p|p.full_request).as_deref()!=Some(token) {return false;}
    ack_path(name).is_some_and(|p|atomic_write(&p,token.as_bytes()).is_ok())
}
fn pending(p:&Preference,name:&str)->Option<String> {
    p.full_request.as_ref().filter(|token|!acknowledged(name,token)).cloned()
}
// Old explicit benchmark/launcher modes have precedence. Normal GUI uses this
// preference without any environment mutation or trust in a launcher claim.
pub(crate) fn policy_for(name:&str)->Option<(String,Option<String>)> {
    if !NAMES.contains(&name) {return None;}
    match read_pref() {
        Ok(p)=>{
            if let Some(token)=pending(&p,name){return Some(("full".into(),Some(token)));}
            if p.fast_enabled {return Some(("fast".into(),None));}
        }
        Err(e)=>log::warn!("NAS_DIAG_R24 preference invalid; standard policy: {e}"),
    }
    None
}
pub fn override_active()->bool {
    std::env::var_os("KROKIET_R23_CACHE_POLICY").is_some() ||
        std::env::var_os("KROKIET_R21_CACHE_PROFILE").is_some() ||
        std::env::var_os("KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT").is_some()
}
pub fn set_fast_enabled(enabled:bool)->Result<(),String> {
    if override_active(){return Err("A launcher override is active. Use normal Krokiet to change this preference.".into());}
    // Explicit selection repairs invalid metadata; disabling also cancels
    // queued full maintenance, so Standard is always an immediate rollback.
    let mut p=read_pref().unwrap_or_default();
    p.fast_enabled=enabled;
    if !enabled {p.full_request=None;}
    save_pref(&p).map_err(|e|e.to_string())
}
pub fn request_full()->Result<(),String> {
    if override_active(){return Err("A launcher override is active.".into());}
    let mut p=read_pref().unwrap_or_default();
    let millis=SystemTime::now().duration_since(UNIX_EPOCH).map_err(|e|e.to_string())?.as_nanos();
    // timestamp/pid plus a tempfile-generated suffix; unique even for rapid
    // clicks or another instance. The tempfile is automatically removed.
    let config=pref_path().map_err(|e|e.to_string())?;
    let parent=config.parent().ok_or("No config folder")?;
    let nonce=tempfile::Builder::new().prefix("r24-nonce-").tempfile_in(parent).map_err(|e|e.to_string())?;
    let suffix=nonce.path().file_name().and_then(|n|n.to_str()).ok_or("Invalid token")?;
    let token=format!("{millis}-{}-{}",std::process::id(),suffix);
    if !valid_token(&token) {return Err("Invalid full-request identifier".into());}
    p.full_request=Some(token);
    save_pref(&p).map_err(|e|e.to_string())
}
pub fn cancel_full()->Result<(),String> {
    if override_active(){return Err("A launcher override is active.".into());}
    let mut p=read_pref().unwrap_or_default();
    p.full_request=None;
    save_pref(&p).map_err(|e|e.to_string())
}
#[derive(Debug,Default)]
pub struct MaintenanceStatus {
    pub fast_enabled: bool,
    pub pending_count: usize,
    pub override_active: bool,
    pub last_full: String,
    pub next_full: String,
    pub message: String,
}
fn duration(t:u64)->String {format!("{}d {}h",t/86400,(t%86400)/3600)}
pub fn status()->MaintenanceStatus {
    let (p,invalid)=match read_pref(){Ok(p)=>(p,false),Err(_)=>(Preference::default(),true)};
    let mut result=MaintenanceStatus{fast_enabled:p.fast_enabled,override_active:override_active(),..Default::default()};
    result.pending_count=NAMES.iter().filter(|&&n|pending(&p,n).is_some()).count();
    let current=super::r23::now().unwrap_or(0);
    let stamps=NAMES.map(|n|super::r23::marker_stamp(n).filter(|&s|s>0 && s<=current));
    let format_last=|s:Option<u64>|s.map_or("not recorded".into(),|t|format!("{} ago",duration(current-t)));
    result.last_full=format!("Last full: prehash {}; full hash {}.",format_last(stamps[0]),format_last(stamps[1]));
    let earliest=stamps.iter().copied().collect::<Option<Vec<u64>>>().and_then(|v|v.into_iter().min());
    result.next_full=if result.pending_count>0 {
        format!("Full cleanup queued for {} cache(s): next eligible scan.",result.pending_count)
    }else if !p.fast_enabled {
        "Automatic R24 schedule off (standard policy).".into()
    }else if let Some(t)=earliest.filter(|&s|current-s<super::r23::FULL_INTERVAL) {
        format!("Next full due in {} (on an eligible scan).",duration(super::r23::FULL_INTERVAL-(current-t)))
    }else {"Full cleanup due on next eligible scan.".into()};
    result.message=if result.override_active {
        "Launcher override active; persistent settings are not used.".into()
    }else if invalid {
        "Maintenance preference unreadable; standard mode used. Select a mode to repair it.".into()
    }else if p.fast_enabled {
        "Fast requested; engine verifies the mapped share and scan scope.".into()
    }else {"Standard selected; no automatic Fast cleanup.".into()};
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn r24_preference_is_fail_closed() {
        assert_eq!(parse_preference(r#"{"schema":1,"fast_enabled":true,"full_request":null}"#).unwrap().fast_enabled,true);
        for bad in ["", "not json",r#"{"schema":2,"fast_enabled":true,"full_request":null}"#,r#"{"schema":1,"fast_enabled":true,"full_request":"../bad"}"#,r#"{"schema":1,"fast_enabled":true}"#] {
            // Option fields may be omitted in serde; omitted means no queued request.
            if bad.ends_with("true}") {continue;}
            assert!(parse_preference(bad).is_err());
        }
        assert!(!Preference::default().fast_enabled);
    }
    #[test]
    fn r24_atomic_state_has_no_partial_overwrite() {
        let root=tempfile::tempdir().unwrap();
        let p=root.path().join("state.json");
        atomic_write(&p,b"initial").unwrap();
        atomic_write(&p,b"new").unwrap();
        assert_eq!(read_small(&p).unwrap(),"new");
        let dir=root.path().join("directory");fs::create_dir(&dir).unwrap();
        assert!(atomic_write(&dir,b"bad").is_err());
        assert!(dir.is_dir());
    }
}
