// R33: fresh hardlink-stage queries scheduled by directory/singleton.
// Never reuses traversal snapshots, cross-scan identities or persistent cache.
#[cfg(windows)]
pub(crate) mod r33 {
    use std::collections::{HashMap,HashSet};
    use std::ffi::{OsStr,OsString};
    use std::path::{Path,PathBuf};
    use std::sync::atomic::{AtomicBool,Ordering};
    use std::time::Instant;
    use rayon::prelude::*;
    use super::{FileEntry,v26l_directory_ids,v26i_windows_file_identity,v26aj_scope_matches};

    type Identity=(u32,u64);
    type DirectoryResult=Result<(u32,HashMap<OsString,u64>),()>;
    const MAX_CANDIDATES:usize=200_000;
    #[derive(Debug,PartialEq,Eq)]
    enum Work {Directory(PathBuf,usize),Singleton(PathBuf)}
    impl Work {
        fn count(&self)->usize{match self{Self::Directory(_,count)=>*count,Self::Singleton(_)=>1}}
        fn path(&self)->&Path{match self{Self::Directory(path,_)|Self::Singleton(path)=>path}}
    }
    #[derive(Debug)]
    pub(crate) struct Plan {tasks:Vec<Work>,candidates:usize,dirs:usize,singles:usize,plan_ns:u64}
    #[derive(Debug,Default)]
    pub(crate) struct Stats {
        pub dirs:u64,pub dir_errors:u64,pub singles:u64,pub single_errors:u64,
        pub dir_ns:u64,pub dir_max_ns:u64,pub single_ns:u64,pub wall_ns:u64,
    }
    #[derive(Debug)]
    enum Finished {Directory(PathBuf,DirectoryResult,u64),Singleton(PathBuf,Option<Identity>,u64)}
    #[derive(Debug)]
    pub(crate) struct Ready {
        dirs:HashMap<PathBuf,DirectoryResult>,
        singles:HashMap<PathBuf,(Option<Identity>,u64)>,
        pub stats:Stats,
        candidates:usize,planned_dirs:usize,planned_singles:usize,plan_ns:u64,
    }
    fn ns(start:Instant)->u64 {start.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64}
    fn choice(scoped:bool,valid:bool,conflict:bool)->&'static str {
        if !scoped {"scope"}else if !valid {"invalid"}else if conflict {"conflict"}else{"verified"}
    }
    impl Plan {
        // Only files in actual size groups of length >= 2 are candidates.
        // Require the same component scope and singleton policy as the old
        // lazy path. Refuse duplicates/ambiguous inputs rather than guessing.
        fn build(groups:&[(u64,Vec<FileEntry>)],root:&Path)->Option<Self> {
            let started=Instant::now();
            let mut parents:HashMap<PathBuf,Vec<PathBuf>>=HashMap::new();
            let mut seen=HashSet::new();
            for (_,files) in groups.iter().filter(|(_,files)|files.len()>1) {
                for file in files {
                    let parent=file.path.parent()?;
                    if !v26aj_scope_matches(&file.path,root)||!v26aj_scope_matches(parent,root)||file.path.file_name().is_none()
                        ||file.path.components().any(|c| matches!(c,std::path::Component::ParentDir))
                        ||seen.len()>=MAX_CANDIDATES||!seen.insert(file.path.clone()){return None;}
                    parents.entry(parent.to_path_buf()).or_default().push(file.path.clone());
                }
            }
            let candidates=seen.len();
            let mut tasks=Vec::with_capacity(parents.len());let mut dirs=0;let mut singles=0;
            for (parent,mut paths) in parents {
                if paths.len()==1{tasks.push(Work::Singleton(paths.pop().unwrap()));singles+=1;}
                else{tasks.push(Work::Directory(parent,paths.len()));dirs+=1;}
            }
            // Large candidate sets first; deterministic tie-break; independent
            // one-task chunks eliminate size-group lock waits for listed dirs.
            tasks.sort_unstable_by(|a,b|b.count().cmp(&a.count()).then_with(||a.path().cmp(b.path())));
            Some(Self{tasks,candidates,dirs,singles,plan_ns:ns(started)})
        }
        pub(crate) fn select(groups:&[(u64,Vec<FileEntry>)],verified:bool,workers:usize)->Option<Self> {
            let request=std::env::var_os("KROKIET_R33_HARDLINK_SCHEDULE")?;
            let roots=["KROKIET_V26K_DIRECT_FALLBACK_ROOT","KROKIET_V26L_DIRECTORY_ID_ROOT"].iter()
                .all(|key|std::env::var_os(key).as_deref()==Some(OsStr::new(r"W:\Incoming")));
            let single=std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref()==Some(OsStr::new("1"));
            let conflict=workers!=2||["KROKIET_R25_WORKER_PROFILE","KROKIET_R26_IDENTITY_PROFILE",
                "KROKIET_R27_SCHEDULE","KROKIET_R28_WORKER_PROFILE","KROKIET_R29_IDENTITY_SHADOW",
                "KROKIET_R30_TRAVERSAL_SHADOW","KROKIET_R31_NATIVE_TRAVERSAL","KROKIET_R32_FRESHNESS_SHADOW",
                "KROKIET_V26Q_FAST_ROOT","KROKIET_V26U_LARGE_DIR_LIST","KROKIET_V26Q_VALIDATE_ROOT"]
                .iter().any(|key|std::env::var_os(key).is_some());
            let scope=choice(verified&&roots&&single,request.as_os_str()==OsStr::new("directory"),conflict);
            let plan=if scope=="verified"{Self::build(groups,Path::new(r"W:\Incoming"))}else{None};
            let scope=if scope=="verified"&&plan.is_none(){"capacity_or_input"}else{scope};
            log::info!("NAS_DIAG_R33 plan scope={} candidates={} dirs={} singletons={} workers={} (fresh_stage; no_paths)",
                scope,plan.as_ref().map_or(0,|p|p.candidates),plan.as_ref().map_or(0,|p|p.dirs),
                plan.as_ref().map_or(0,|p|p.singles),workers);
            plan
        }
        pub(crate) fn task_count(&self)->usize{self.tasks.len()}
        pub(crate) fn run<F:Fn()+Sync>(&self,pool:&rayon::ThreadPool,stop:&AtomicBool,progress:F)->Option<Ready> {
            if stop.load(Ordering::Relaxed){return None;}
            let started=Instant::now();
            let results:Option<Vec<Finished>>=pool.install(||self.tasks.par_iter().with_max_len(1).map(|task|{
                if stop.load(Ordering::Relaxed){return None;}
                let start=Instant::now();
                let done=match task {
                    Work::Directory(path,_)=>{
                        let result=v26l_directory_ids::enumerate(path);
                        Finished::Directory(path.clone(),result,ns(start))
                    },
                    Work::Singleton(path)=>{
                        // Exactly the ordinary direct identity API. Unknown IDs
                        // remain unknown, never treated as matching identities.
                        let result=v26i_windows_file_identity(path).ok().flatten();
                        Finished::Singleton(path.clone(),result,ns(start))
                    },
                };
                progress();Some(done)
            }).collect());
            let results=results?;
            if stop.load(Ordering::Relaxed){return None;}
            let mut ready=Ready{dirs:HashMap::with_capacity(self.dirs),singles:HashMap::with_capacity(self.singles),
                stats:Stats::default(),candidates:self.candidates,planned_dirs:self.dirs,planned_singles:self.singles,plan_ns:self.plan_ns};
            for item in results {
                match item {
                    Finished::Directory(path,result,elapsed)=>{
                        ready.stats.dirs+=1;ready.stats.dir_errors+=u64::from(result.is_err());
                        ready.stats.dir_ns=ready.stats.dir_ns.saturating_add(elapsed);
                        ready.stats.dir_max_ns=ready.stats.dir_max_ns.max(elapsed);
                        ready.dirs.insert(path,result);
                    },
                    Finished::Singleton(path,result,elapsed)=>{
                        ready.stats.singles+=1;ready.stats.single_errors+=u64::from(result.is_none());
                        ready.stats.single_ns=ready.stats.single_ns.saturating_add(elapsed);
                        ready.singles.insert(path,(result,elapsed));
                    }
                }
            }
            if stop.load(Ordering::Relaxed){return None;}
            ready.stats.wall_ns=ns(started);
            Some(ready)
        }
    }
    impl Ready {
        // Outer None: not scheduled (ordinary lazy path). Some(None): fresh
        // directory result failed or filename absent; ordinary direct fallback.
        pub(super) fn directory_identity(&self,path:&Path)->Option<Option<Identity>> {
            let found=self.dirs.get(path.parent()?)?;
            Some(found.as_ref().ok().and_then(|(volume,ids)|path.file_name()
                .and_then(|name|ids.get(name)).copied().map(|id|(*volume,id))))
        }
        pub(super) fn singleton_identity(&self,path:&Path)->Option<(Option<Identity>,u64)> {
            self.singles.get(path).copied()
        }
        pub(crate) fn report(&self,dir_uses:u64,single_uses:u64,queries:u64,fallbacks:u64) {
            let s=&self.stats;
            log::info!("NAS_DIAG_R33 evidence candidates={} planned_dirs={} planned_singletons={} dir_queries={} dir_errors={} singleton_queries={} singleton_errors={} dir_uses={} singleton_uses={} lazy_dir_queries={} extra_direct_calls={} plan_ns={} prefetch_wall_ns={} dir_ns={} singleton_ns={} (fresh_stage; no_paths)",
                self.candidates,self.planned_dirs,self.planned_singles,s.dirs,s.dir_errors,s.singles,s.single_errors,
                dir_uses,single_uses,queries.saturating_sub(s.dirs),fallbacks.saturating_sub(single_uses),
                self.plan_ns,s.wall_ns,s.dir_ns,s.single_ns);
        }
    }

    #[cfg(test)]
    mod r33_schedule_tests {
        use super::*;
        use std::fs;
        use std::sync::atomic::AtomicUsize;
        fn entry(path:PathBuf,size:u64)->FileEntry{FileEntry{path,size,modified_date:1}}
        fn pool()->rayon::ThreadPool{rayon::ThreadPoolBuilder::new().num_threads(2).build().unwrap()}
        #[test]
        fn r33_plan_unique_directories_and_scope() {
            let root=Path::new(r"W:\Incoming");
            let groups=vec![(4,vec![entry(root.join("a/one"),4),entry(root.join("b/single"),4)]),
                (5,vec![entry(root.join("a/two"),5),entry(root.join("c/single"),5)]),
                (7,vec![entry(root.join("unused"),7)])];
            let p=Plan::build(&groups,root).unwrap();assert_eq!((p.candidates,p.dirs,p.singles,p.task_count()),(4,1,2,3));
            assert_eq!(p.tasks[0],Work::Directory(root.join("a"),2));
            assert_eq!(choice(false,true,false),"scope");assert_eq!(choice(true,false,false),"invalid");
            assert_eq!(choice(true,true,true),"conflict");assert_eq!(choice(true,true,false),"verified");
            let bad=vec![(4,vec![entry(root.join("a/one"),4),entry(PathBuf::from(r"W:\Incoming2\outside"),4)])];
            assert!(Plan::build(&bad,root).is_none());
            let escaped=vec![(4,vec![entry(root.join("a/one"),4),entry(root.join("a/../../outside"),4)])];
            assert!(Plan::build(&escaped,root).is_none());
            // The established Windows scope matcher accepts case variants.
            // Keep the original candidate paths (no canonicalization or rewrite).
            let case_root=Path::new(r"w:\incoming");
            let case_groups=vec![(4,vec![entry(case_root.join("a/one"),4),entry(case_root.join("a/two"),4)])];
            let case_plan=Plan::build(&case_groups,root).unwrap();
            assert_eq!(case_plan.tasks[0],Work::Directory(case_root.join("a"),2));
            let dup=vec![(4,vec![entry(root.join("a/one"),4),entry(root.join("a/one"),4)])];
            assert!(Plan::build(&dup,root).is_none());
        }
        fn identity_cases(root:&Path,live:bool) {
            for name in ["a","b","single"] {fs::create_dir(root.join(name)).unwrap();}
            let a=root.join("a/one");let alias=root.join("b/link");let copy=root.join("a/copy");
            let b=root.join("b/other");let single=root.join("single/one");
            fs::write(&a,b"same").unwrap();fs::hard_link(&a,&alias).unwrap();fs::write(&copy,b"same").unwrap();
            fs::write(&b,b"same").unwrap();fs::write(&single,b"same").unwrap();
            let missing=root.join("a/gone");let missing_dir=root.join("gone");let missing_single=root.join("missing/one");
            let files=[a.clone(),alias.clone(),copy.clone(),b.clone(),single.clone(),missing.clone(),
                missing_dir.join("x"),missing_dir.join("y"),missing_single.clone()];
            let groups=vec![(4,files.iter().cloned().map(|p|entry(p,4)).collect())];
            let plan=Plan::build(&groups,root).unwrap();assert_eq!((plan.dirs,plan.singles),(3,2));
            let stop=AtomicBool::new(false);let progress=AtomicUsize::new(0);
            let ready=plan.run(&pool(),&stop,||{progress.fetch_add(1,Ordering::Relaxed);}).unwrap();
            assert_eq!(progress.load(Ordering::Relaxed),5);
            assert_eq!((ready.stats.dirs,ready.stats.dir_errors,ready.stats.singles,ready.stats.single_errors),(3,1,2,1));
            let id=|path:&Path|ready.directory_identity(path).unwrap().unwrap();
            assert_eq!(id(&a),id(&alias));assert_ne!(id(&a),id(&copy));assert_ne!(id(&a),id(&b));
            for path in [&a,&alias,&copy,&b]{assert_eq!(Some(id(path)),v26i_windows_file_identity(path).unwrap());}
            assert_eq!(ready.directory_identity(&missing),Some(None));
            assert_eq!(ready.directory_identity(&missing_dir.join("x")),Some(None));
            assert_eq!(ready.directory_identity(&single),None);
            assert_eq!(ready.singleton_identity(&single).unwrap().0,v26i_windows_file_identity(&single).unwrap());
            assert_eq!(ready.singleton_identity(&missing_single).unwrap().0,None);
            if live {
                // Exercise precisely the original reduction and fallback path
                // against the new prepared results on the verified SMB fixture.
                let baseline=super::super::V26MDirectoryCache::v26w_from_groups(&groups,false);
                let (ordinary,ordinary_probe)=super::super::filter_hard_links_profiled(files.iter().cloned().map(|p|entry(p,4)).collect(),&baseline);
                let mut scheduled=super::super::V26MDirectoryCache::v26w_from_groups(&groups,false);
                scheduled.r33_ready=Some(plan.run(&pool(),&stop,||{}).unwrap());
                let (candidate,candidate_probe)=super::super::filter_hard_links_profiled(files.iter().cloned().map(|p|entry(p,4)).collect(),&scheduled);
                let paths=|v:Vec<FileEntry>|v.into_iter().map(|e|e.path).collect::<Vec<_>>();
                let ordinary=paths(ordinary);let candidate=paths(candidate);
                assert_eq!(ordinary,candidate);assert_eq!(candidate.len(),8);
                assert_eq!(ordinary_probe.direct_attempts,candidate_probe.direct_attempts);
                assert_eq!(ordinary_probe.v26l_file_fallbacks,candidate_probe.v26l_file_fallbacks);
                assert_eq!(ordinary_probe.direct_unusable,candidate_probe.direct_unusable);
                assert_eq!(ordinary_probe.same_id_skipped,candidate_probe.same_id_skipped);
                assert_eq!(candidate_probe.direct_unusable,4);assert_eq!(candidate_probe.same_id_skipped,1);
                assert_eq!(candidate_probe.v26l_file_fallbacks,5);
                assert_eq!(candidate_probe.r33_directory_uses,7);assert_eq!(candidate_probe.r33_singleton_uses,2);
                println!("R33_OWNED_SMB_PARITY candidates=9 survivors=8 dirs=3 singletons=2 unknowns=4");
            }
            // A new scan must make a fresh query even for same-name replacement.
            let old=id(&copy);fs::rename(&copy,root.join("parked")).unwrap();fs::write(&copy,b"same").unwrap();
            let next=plan.run(&pool(),&stop,||{}).unwrap();
            assert_ne!(next.directory_identity(&copy).unwrap().unwrap(),old);
            assert_eq!(next.directory_identity(&copy).unwrap(),v26i_windows_file_identity(&copy).unwrap());
            for path in [&a,&alias,&copy,&b,&single]{fs::remove_file(path).unwrap();}
            fs::remove_file(root.join("parked")).unwrap();
            for name in ["a","b","single"]{fs::remove_dir(root.join(name)).unwrap();}
        }
        #[test]
        fn r33_real_fresh_identity_and_fallback(){
            let temp=tempfile::tempdir().unwrap();identity_cases(temp.path(),false);
        }
        #[test]
        fn r33_owned_smb_schedule(){
            let Some(nonce)=std::env::var_os("KROKIET_R33_FIXTURE_NONCE")else{println!("R33_OWNED_SMB_SKIP");return;};
            let nonce=nonce.to_str().expect("ASCII nonce");
            assert!(nonce.len()==32&&nonce.bytes().all(|x|x.is_ascii_hexdigit()));
            let token=std::env::var("KROKIET_R33_FIXTURE_TOKEN").expect("ownership token");
            assert!(token.len()==32&&token.bytes().all(|x|x.is_ascii_hexdigit()));
            for key in ["KROKIET_V26K_DIRECT_FALLBACK_ROOT","KROKIET_V26L_DIRECTORY_ID_ROOT"]{
                assert_eq!(std::env::var_os(key).as_deref(),Some(OsStr::new(r"W:\Incoming")));
            }
            assert_eq!(std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref(),Some(OsStr::new("1")));
            let parent=PathBuf::from(r"W:\Incoming").join(format!("Krokiet_R22_Test_{nonce}"));
            use std::os::windows::fs::MetadataExt;
            for dir in [Path::new(r"W:\"),Path::new(r"W:\Incoming"),parent.as_path()] {
                let m=fs::symlink_metadata(dir).unwrap();assert!(m.is_dir()&&m.file_attributes()&0x400==0);
            }
            let marker=parent.join(".krokiet-r22-owned");
            let m=fs::symlink_metadata(&marker).unwrap();assert!(m.is_file()&&m.file_attributes()&0x400==0);
            assert_eq!(fs::read_to_string(marker).unwrap(),token);
            let root=parent.join("r33-schedule");fs::create_dir(&root).unwrap();
            identity_cases(&root,true);fs::remove_dir(&root).unwrap();
            println!("R33_OWNED_SMB_CLEANUP_PASS");
        }
        #[test]
        fn r33_cancellation_discards_partial_work() {
            let temp=tempfile::tempdir().unwrap();let root=temp.path();fs::create_dir(root.join("a")).unwrap();fs::create_dir(root.join("b")).unwrap();
            let a=root.join("a/file");let b=root.join("b/file");fs::write(&a,b"x").unwrap();fs::write(&b,b"x").unwrap();
            let plan=Plan::build(&[(1,vec![entry(a,1),entry(b,1)])],root).unwrap();
            let stop=AtomicBool::new(true);assert!(plan.run(&pool(),&stop,||panic!("cancelled task started")).is_none());
            stop.store(false,Ordering::Relaxed);
            assert!(plan.run(&pool(),&stop,||stop.store(true,Ordering::Relaxed)).is_none());
        }
    }
}
