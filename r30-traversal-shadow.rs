// R30: scan-local, diagnostic only; never provide IDs to the filtering path.
// Native names/metadata stay in memory and are discarded with the scan.
#[cfg(windows)]
pub(crate) mod r30 {
    use std::collections::HashMap;
    use std::ffi::{OsStr, OsString};
    use std::path::{Path, PathBuf};
    use std::sync::{Arc, Mutex};
    use std::time::Instant;
    use super::v26l_directory_ids;

    const EPOCH: u64 = 116444736000000000;
    const MAX_DIRS: usize = 20000;
    const MAX_ENTRIES: usize = 200000;

    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub(crate) struct NativeEntry {
        pub id: u64,
        pub size: u64,
        pub ticks: u64,
        pub attrs: u32,
    }
    impl NativeEntry {
        pub(crate) fn is_dir(self) -> bool { self.attrs & 0x10 != 0 }
        pub(crate) fn modified(self) -> Option<u64> {
            if self.ticks > i64::MAX as u64 { return None; }
            self.ticks.checked_sub(EPOCH).map(|t| t / 10_000_000).filter(|&t|t != 0)
        }
        fn ordinary(self) -> bool {
            self.id != 0 && self.attrs & 0x400 == 0
                && self.size <= i64::MAX as u64 && self.modified().is_some()
        }
    }
    #[derive(Debug, Default, PartialEq, Eq)]
    pub(crate) struct Snapshot {
        pub volume: u32,
        pub parent_id: u64,
        pub entries: HashMap<OsString,NativeEntry>,
    }
    #[derive(Debug, Default)]
    pub(crate) struct StandardListing {
        entries: HashMap<OsString,bool>,
        total: usize,
        unsupported: bool,
        errors: bool,
    }
    impl StandardListing {
        pub(crate) fn failed(&mut self) { self.total += 1; self.errors = true; }
        pub(crate) fn add(&mut self, name:OsString, typ:std::fs::FileType) {
            self.total += 1;
            if typ.is_symlink() || !(typ.is_dir() || typ.is_file()) { self.unsupported=true; }
            if self.entries.insert(name,typ.is_dir()).is_some() { self.errors=true; }
        }
    }
    #[derive(Debug, Default)]
    struct State {
        dirs: u64, native_queries: u64, matched: u64, standard_errors: u64,
        native_errors: u64, unsupported: u64, listing_mismatch: u64,
        filtered_mismatch: u64, capacity: u64, standard_entries: u64, native_entries: u64,
        native_ns: u64, compare_ns: u64, retained_entries: usize,
        snapshots: HashMap<PathBuf,Snapshot>,
        identity_queries: u64, identity_matched: u64, identity_no_snapshot: u64,
        identity_changed: u64, identity_error: u64,
    }
    #[derive(Debug, Default)]
    pub(crate) struct Shadow { state: Mutex<State> }

