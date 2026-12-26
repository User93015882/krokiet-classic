#!/usr/bin/env python3
"""R26 opt-in two-candidate directory identity cache; no cached IDs across scans."""
from pathlib import Path
import sys
if len(sys.argv)!=2: sys.exit("Usage: apply-v26al-r26-pair-identity.py czkawka")
root=Path(sys.argv[1]); here=Path(__file__).parent
mod=root/"czkawka_core/src/tools/duplicate/mod.rs"
core=root/"czkawka_core/src/tools/duplicate/core.rs"
a=mod.read_text(encoding="utf-8"); b=core.read_text(encoding="utf-8")
def rep(s,old,new):
    if s.count(old)!=1: sys.exit(f"R26_ABORT expected one anchor, found {s.count(old)}: {old[:130]!r}")
    return s.replace(old,new,1)
fields=["pair_attempts","pair_successes","pair_fallbacks","direct_calls","direct_ns"]
a=rep(a,"    v26w_direct_files: u64,","    v26w_direct_files: u64,\n"+"\n".join(f"    r26_{k}: u64," for k in fields))
a=rep(a,"    v26w_single_candidate_dirs: std::collections::HashSet<std::path::PathBuf>,",
'''    v26w_single_candidate_dirs: std::collections::HashSet<std::path::PathBuf>,
    r26_pairs: std::collections::HashMap<std::path::PathBuf, Vec<std::ffi::OsString>>,''')
a=rep(a,'''    pub(crate) fn v26w_from_groups(groups: &[(u64, Vec<FileEntry>)]) -> Self {
        let mut cache = Self::default();
        if std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT")
            .as_deref() != Some(std::ffi::OsStr::new("1")) {
            return cache;
        }''','''    pub(crate) fn v26w_from_groups(groups: &[(u64, Vec<FileEntry>)], verified_scope: bool) -> Self {
        let mut cache = Self::default();
        let requested = r26_pair_requested();
        let active = requested && verified_scope
            && ["KROKIET_V26K_DIRECT_FALLBACK_ROOT","KROKIET_V26L_DIRECTORY_ID_ROOT"]
                .iter().all(|key| std::env::var_os(key).as_deref()
                    == Some(std::ffi::OsStr::new(r"W:\\Incoming")));
        if std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT")
            .as_deref() != Some(std::ffi::OsStr::new("1")) {
            log::info!("NAS_DIAG_R26 plan requested={} scope={} pair_dirs=0",
                if requested {"pair"} else {"default"},
                if requested {"fallback"} else {"not-requested"});
            return cache;
        }''')
a=rep(a,"        cache.v26w_single_candidate_dirs = counts.into_iter()",
'''        if active { cache.r26_pairs = r26_plan_pairs(groups,&counts); }
        log::info!("NAS_DIAG_R26 plan requested={} scope={} pair_dirs={}",
            if requested {"pair"} else {"default"},
            if active {"verified"} else if requested {"fallback"} else {"not-requested"},
            cache.r26_pairs.len());
        cache.v26w_single_candidate_dirs = counts.into_iter()''')
# Strict, read-attributes only, non-following handle for the new experiment.
# The legacy direct lookup remains exactly the same open/read/identity operation.
a=rep(a,'''fn v26i_windows_file_identity(path: &Path) -> std::io::Result<Option<(u32, u64)>> {
    use std::os::windows::io::AsRawHandle;''','''fn v26i_windows_file_identity(path: &Path) -> std::io::Result<Option<(u32, u64)>> {
    let file = std::fs::File::open(path)?;
    v26i_windows_handle_identity(&file,false)
}
#[cfg(target_family = "windows")]
fn r26_windows_file_identity(path:&Path) -> std::io::Result<Option<(u32,u64)>> {
    use std::os::windows::fs::OpenOptionsExt;
    // FILE_READ_ATTRIBUTES, normal sharing, OPEN_REPARSE_POINT. Refuse a
    // directory or a reparse point instead of following it to another file.
    let file=std::fs::OpenOptions::new().read(true).access_mode(0x80)
        .share_mode(7).custom_flags(0x00200000).open(path)?;
    v26i_windows_handle_identity(&file,true)
}
#[cfg(target_family = "windows")]
fn v26i_windows_handle_identity(file:&std::fs::File, strict:bool) -> std::io::Result<Option<(u32,u64)>> {
    use std::os::windows::io::AsRawHandle;''')
