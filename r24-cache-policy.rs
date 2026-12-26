// R23: fail-closed, explicit opt-in, scoped cache existence checks.
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use std::fs;
use crate::common::config_cache_path::get_config_cache_path;
use crate::common::tool_data::CommonToolData;
use crate::common::model::ToolType;
use crate::helpers::messages::Messages;
use log::debug;

pub(crate) const FULL_INTERVAL: u64 = 28 * 24 * 60 * 60;
const PROOF: &str = "verified-synology-data-share";

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum Action {
    #[default]
    Standard,
    Fast,
    Full,
    Idle,
}
impl Action {
    pub(crate) fn label(self) -> &'static str {
        match self { Self::Standard => "standard", Self::Fast => "fast", Self::Full => "full", Self::Idle => "idle" }
    }
    pub(crate) fn managed(self) -> bool { matches!(self, Self::Fast | Self::Full) }
}
#[derive(Default, Debug)]
pub(crate) struct Plan {
    pub(crate) requested: bool,
    pub(crate) action: Action,
    pub(crate) loaded: bool,
    scope: Option<Vec<String>>,
    mode: String,
    request: Option<String>,
}
fn eligible_cache(name: &str) -> bool {
    matches!(name, "cache_duplicates_Blake3_prehash_120.bin" | "cache_duplicates_Blake3_120.bin")
}
pub(crate) fn now() -> Option<u64> { SystemTime::now().duration_since(UNIX_EPOCH).ok().map(|t| t.as_secs()) }
fn marker(name: &str) -> Option<PathBuf> {
    if !eligible_cache(name) {return None;}
    get_config_cache_path().map(|p| p.cache_folder.join(format!("r23-full-{name}.stamp")))
}
fn plain_file(path: &Path) -> bool {
    let Ok(m) = fs::symlink_metadata(path) else {return false;};
    if !m.is_file() || m.file_type().is_symlink() {return false;}
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if m.file_attributes() & 0x400 != 0 {return false;}
    }
    true
}
fn fresh(stamp: Option<u64>, current: Option<u64>) -> bool {
    matches!((stamp,current), (Some(s),Some(n)) if s>0 && s<=n && n-s<FULL_INTERVAL)
}
pub(crate) fn marker_stamp(name: &str) -> Option<u64> {
    marker(name).filter(|p| plain_file(p)).and_then(|p| {
        if fs::metadata(&p).ok()?.len()>64 {return None;}
        fs::read_to_string(p).ok()?.trim().parse::<u64>().ok()
    })
}
fn marker_fresh(name: &str) -> bool {fresh(marker_stamp(name),now())}
fn decide(mode: &str, eligible: bool, cleanup: bool, due: bool, full_fresh: bool) -> Action {
    if !eligible || !cleanup {return Action::Standard;}
    match mode {
        "full" => Action::Full,
        "fast" if !full_fresh => Action::Full,
        "fast" if due => Action::Fast,
        "fast" => Action::Idle,
        _ => Action::Standard,
    }
}
#[cfg(windows)]
fn parts(path: &Path) -> Option<Vec<String>> {
    use std::path::{Component, Prefix};
    let mut it=path.components();
    let Component::Prefix(prefix)=it.next()? else {return None;};
    let drive=match prefix.kind() {Prefix::Disk(d)|Prefix::VerbatimDisk(d)=>d,_=>return None};
    if !drive.eq_ignore_ascii_case(&b'W') || it.next()!=Some(Component::RootDir) {return None;}
    let mut result=Vec::new();
    for c in it {
        let Component::Normal(n)=c else {return None;};
        let n=n.to_str()?;
        // Reject ambiguous Windows aliases/trailing spaces/dots and streams.
        if n.ends_with([' ', '.']) || n.contains(':') {return None;}
        result.push(n.to_ascii_lowercase());
    }
    if result.first().map(String::as_str)!=Some("incoming") {return None;}
    Some(result)
}
#[cfg(not(windows))]
fn parts(_path: &Path) -> Option<Vec<String>> {None}
#[cfg(windows)]
fn correct_mapping() -> bool {
    #[link(name="Mpr")]
    unsafe extern "system" {
        fn WNetGetConnectionW(local: *const u16, remote: *mut u16, len: *mut u32) -> u32;
    }
    let local=[87u16,58,0];
    let mut remote=[0u16;512];
    let mut len=remote.len() as u32;
    if unsafe {WNetGetConnectionW(local.as_ptr(),remote.as_mut_ptr(),&mut len)}!=0 {return false;}
    let end=remote.iter().position(|&c| c==0).unwrap_or(remote.len());
    String::from_utf16(&remote[..end]).is_ok_and(|s|s.trim_end_matches('\\').eq_ignore_ascii_case(r"\\192.168.45.21\data"))
}
#[cfg(windows)]
fn verified_root(path: &Path) -> bool {
    use std::os::windows::fs::MetadataExt;
    use std::path::Component;
    if !correct_mapping() {return false;}
    let mut check=PathBuf::from("W:\\");
    for component in path.components() {
        if let Component::Normal(n)=component {
            check.push(n);
            let Ok(m)=fs::symlink_metadata(&check) else {return false;};
            if !m.is_dir() || m.file_attributes() & 0x400 != 0 {return false;}
        }
    }
    true
}
#[cfg(not(windows))]
fn verified_root(_path: &Path) -> bool {false}
fn scan_scope(cd: &CommonToolData) -> Option<Vec<String>> {
    if cd.tool_type!=ToolType::Duplicate || !cd.recursive_search || cd.use_reference_folders {return None;}
    let d=&cd.directories;
    if d.original_included_paths.len()!=1 || d.included_directories.len()!=1 ||
        !d.included_files.is_empty() || !d.original_reference_paths.is_empty() ||
        !d.reference_directories.is_empty() || !d.reference_files.is_empty() {return None;}
    let root=&d.included_directories[0];
    let scope=parts(root)?;
    if parts(&d.original_included_paths[0])?!=scope || !verified_root(root) {return None;}
    Some(scope)
}
impl Plan {
    pub(crate) fn from_scan(name: &str, cd: &CommonToolData) -> Self {
        if let Some(raw)=std::env::var_os("KROKIET_R23_CACHE_POLICY") {
            let mode=raw.into_string().unwrap_or_default();
            let scope=if eligible_cache(name) && matches!(mode.as_str(),"fast"|"full") &&
                std::env::var("KROKIET_R23_VERIFIED").ok().as_deref()==Some(PROOF) {scan_scope(cd)} else {None};
            return Self {requested:true,mode,scope,..Self::default()};
        }
        // Leave old explicitly selected R21/V26X experiments untouched.
        if super::r24::override_active() || !eligible_cache(name) {return Self::default();}
        let Some((mode,request))=super::r24::policy_for(name) else {
            debug!("NAS_DIAG_R24 policy cache={} source=persistent mode=standard",name);
            return Self::default();
        };
        debug!("NAS_DIAG_R24 policy cache={} source=persistent mode={} request_pending={}",name,mode,request.is_some());
        Self {requested:true,mode,request,scope:scan_scope(cd),..Self::default()}
    }
    pub(crate) fn select(&mut self,name:&str,cleanup:bool,due:bool) {
        if !self.requested {return;}
        let eligible=self.scope.is_some();
        let is_fresh=eligible && marker_fresh(name);
        self.action=decide(&self.mode,eligible,cleanup,due,is_fresh);
        let reason=if !cleanup {"cleanup_disabled"} else if !eligible {"scope_unverified"} else if self.mode=="full" {"manual_full"} else if !is_fresh {"full_marker_due"} else if due {"weekly_due"} else {"not_due"};
        debug!("NAS_DIAG_R23 selection cache={} mode={} action={} reason={} ordinary_due={} marker_fresh={}",name,self.mode,self.action.label(),reason,due,is_fresh);
    }
    pub(crate) fn pending(&self)->Pending {
        Pending {action:self.action,request:self.request.clone()}
    }
    pub(crate) fn matches(&self,path:&Path)->bool {
        match (&self.scope,parts(path)) {
            (Some(scope),Some(p)) => p.len()>scope.len() && p.starts_with(scope),
            _=>false,
        }
    }
}
#[derive(Clone,Debug)]
pub(crate) struct Pending {
    action: Action,
    request: Option<String>,
}
pub(crate) fn begin_scan(cd:&mut CommonToolData) {
    cd.r23_pending_maintenance.clear();
    cd.r24_saved_maintenance.clear();
}
pub(crate) fn finish(cd: &mut CommonToolData,name:&str,messages:&Messages) {
    let Some(pending)=cd.r23_pending_maintenance.remove(name) else {return;};
    if !pending.action.managed() || cd.stopped_search || !cd.delete_outdated_cache ||
        messages.messages.is_empty() || !messages.warnings.is_empty() || !messages.errors.is_empty() ||
        messages.critical.is_some() || scan_scope(cd).is_none() {
        debug!("NAS_DIAG_R23 commit_rejected cache={} action={}",name,pending.action.label());
        return;
    }
    // The actual cache was saved, but no schedule/acknowledgement is advanced
    // yet: a later hash stage can be interrupted or fail.
    debug!("NAS_DIAG_R24 save_verified cache={} action={}",name,pending.action.label());
    cd.r24_saved_maintenance.insert(name.to_string(),pending);
}
pub(crate) fn commit_scan(cd:&mut CommonToolData, stopped:bool, completed:bool) {
    let saved=std::mem::take(&mut cd.r24_saved_maintenance);
    cd.r23_pending_maintenance.clear();
    if saved.is_empty(){return;}
    if stopped || !completed || cd.stopped_search || !cd.delete_outdated_cache ||
        cd.text_messages.critical.is_some() || !cd.text_messages.errors.is_empty() || !cd.text_messages.warnings.is_empty() || scan_scope(cd).is_none() {
        debug!("NAS_DIAG_R24 scan_commit_rejected saved={} stopped={} completed={} warnings={} errors={}",saved.len(),stopped||cd.stopped_search,completed,cd.text_messages.warnings.len(),cd.text_messages.errors.len());
        return;
    }
    for (name,pending) in saved {
        let action=pending.action;
        let mut written=false;
        if action==Action::Full {
            if let (Some(p),Some(t))=(marker(&name),now()) {
                written=super::r24::atomic_write(&p,format!("{t}\n").as_bytes()).is_ok();
            }
            if !written {
                debug!("NAS_DIAG_R23 commit_rejected cache={} action=full",name);
                continue;
            }
            if let Some(token)=pending.request.as_deref() {
                let ack=super::r24::acknowledge(&name,token);
                debug!("NAS_DIAG_R24 full_request_ack cache={} acknowledged={}",name,ack);
                if !ack {
                    debug!("NAS_DIAG_R24 request still pending; next eligible scan retries");
                }
            }
        }
        super::cleaning::update_cleaning_timestamp(&name);
        debug!("NAS_DIAG_R23 committed cache={} action={} full_marker_written={}",name,action.label(),written);
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn r23_schedule_is_fail_closed() {
        assert_eq!(decide("fast",true,true,true,true),Action::Fast);
        assert_eq!(decide("fast",true,true,false,true),Action::Idle);
        assert_eq!(decide("fast",true,true,false,false),Action::Full);
        assert_eq!(decide("fast",true,true,true,false),Action::Full);
        assert_eq!(decide("full",true,true,false,true),Action::Full);
        assert_eq!(decide("fast",false,true,true,true),Action::Standard);
        assert_eq!(decide("full",true,false,true,false),Action::Standard);
        assert_eq!(decide("bogus",true,true,true,false),Action::Standard);
        let t=2*FULL_INTERVAL;
        assert!(fresh(Some(t),Some(t)));
        assert!(fresh(Some(t-FULL_INTERVAL+1),Some(t)));
        assert!(!fresh(Some(t-FULL_INTERVAL),Some(t)));
        assert!(!fresh(Some(t+1),Some(t)));
        assert!(!fresh(None,Some(t)));
        assert!(!fresh(Some(t),None));
    }
    #[cfg(windows)]
    #[test]
    fn r23_scope_is_component_safe() {
        let scope=parts(Path::new(r"W:\Incoming\fixture")).unwrap();
        let p=Plan{scope:Some(scope),..Default::default()};
        assert!(p.matches(Path::new(r"w:\INCOMING\FIXTURE\a.dat")));
        for s in [r"W:\Incoming\fixture",r"W:\Incoming\fixture2\a.dat",r"W:\Incoming\fixture\..\a.dat",r"W:\Incoming-old\fixture\a.dat",r"X:\Incoming\fixture\a.dat",r"W:Incoming\fixture\a.dat",r"\\192.168.45.21\data\Incoming\fixture\a.dat"] {
            assert!(!p.matches(Path::new(s)),"unexpected match: {s}");
        }
    }
}