    fn selection(valid:bool, scoped:bool, conflict:bool) -> &'static str {
        if !scoped {"scope"} else if !valid {"invalid"} else if conflict {"conflict"} else {"verified"}
    }
    impl Shadow {
        // Only the duplicate size-collection path may construct this object.
        pub(crate) fn select(verified_scope:bool) -> Option<Arc<Self>> {
            let request=std::env::var_os("KROKIET_R30_TRAVERSAL_SHADOW")?;
            let valid=request.as_os_str()==OsStr::new("1");
            let roots=["KROKIET_V26K_DIRECT_FALLBACK_ROOT","KROKIET_V26L_DIRECTORY_ID_ROOT"]
                .iter().all(|key|std::env::var_os(key).as_deref()==Some(OsStr::new(r"W:\Incoming")));
            let singleton=std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref()==Some(OsStr::new("1"));
            let conflict=["KROKIET_R25_WORKER_PROFILE","KROKIET_R26_IDENTITY_PROFILE",
                "KROKIET_R27_SCHEDULE","KROKIET_R28_WORKER_PROFILE","KROKIET_R29_IDENTITY_SHADOW",
                "KROKIET_V26Q_FAST_ROOT","KROKIET_V26U_LARGE_DIR_LIST","KROKIET_V26Q_VALIDATE_ROOT"]
                .iter().any(|key|std::env::var_os(key).is_some());
            let scope=selection(valid,verified_scope && roots && singleton,conflict);
            log::info!("NAS_DIAG_R30 plan scope={} (shadow_only; no_paths)",scope);
            (scope=="verified").then(||Arc::new(Self::default()))
        }
        pub(crate) fn standard_failure(&self) {
            let mut s=self.state.lock().unwrap();
            s.dirs+=1;s.standard_errors+=1;
        }
        // Standard traversal is already finished for this directory. No substitute
        // results or warnings ever enter the scan. Compare all names and types,
        // then independently calculate the filtered file/directory selection.
        pub(crate) fn observe<F:FnOnce(&Snapshot)->bool>(&self,folder:&Path,standard:StandardListing,
            warnings:bool,filtered:F) {
            let started=Instant::now();
            let (_,snapshot)=v26l_directory_ids::enumerate_snapshot(folder);
            let native_ns=started.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64;
            let comparison=Instant::now();
            let count=snapshot.as_ref().map_or(0,|v|v.entries.len());
            let class=match snapshot.as_ref() {
                _ if standard.errors || warnings => "standard",
                None=>"native",
                Some(_v) if standard.unsupported=>"unsupported",
                Some(v) if v.parent_id==0 || v.volume==0
                    || v.entries.values().any(|v|!v.ordinary())=>"unsupported",
                Some(v) if v.entries.len()!=standard.entries.len()
                    || v.entries.iter().any(|(n,v)|standard.entries.get(n)!=Some(&v.is_dir()))=>"listing",
                Some(v) if !filtered(v)=>"filtered",
                Some(_)=>"match",
            };
            let compare_ns=comparison.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64;
            let mut s=self.state.lock().unwrap();
            s.dirs+=1;s.native_queries+=1;
            s.standard_entries+=standard.total as u64;s.native_entries+=count as u64;
            s.native_ns=s.native_ns.saturating_add(native_ns);s.compare_ns=s.compare_ns.saturating_add(compare_ns);
            match class {
                "standard"=>s.standard_errors+=1,
                "native"=>s.native_errors+=1,
                "unsupported"=>s.unsupported+=1,
                "listing"=>s.listing_mismatch+=1,
                "filtered"=>s.filtered_mismatch+=1,
                _=>{
                    if s.snapshots.len()>=MAX_DIRS || s.retained_entries.saturating_add(count)>MAX_ENTRIES
                        || s.snapshots.contains_key(folder) {
                        s.capacity+=1;
                    } else {
                        s.retained_entries+=count;
                        s.snapshots.insert(folder.to_path_buf(),snapshot.expect("classified as match"));
                        s.matched+=1;
                    }
                }
            }
        }
        // Called exactly once for each existing native hardlink query. Compare
        // full native snapshots (parent/volume, names, IDs, sizes, raw times,
        // attributes). Always return the current normal identity result.
        pub(super) fn identity(&self,folder:&Path)->Result<(u32,HashMap<OsString,u64>),()> {
            let (result,snapshot)=v26l_directory_ids::enumerate_snapshot(folder);
            let mut s=self.state.lock().unwrap();
            s.identity_queries+=1;
            match (s.snapshots.get(folder),snapshot.as_ref()) {
                (_,None)=>s.identity_error+=1,
                (None,Some(_))=>s.identity_no_snapshot+=1,
                (Some(before),Some(after)) if before==after=>s.identity_matched+=1,
                (Some(_),Some(_))=>s.identity_changed+=1,
            }
            result
        }
        pub(crate) fn report_traversal(&self) {
            let s=self.state.lock().unwrap();
            log::info!("NAS_DIAG_R30 traversal dirs={} native_queries={} matched={} standard_errors={} native_errors={} unsupported={} listing_mismatch={} filtered_mismatch={} capacity={} standard_entries={} native_entries={} native_ns={} compare_ns={} (shadow_only; no_paths)",
                s.dirs,s.native_queries,s.matched,s.standard_errors,s.native_errors,s.unsupported,s.listing_mismatch,s.filtered_mismatch,s.capacity,s.standard_entries,s.native_entries,s.native_ns,s.compare_ns);
        }
        pub(super) fn report_identity(&self) {
            let s=self.state.lock().unwrap();
            log::info!("NAS_DIAG_R30 identity queries={} matched={} no_snapshot={} changed={} errors={} (shadow_only; no_paths)",
                s.identity_queries,s.identity_matched,s.identity_no_snapshot,s.identity_changed,s.identity_error);
        }
    }
    #[cfg(test)]
    mod r30_shadow_tests {
        use super::*;
        fn standard(folder:&Path)->StandardListing {
            let mut out=StandardListing::default();
            for e in std::fs::read_dir(folder).unwrap() {
                let e=e.unwrap();out.add(e.file_name(),e.file_type().unwrap());
            }
            out
        }
        #[test]
        fn r30_scope_and_unsafe_metadata_fail_closed() {
            assert_eq!(selection(true,false,false),"scope");
            assert_eq!(selection(false,true,false),"invalid");
            assert_eq!(selection(true,true,true),"conflict");
            assert_eq!(selection(true,true,false),"verified");
            let e=NativeEntry{id:1,size:10,ticks:EPOCH+10000000,attrs:0x20};
            assert!(e.ordinary());assert_eq!(e.modified(),Some(1));
            assert!(!NativeEntry{attrs:0x420,..e}.ordinary());
            assert!(!NativeEntry{id:0,..e}.ordinary());
            assert!(!NativeEntry{ticks:EPOCH-1,..e}.ordinary());
            assert!(!NativeEntry{ticks:u64::MAX,..e}.ordinary());
            assert!(!NativeEntry{size:u64::MAX,..e}.ordinary());
        }
        #[test]
        fn r30_real_listing_identity_and_mutation() {
            let dir=tempfile::tempdir().unwrap();let scan=dir.path().join("scan");
            std::fs::create_dir(&scan).unwrap();let p=scan.as_path();
            std::fs::write(p.join("one"),b"same data").unwrap();
            std::fs::hard_link(p.join("one"),p.join("link")).unwrap();
            std::fs::write(p.join("copy"),b"same data").unwrap();
            std::fs::create_dir(p.join("empty")).unwrap();
            let shadow=Shadow::default();
            shadow.observe(p,standard(p),false,|v|v.entries.len()==4);
            let baseline=v26l_directory_ids::enumerate(p).unwrap();
            assert_eq!(shadow.identity(p).unwrap(),baseline);
            {let s=shadow.state.lock().unwrap();assert_eq!(s.matched,1);assert_eq!(s.identity_matched,1);}
            // Hold the old inode under a new name so a replacement cannot reuse it.
            std::fs::rename(p.join("copy"),dir.path().join("old")).unwrap();
            std::fs::write(p.join("copy"),b"same data").unwrap();
            let current=v26l_directory_ids::enumerate(p).unwrap();
            assert_eq!(shadow.identity(p).unwrap(),current);
            assert_ne!(baseline.1[OsStr::new("copy")],current.1[OsStr::new("copy")]);
            assert_eq!(baseline.1.len(),current.1.len());
            assert_eq!(current.1[OsStr::new("one")],current.1[OsStr::new("link")]);
            assert_eq!(shadow.state.lock().unwrap().identity_changed,1);
        }
        #[test]
        fn r30_reparse_directory_is_never_accepted() {
            // Symlink creation may require Developer Mode or an elevated CI token.
            // When unavailable, the synthetic attribute refusal above remains
            // mandatory; report this local real-reparse probe as skipped.
            let root=tempfile::tempdir().unwrap();
            let scan=root.path().join("scan");
            let target=root.path().join("target");
            std::fs::create_dir(&scan).unwrap();
            std::fs::create_dir(&target).unwrap();
            let link=scan.join("link");
            if std::os::windows::fs::symlink_dir(&target,&link).is_err() {
                println!("R30_REAL_REPARSE_SKIP symlink_creation_unavailable");
                return;
            }
            let shadow=Shadow::default();
            shadow.observe(&scan,standard(&scan),false,|_|true);
            std::fs::remove_dir(&link).unwrap();
            let s=shadow.state.lock().unwrap();
            assert_eq!(s.matched,0);
            assert_eq!(s.unsupported+s.native_errors,1);
            println!("R30_REAL_REPARSE_PASS");
        }
        #[test]
        fn r30_unavailable_listing_and_filter_fallbacks() {
            let dir=tempfile::tempdir().unwrap();let p=dir.path();
            std::fs::write(p.join("file"),b"x").unwrap();
            let shadow=Shadow::default();
            shadow.observe(p,standard(p),false,|_|false);
            assert_eq!(shadow.state.lock().unwrap().filtered_mismatch,1);
            assert!(shadow.identity(p).is_ok());
            assert_eq!(shadow.state.lock().unwrap().identity_no_snapshot,1);
            let mut stale=standard(p);
            std::fs::write(p.join("new"),b"x").unwrap();
            shadow.observe(p,stale,false,|_|true);
            assert_eq!(shadow.state.lock().unwrap().listing_mismatch,1);
            stale=standard(p);
            shadow.observe(&p.join("missing"),stale,false,|_|true);
            assert_eq!(shadow.state.lock().unwrap().native_errors,1);
            assert!(shadow.identity(&p.join("missing")).is_err());
            assert_eq!(shadow.state.lock().unwrap().identity_error,1);
            assert!(shadow.identity(&p.join("file")).is_err());
            assert_eq!(shadow.state.lock().unwrap().identity_error,2);
            shadow.standard_failure();
            assert_eq!(shadow.state.lock().unwrap().standard_errors,1);
            // Model a denied/unreadable standard entry without changing ACLs.
            let mut denied=standard(p);denied.failed();
            shadow.observe(p,denied,false,|_|true);
            assert_eq!(shadow.state.lock().unwrap().standard_errors,2);
            let stale=standard(p);
            shadow.observe(p,stale,true,|_|true);
            assert_eq!(shadow.state.lock().unwrap().standard_errors,3);
        }
    }
}