a=rep(a,'''    let file = std::fs::File::open(path)?;
    let mut info = Info::default();''','''    let mut info = Info::default();''')
a=rep(a,"    let index = (u64::from(info.index_high) << 32) | u64::from(info.index_low);",
'''    if strict && info.attrs & (0x400 | 0x10) != 0 { return Ok(None); }
    let index = (u64::from(info.index_high) << 32) | u64::from(info.index_low);''')
# Same existing directory cache slot; falling back means the exact old code runs.
a=rep(a,'''                        let data = slot.get_or_init(|| {
                            probe.v26l_directory_queries += 1;''','''                        let data = slot.get_or_init(|| {
                            if let Some(names)=shared_directory_cache.r26_pairs.get(parent) {
                                probe.r26_pair_attempts += 1;
                                match r26_pair_ids(parent,names,&mut probe) {
                                    Ok(ids) => { probe.r26_pair_successes += 1; return Ok(ids); }
                                    Err(()) => { probe.r26_pair_fallbacks += 1; }
                                }
                            }
                            probe.v26l_directory_queries += 1;''')
# Keep legacy file-hit accounting (shared lookup hits, including R26 pair hits).
# New precise counters separate avoided native enumerations and direct calls.
a+="\n"+(here/"r26-pair-identity.rs").read_text(encoding="utf-8")
b=rep(b,"                let v26m_directory_cache = V26MDirectoryCache::v26w_from_groups(&grouped_file_entries);",
'''                let v26m_directory_cache = V26MDirectoryCache::v26w_from_groups(&grouped_file_entries,
                    crate::tools::duplicate::r26_pair_requested()
                    && self.get_hide_hard_links()
                    && crate::common::cache::r23::scan_scope(&self.common_data).is_some());''')
b=rep(b,"                let id_v26w_direct_files = AtomicU64::new(0);",
      "                let id_v26w_direct_files = AtomicU64::new(0);\n"+"\n".join(f"                let id_r26_{k} = AtomicU64::new(0);" for k in fields))
b=rep(b,"                            id_v26w_direct_files.fetch_add(identity_probe.v26w_direct_files, Ordering::Relaxed);",
      "                            id_v26w_direct_files.fetch_add(identity_probe.v26w_direct_files, Ordering::Relaxed);\n"+"\n".join(f"                            id_r26_{k}.fetch_add(identity_probe.r26_{k}, Ordering::Relaxed);" for k in fields))
anchor='                info!("NAS_DIAG_V26L directory_identity queries='
b=rep(b,anchor,'''                info!("NAS_DIAG_R26 pair_summary attempts={} successes={} fallbacks={} direct_calls={} direct_ns={} (no_paths; scan_scoped)",
                    id_r26_pair_attempts.load(Ordering::Relaxed),
                    id_r26_pair_successes.load(Ordering::Relaxed),
                    id_r26_pair_fallbacks.load(Ordering::Relaxed),
                    id_r26_direct_calls.load(Ordering::Relaxed),
                    id_r26_direct_ns.load(Ordering::Relaxed));
'''+anchor)
anchor='        println!("R22_PASS case={case} mode={mode} groups={count} members={members} fingerprint={digest} critical_error=false");'
b=rep(b,anchor,'''        if std::env::var_os("KROKIET_R26_TEST_PAIR").is_some() {
            assert_eq!(case,"reconnected");
            assert!(crate::common::cache::r23::scan_scope(&finder.common_data).is_some());
            crate::tools::duplicate::r26_owned_pair_probe(&root);
        }
'''+anchor)
mod.write_text(a,encoding="utf-8");core.write_text(b,encoding="utf-8")
print("R26 pair identity candidate and regression hooks applied")
