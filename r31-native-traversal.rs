// R31 opt-in native traversal. Native IDs are deliberately discarded before
// returning any traversal entry; the established hardlink stage stays independent.
#[cfg(windows)]
pub(crate) mod r31 {
    use std::collections::HashMap;
    use std::ffi::{OsStr,OsString};
    use std::path::{Component,Path,PathBuf};
    use std::sync::{Arc,Mutex};
    use std::time::Instant;
    use super::{r30,v26l_directory_ids};

    #[derive(Debug)]
    pub(crate) struct Entry {
        pub name:OsString,
        pub is_dir:bool,
        pub size:u64,
        pub modified:u64,
    }
    #[derive(Debug,Default)]
    struct State {
        native_queries:u64,native_dirs:u64,standard_dirs:u64,query_errors:u64,
        unsupported:u64,blocked:u64,native_entries:u64,standard_entries:u64,
        native_files:u64,selected_files:u64,selected_dirs:u64,native_ns:u64,filter_ns:u64,
        // Once a directory needs the original traversal, its descendants stay
        // on the original traversal too (including possible junction targets).
        blocked_roots:Vec<PathBuf>,
    }
    #[derive(Debug,Default)]
    pub(crate) struct Plan { state:Mutex<State> }
    fn choice(valid:bool,scope:bool,conflict:bool)->&'static str {
        if !scope {"scope"} else if !valid {"invalid"} else if conflict {"conflict"} else {"verified"}
    }
    fn validated(snapshot:r30::Snapshot, order:Vec<OsString>)->Option<Vec<Entry>> {
        if snapshot.volume==0 || snapshot.parent_id==0 || order.len()!=snapshot.entries.len() {return None;}
        let mut entries=snapshot.entries;
        let mut selected=Vec::with_capacity(order.len());
        // Windows directory enumeration can expose stale metadata for another
        // name of a hardlinked file. Never accept a listing that disagrees
        // about the size/type/normalized timestamp of the same native ID.
        // This map is strictly local validation; IDs never reach traversal
        // results, caches or the independent hardlink lookup.
        let mut aliases=HashMap::with_capacity(order.len());
        for name in order {
            let mut components=Path::new(&name).components();
            if !matches!(components.next(),Some(Component::Normal(n)) if n==name.as_os_str())
                || components.next().is_some() {return None;}
            let item=entries.remove(&name)?;
            // Reparse, device, offline and recall entries are not safe substitutes.
            // Refuse the entire listing even if the entry would be excluded.
            if item.id==0 || item.attrs & (0x400|0x40|0x1000|0x40000|0x400000)!=0
                || item.size>i64::MAX as u64 {return None;}
            let modified=item.modified()?;
            let is_dir=item.is_dir();
            let metadata=(is_dir,item.size,modified);
            if let Some(previous)=aliases.insert(item.id,metadata) {
                if is_dir || previous!=metadata {return None;}
            }
            selected.push(Entry{name,is_dir,size:item.size,modified});
        }
        if !entries.is_empty() {return None;}
        Some(selected)
    }
    impl Plan {
        pub(crate) fn select(verified:bool)->Option<Arc<Self>> {
            let request=std::env::var_os("KROKIET_R31_NATIVE_TRAVERSAL")?;
            let roots=["KROKIET_V26K_DIRECT_FALLBACK_ROOT","KROKIET_V26L_DIRECTORY_ID_ROOT"]
                .iter().all(|k|std::env::var_os(k).as_deref()==Some(OsStr::new(r"W:\Incoming")));
            let singleton=std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref()==Some(OsStr::new("1"));
            let conflict=["KROKIET_R25_WORKER_PROFILE","KROKIET_R26_IDENTITY_PROFILE",
                "KROKIET_R27_SCHEDULE","KROKIET_R28_WORKER_PROFILE","KROKIET_R29_IDENTITY_SHADOW",
                "KROKIET_R30_TRAVERSAL_SHADOW","KROKIET_V26Q_FAST_ROOT",
                "KROKIET_V26U_LARGE_DIR_LIST","KROKIET_V26Q_VALIDATE_ROOT"]
                .iter().any(|k|std::env::var_os(k).is_some());
            let scope=choice(request.as_os_str()==OsStr::new("1"),verified && roots && singleton,conflict);
            log::info!("NAS_DIAG_R31 plan scope={} (opt_in; independent_hardlinks; no_paths)",scope);
            (scope=="verified").then(||Arc::new(Self::default()))
        }
        pub(crate) fn query(&self,folder:&Path)->Option<Vec<Entry>> {
            {
                let mut s=self.state.lock().unwrap();
                if s.blocked_roots.iter().any(|root|folder.starts_with(root)) {
                    s.blocked+=1;
                    return None;
                }
                s.native_queries+=1;
            }
            let start=Instant::now();
            let ordered=v26l_directory_ids::enumerate_ordered_snapshot(folder);
            let (result,query_error)=match ordered {
                Some((snapshot,order))=>(validated(snapshot,order),false),
                None=>(None,true),
            };
            let elapsed=start.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64;
            let mut s=self.state.lock().unwrap();
            s.native_ns=s.native_ns.saturating_add(elapsed);
            if result.is_none() {
                if query_error {s.query_errors+=1;} else {s.unsupported+=1;}
                s.blocked_roots.push(folder.to_path_buf());
            }
            result
        }
        pub(crate) fn finish_native(&self,entries:usize,files:usize,selected_files:usize,selected_dirs:usize,filter_ns:u64) {
            let mut s=self.state.lock().unwrap();
            s.native_dirs+=1;s.native_entries+=entries as u64;s.native_files+=files as u64;
            s.selected_files+=selected_files as u64;s.selected_dirs+=selected_dirs as u64;
            s.filter_ns=s.filter_ns.saturating_add(filter_ns);
        }
        pub(crate) fn finish_standard(&self,entries:usize) {
            let mut s=self.state.lock().unwrap();
            s.standard_dirs+=1;s.standard_entries+=entries as u64;
        }
        pub(crate) fn report(&self) {
            let s=self.state.lock().unwrap();
            log::info!("NAS_DIAG_R31 traversal dirs={} native_queries={} native_dirs={} standard_dirs={} query_errors={} unsupported={} blocked={} native_entries={} standard_entries={} native_files={} selected_files={} selected_dirs={} native_ns={} filter_ns={} (independent_hardlinks; no_paths)",
                s.native_dirs+s.standard_dirs,s.native_queries,s.native_dirs,s.standard_dirs,s.query_errors,s.unsupported,s.blocked,s.native_entries,s.standard_entries,s.native_files,s.selected_files,s.selected_dirs,s.native_ns,s.filter_ns);
        }
    }
    #[cfg(test)]
    mod r31_native_tests {
        use super::*;
        use std::collections::HashMap;
        fn test_snapshot(name:&str,item:r30::NativeEntry)->(r30::Snapshot,Vec<OsString>) {
            let name=OsString::from(name);
            (r30::Snapshot{volume:1,parent_id:2,entries:HashMap::from([(name.clone(),item)])},vec![name])
        }
        #[test]
        fn r31_scope_and_listing_validation() {
            assert_eq!(choice(true,false,false),"scope");
            assert_eq!(choice(false,true,false),"invalid");
            assert_eq!(choice(true,true,true),"conflict");
            assert_eq!(choice(true,true,false),"verified");
            let e=r30::NativeEntry{id:4,size:7,ticks:116444736010000000,attrs:0x20};
            let (snapshot,order)=test_snapshot("file.txt",e);
            let v=validated(snapshot,order).unwrap();assert_eq!(v[0].size,7);assert_eq!(v[0].modified,1);
            for invalid in [r30::NativeEntry{attrs:0x400,..e},r30::NativeEntry{attrs:0x1000,..e},
                r30::NativeEntry{id:0,..e},r30::NativeEntry{ticks:0,..e},r30::NativeEntry{size:u64::MAX,..e}] {
                let (s,o)=test_snapshot("file.txt",invalid);assert!(validated(s,o).is_none());
            }
            for name in ["..","a\\b","a/","C:escape",""] {
                let (s,o)=test_snapshot(name,e);assert!(validated(s,o).is_none());
            }
            let (s,mut o)=test_snapshot("file.txt",e);o.push(o[0].clone());assert!(validated(s,o).is_none());
            // A shared identity with matching metadata is ordinary, but a
            // stale directory entry must never reach native traversal.
            let alias=OsString::from("alias.txt");
            let (mut s,mut o)=test_snapshot("file.txt",e);
            s.entries.insert(alias.clone(),e);o.push(alias.clone());
            assert_eq!(validated(s,o).unwrap().len(),2);
            for stale in [r30::NativeEntry{size:17,..e},
                r30::NativeEntry{ticks:e.ticks+10000000,..e},
                r30::NativeEntry{attrs:0x10,..e}] {
                let (mut s,mut o)=test_snapshot("file.txt",e);
                s.entries.insert(alias.clone(),stale);o.push(alias.clone());
                assert!(validated(s,o).is_none());
            }
        }
        #[test]
        fn r31_actual_native_and_standard_listing() {
            let tmp=tempfile::tempdir().unwrap();let root=tmp.path();
            std::fs::write(root.join("one"),b"hello").unwrap();
            std::fs::hard_link(root.join("one"),root.join("hardlink")).unwrap();
            std::fs::write(root.join("copy"),b"hello").unwrap();
            std::fs::create_dir(root.join("directory")).unwrap();
            let plan=Plan::default();let entries=plan.query(root).unwrap();
            let native:HashMap<_,_>=entries.iter().map(|e|(e.name.clone(),(e.is_dir,if e.is_dir {0}else{e.size},if e.is_dir {0}else{e.modified}))).collect();
            let standard:HashMap<_,_>=std::fs::read_dir(root).unwrap().map(|e|{
                let e=e.unwrap();let m=e.metadata().unwrap();let dir=m.is_dir();
                (e.file_name(),(dir,if dir{0}else{m.len()},if dir{0}else{m.modified().unwrap().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs()}))
            }).collect();
            assert_eq!(native,standard);
            plan.finish_native(entries.len(),3,3,1,1);
            // The ordinary, separate identity query still sees the original hardlinks.
            let (_,ids)=v26l_directory_ids::enumerate(root).unwrap();
            assert_eq!(ids[OsStr::new("one")],ids[OsStr::new("hardlink")]);
            assert_ne!(ids[OsStr::new("one")],ids[OsStr::new("copy")]);
            // Ordinary file mutation and directory membership mutation must
            // always appear in a fresh native listing (no retained snapshots).
            std::fs::write(root.join("copy"),b"updated file data").unwrap();
            let next=plan.query(root).unwrap();
            assert_eq!(next.iter().find(|e|e.name.as_os_str()==OsStr::new("copy")).unwrap().size,17);
            plan.finish_native(next.len(),3,3,1,0);
            std::fs::remove_file(root.join("copy")).unwrap();
            std::fs::write(root.join("new"),b"new data").unwrap();
            let next=plan.query(root).unwrap();
            assert!(!next.iter().any(|e|e.name.as_os_str()==OsStr::new("copy")));
            assert_eq!(next.iter().find(|e|e.name.as_os_str()==OsStr::new("new")).unwrap().size,8);
            plan.finish_native(next.len(),3,3,1,0);

            // A hardlink mutation is different: Windows may leave one name's
            // directory-entry size stale until that name is opened. Test the
            // native query BEFORE opening either file handle, so the test
            // really exercises that stale-metadata case if it occurs.
            std::fs::write(root.join("one"),b"updated file data").unwrap();
            let after=plan.query(root);
            let actual_one=std::fs::File::open(root.join("one")).unwrap().metadata().unwrap().len();
            let actual_alias=std::fs::File::open(root.join("hardlink")).unwrap().metadata().unwrap().len();
            assert_eq!((actual_one,actual_alias),(17,17));
            match after {
                Some(entries)=>{
                    // Both aliases must be fresh if the native listing was accepted.
                    assert_eq!(entries.iter().find(|e|e.name.as_os_str()==OsStr::new("one")).unwrap().size,actual_one);
                    assert_eq!(entries.iter().find(|e|e.name.as_os_str()==OsStr::new("hardlink")).unwrap().size,actual_alias);
                    plan.finish_native(entries.len(),3,3,1,0);
                    let s=plan.state.lock().unwrap();
                    assert_eq!((s.native_queries,s.native_dirs,s.native_entries,s.unsupported),(4,4,16,0));
                    println!("R31_HARDLINK_MUTATION_FRESH");
                }
                None=>{
                    // An inconsistent listing is rejected, not silently
                    // accepted with the stale size. The normal path continues.
                    plan.finish_standard(std::fs::read_dir(root).unwrap().count());
                    assert!(plan.query(&root.join("directory")).is_none());
                    plan.finish_standard(0);
                    let s=plan.state.lock().unwrap();
                    assert_eq!((s.native_queries,s.native_dirs,s.native_entries,s.unsupported,s.query_errors,s.blocked,s.standard_dirs),(4,3,12,1,0,1,2));
                    println!("R31_HARDLINK_MUTATION_FALLBACK");
                }
            }
        }
        #[test]
        fn r31_error_and_descendant_fallback() {
            let tmp=tempfile::tempdir().unwrap();
            let missing=tmp.path().join("missing");
            let plan=Plan::default();
            assert!(plan.query(&missing).is_none());plan.finish_standard(0);
            std::fs::create_dir(&missing).unwrap();
            let child=missing.join("child");std::fs::create_dir(&child).unwrap();
            assert!(plan.query(&child).is_none());plan.finish_standard(0);
            let sibling=tmp.path().join("missing-other");std::fs::create_dir(&sibling).unwrap();
            std::fs::write(sibling.join("file"),b"one").unwrap();
            let entries=plan.query(&sibling).unwrap();
            plan.finish_native(entries.len(),1,1,0,0);
            let s=plan.state.lock().unwrap();
            assert_eq!((s.query_errors,s.blocked,s.native_dirs,s.standard_dirs),(1,1,1,2));
        }
        #[test]
        fn r31_real_reparse_falls_back() {
            let tmp=tempfile::tempdir().unwrap();let root=tmp.path().join("scan");let target=tmp.path().join("target");
            std::fs::create_dir(&root).unwrap();std::fs::create_dir(&target).unwrap();
            let link=root.join("link");
            if std::os::windows::fs::symlink_dir(&target,&link).is_err() {
                println!("R31_REAL_REPARSE_SKIP symlink_creation_unavailable");return;
            }
            let plan=Plan::default();assert!(plan.query(&root).is_none());plan.finish_standard(1);
            assert!(plan.query(&link).is_none());plan.finish_standard(0);
            std::fs::remove_dir(&link).unwrap();
            let s=plan.state.lock().unwrap();assert_eq!(s.query_errors+s.unsupported,1);assert_eq!(s.blocked,1);assert_eq!(s.native_dirs,0);
            println!("R31_REAL_REPARSE_PASS");
        }
    }
}
