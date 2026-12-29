// R34: scan-local SMB query measurements and bounded buffer candidates.
// Only the fresh hardlink identity stage uses these opt-in profiles.
#[cfg(windows)]
pub(crate) mod r34 {
    use super::{v26l_directory_ids,v26i_windows_file_identity,r26_windows_file_identity};
    use std::collections::HashMap;
    use std::ffi::{OsStr,OsString};
    use std::path::Path;
    use std::sync::atomic::{AtomicU64,Ordering::Relaxed};
    use std::time::Instant;

    type Identity=(u32,u64);
    type DirectoryResult=Result<(u32,HashMap<OsString,u64>),()>;

    pub(super) fn elapsed_ns(start:Instant)->u64 {
        start.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64
    }

    #[derive(Debug,Default)]
    pub(super) struct QueryStats {
        pub open_calls:u64,pub info_calls:u64,pub batch_calls:u64,pub batches:u64,
        pub end_calls:u64,pub entries:u64,pub open_ns:u64,pub info_ns:u64,
        pub batch_ns:u64,pub max_batch_ns:u64,
    }
    #[derive(Debug,Default)]
    struct Counters {
        open_calls:AtomicU64,info_calls:AtomicU64,batch_calls:AtomicU64,batches:AtomicU64,
        end_calls:AtomicU64,entries:AtomicU64,open_ns:AtomicU64,info_ns:AtomicU64,
        batch_ns:AtomicU64,max_batch_ns:AtomicU64,multi_batch:AtomicU64,max_batches:AtomicU64,
    }
    impl Counters {
        fn add(&self,s:&QueryStats) {
            self.open_calls.fetch_add(s.open_calls,Relaxed);
            self.info_calls.fetch_add(s.info_calls,Relaxed);
            self.batch_calls.fetch_add(s.batch_calls,Relaxed);
            self.batches.fetch_add(s.batches,Relaxed);
            self.end_calls.fetch_add(s.end_calls,Relaxed);
            self.entries.fetch_add(s.entries,Relaxed);
            self.open_ns.fetch_add(s.open_ns,Relaxed);
            self.info_ns.fetch_add(s.info_ns,Relaxed);
            self.batch_ns.fetch_add(s.batch_ns,Relaxed);
            self.max_batch_ns.fetch_max(s.max_batch_ns,Relaxed);
            self.multi_batch.fetch_add(u64::from(s.batches>1),Relaxed);
            self.max_batches.fetch_max(s.batches,Relaxed);
        }
    }
    #[derive(Debug,Clone,Copy,PartialEq,Eq)]
    enum Profile {Baseline,B128,B256,Attrs}
    impl Profile {
        fn parse(raw:&OsStr)->Option<Self> {
            match raw.to_str()? {"baseline"=>Some(Self::Baseline),"b128"=>Some(Self::B128),
                "b256"=>Some(Self::B256),"attrs"=>Some(Self::Attrs),_=>None}
        }
        fn name(self)->&'static str {
            match self {Self::Baseline=>"baseline",Self::B128=>"b128",Self::B256=>"b256",Self::Attrs=>"attrs"}
        }
        fn buffer(self)->usize {
            match self {Self::B128=>131072,Self::B256=>262144,_=>65536}
        }
    }
    fn scope(verified:bool,profile:Option<Profile>,conflict:bool)->&'static str {
        if !verified {"scope"}else if profile.is_none() {"invalid"}else if conflict {"conflict"}else{"verified"}
    }
    #[derive(Debug)]
    pub(crate) struct Probe {
        profile:Profile,
        counts:Counters, retries:Counters,
        dirs:AtomicU64,dir_errors:AtomicU64,retry_count:AtomicU64,dir_ns:AtomicU64,dir_max_ns:AtomicU64,
        singletons:AtomicU64,single_unknown:AtomicU64,legacy_ns:AtomicU64,legacy_max_ns:AtomicU64,
        attr_calls:AtomicU64,attr_ns:AtomicU64,attr_max_ns:AtomicU64,attr_matches:AtomicU64,
        attr_mismatches:AtomicU64,attr_unknown:AtomicU64,attr_first:AtomicU64,
    }
    impl Probe {
        fn new(profile:Profile)->Self {
            Self{profile,counts:Default::default(),retries:Default::default(),
                dirs:AtomicU64::new(0),dir_errors:AtomicU64::new(0),retry_count:AtomicU64::new(0),dir_ns:AtomicU64::new(0),dir_max_ns:AtomicU64::new(0),
                singletons:AtomicU64::new(0),single_unknown:AtomicU64::new(0),legacy_ns:AtomicU64::new(0),legacy_max_ns:AtomicU64::new(0),
                attr_calls:AtomicU64::new(0),attr_ns:AtomicU64::new(0),attr_max_ns:AtomicU64::new(0),attr_matches:AtomicU64::new(0),
                attr_mismatches:AtomicU64::new(0),attr_unknown:AtomicU64::new(0),attr_first:AtomicU64::new(0)}
        }
        pub(crate) fn select(verified:bool,workers:usize)->Option<Self> {
            let raw=std::env::var_os("KROKIET_R34_QUERY_PROFILE")?;
            let profile=Profile::parse(&raw);
            let roots=["KROKIET_V26K_DIRECT_FALLBACK_ROOT","KROKIET_V26L_DIRECTORY_ID_ROOT"].iter()
                .all(|k|std::env::var_os(k).as_deref()==Some(OsStr::new(r"W:\Incoming")));
            let singleton=std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref()==Some(OsStr::new("1"));
            let conflict=workers!=2||["KROKIET_R25_WORKER_PROFILE","KROKIET_R26_IDENTITY_PROFILE",
                "KROKIET_R27_SCHEDULE","KROKIET_R28_WORKER_PROFILE","KROKIET_R29_IDENTITY_SHADOW",
                "KROKIET_R30_TRAVERSAL_SHADOW","KROKIET_R31_NATIVE_TRAVERSAL","KROKIET_R32_FRESHNESS_SHADOW",
                "KROKIET_R33_HARDLINK_SCHEDULE","KROKIET_V26Q_FAST_ROOT","KROKIET_V26U_LARGE_DIR_LIST",
                "KROKIET_V26Q_VALIDATE_ROOT"].iter().any(|k|std::env::var_os(k).is_some());
            let decision=scope(verified&&roots&&singleton,profile,conflict);
            log::info!("NAS_DIAG_R34 plan profile={} scope={} buffer_bytes={} workers={} (fresh_stage; no_paths)",
                profile.map_or("invalid",Profile::name),decision,
                if decision=="verified"{profile.unwrap().buffer()}else{0},workers);
            if decision=="verified"{profile.map(Self::new)}else{None}
        }
        // A failed or malformed enlarged query never supplies partial IDs.
        // Retry on a new handle with precisely the existing 64 KiB method.
        fn directory_using<F>(&self,mut query:F)->DirectoryResult
        where F:FnMut(usize,&mut QueryStats)->DirectoryResult {
            let start=Instant::now();
            self.dirs.fetch_add(1,Relaxed);
            let mut primary=QueryStats::default();
            let mut result=query(self.profile.buffer(),&mut primary);
            self.counts.add(&primary);
            if result.is_err()&&self.profile.buffer()!=65536 {
                self.retry_count.fetch_add(1,Relaxed);
                let mut retry=QueryStats::default();
                result=query(65536,&mut retry);
                self.retries.add(&retry);
            }
            if result.is_err(){self.dir_errors.fetch_add(1,Relaxed);}
            let ns=elapsed_ns(start);
            self.dir_ns.fetch_add(ns,Relaxed);self.dir_max_ns.fetch_max(ns,Relaxed);
            result
        }
        pub(super) fn directory(&self,path:&Path)->DirectoryResult {
            self.directory_using(|bytes,stats|v26l_directory_ids::enumerate_measured(path,bytes,stats))
        }
        fn legacy(&self,path:&Path)->std::io::Result<Option<Identity>> {
            let start=Instant::now();let id=v26i_windows_file_identity(path);
            let ns=elapsed_ns(start);self.legacy_ns.fetch_add(ns,Relaxed);self.legacy_max_ns.fetch_max(ns,Relaxed);id
        }
        fn attributes(&self,path:&Path)->std::io::Result<Option<Identity>> {
            let start=Instant::now();let id=r26_windows_file_identity(path);
            let ns=elapsed_ns(start);self.attr_calls.fetch_add(1,Relaxed);self.attr_ns.fetch_add(ns,Relaxed);
            self.attr_max_ns.fetch_max(ns,Relaxed);id
        }
        fn classify(reference:&std::io::Result<Option<Identity>>,shadow:&std::io::Result<Option<Identity>>)->u8 {
            match (reference.as_ref().ok().and_then(|v|*v),shadow.as_ref().ok().and_then(|v|*v)) {
                (Some(a),Some(b)) if a==b=>1,(None,None)=>2,_=>0,
            }
        }
        pub(super) fn singleton(&self,path:&Path)->std::io::Result<Option<Identity>> {
            let index=self.singletons.fetch_add(1,Relaxed);
            let reference=if self.profile==Profile::Attrs {
                // Alternate order across calls to reduce warming preference.
                // Never substitute metadata-only IDs: they can succeed even
                // when ordinary read access is denied.
                let (reference,shadow)=if index%2==0 {
                    let a=self.legacy(path);let b=self.attributes(path);(a,b)
                }else {
                    self.attr_first.fetch_add(1,Relaxed);
                    let b=self.attributes(path);let a=self.legacy(path);(a,b)
                };
                match Self::classify(&reference,&shadow) {
                    1=>{self.attr_matches.fetch_add(1,Relaxed);},
                    2=>{self.attr_unknown.fetch_add(1,Relaxed);},
                    _=>{self.attr_mismatches.fetch_add(1,Relaxed);},
                }
                reference
            }else{self.legacy(path)};
            if !matches!(&reference,Ok(Some(_))){self.single_unknown.fetch_add(1,Relaxed);}
            reference
        }
        pub(crate) fn report(&self) {
            let p=&self.counts;let r=&self.retries;
            log::info!("NAS_DIAG_R34 directory dirs={} errors={} retries={} open_calls={} info_calls={} batch_calls={} batches={} end_calls={} entries={} multi_batch={} max_batches={} open_ns={} info_ns={} batch_ns={} max_batch_ns={} dir_ns={} dir_max_ns={} retry_open_calls={} retry_info_calls={} retry_batch_calls={} retry_batches={} retry_end_calls={} retry_entries={} retry_open_ns={} retry_info_ns={} retry_batch_ns={} (fresh_stage; no_paths)",
                self.dirs.load(Relaxed),self.dir_errors.load(Relaxed),self.retry_count.load(Relaxed),
                p.open_calls.load(Relaxed),p.info_calls.load(Relaxed),p.batch_calls.load(Relaxed),p.batches.load(Relaxed),p.end_calls.load(Relaxed),
                p.entries.load(Relaxed),p.multi_batch.load(Relaxed),p.max_batches.load(Relaxed),p.open_ns.load(Relaxed),p.info_ns.load(Relaxed),
                p.batch_ns.load(Relaxed),p.max_batch_ns.load(Relaxed),self.dir_ns.load(Relaxed),self.dir_max_ns.load(Relaxed),
                r.open_calls.load(Relaxed),r.info_calls.load(Relaxed),r.batch_calls.load(Relaxed),r.batches.load(Relaxed),
                r.end_calls.load(Relaxed),r.entries.load(Relaxed),r.open_ns.load(Relaxed),r.info_ns.load(Relaxed),r.batch_ns.load(Relaxed));
            log::info!("NAS_DIAG_R34 singleton files={} unknown={} legacy_ns={} legacy_max_ns={} attr_calls={} attr_ns={} attr_max_ns={} attr_matches={} attr_mismatches={} attr_unknown={} attr_first={} (shadow_only; no_paths)",
                self.singletons.load(Relaxed),self.single_unknown.load(Relaxed),self.legacy_ns.load(Relaxed),self.legacy_max_ns.load(Relaxed),
                self.attr_calls.load(Relaxed),self.attr_ns.load(Relaxed),self.attr_max_ns.load(Relaxed),self.attr_matches.load(Relaxed),
                self.attr_mismatches.load(Relaxed),self.attr_unknown.load(Relaxed),self.attr_first.load(Relaxed));
        }
    }

    #[cfg(test)]
    mod r34_query_tests {
        use super::*;
        use std::fs;
        use std::path::PathBuf;
        #[test]
        fn r34_profiles_and_fallback() {
            assert_eq!(scope(false,Some(Profile::B128),true),"scope");
            assert_eq!(scope(true,None,false),"invalid");
            assert_eq!(scope(true,Some(Profile::B256),true),"conflict");
            assert_eq!(scope(true,Some(Profile::Baseline),false),"verified");
            for (name,size) in [("baseline",65536),("b128",131072),("b256",262144),("attrs",65536)] {
                assert_eq!(Profile::parse(OsStr::new(name)).unwrap().buffer(),size);
            }
            assert!(Profile::parse(OsStr::new("1024k")).is_none());
            let probe=Probe::new(Profile::B128);
            let mut calls=Vec::new();
            let result=probe.directory_using(|bytes,stats| {
                calls.push(bytes);stats.open_calls=1;
                if bytes==131072{Err(())}else{Ok((7,HashMap::from([(OsString::from("one"),42)])))}
            }).unwrap();
            assert_eq!(calls,vec![131072,65536]);assert_eq!(result.1[OsStr::new("one")],42);
            assert_eq!(probe.retry_count.load(Relaxed),1);assert_eq!(probe.dir_errors.load(Relaxed),0);
            let bad=Probe::new(Profile::B256);
            assert!(bad.directory_using(|_,_|Err(())).is_err());
            assert_eq!(bad.retry_count.load(Relaxed),1);assert_eq!(bad.dir_errors.load(Relaxed),1);
            assert_eq!(Probe::classify(&Ok(None),&Ok(Some((1,2)))),0);
            assert_eq!(Probe::classify(&Ok(Some((1,2))),&Ok(Some((1,3)))),0);
            assert_eq!(Probe::classify(&Ok(None),&Ok(None)),2);
            assert_eq!(Probe::classify(&Ok(Some((1,2))),&Ok(Some((1,2)))),1);
        }
        // 420 long names exceed 128 KiB of FILE_ID_BOTH_DIR_INFO records.
        // Compare every map member, not merely the count. Same file IDs can
        // appear under different names (hardlinks); both names must survive.
        fn fixture(root:&Path,live:bool) {
            let big=root.join("big");fs::create_dir(&big).unwrap();
            let mut paths=Vec::new();
            for i in 0..420{
                let path=big.join(format!("{i:04}-{}.dat","x".repeat(140)));
                fs::write(&path,b"same").unwrap();paths.push(path);
            }
            let alias=big.join("linked.dat");fs::hard_link(&paths[0],&alias).unwrap();
            let mut baseline=QueryStats::default();
            let reference=v26l_directory_ids::enumerate_measured(&big,65536,&mut baseline).unwrap();
            assert_eq!(reference.1.len(),421);assert!(baseline.batches>1);
            let ordinary=v26l_directory_ids::enumerate(&big).unwrap();assert_eq!(reference,ordinary);
            let mut outcomes=Vec::new();
            for profile in [Profile::B128,Profile::B256] {
                let probe=Probe::new(profile);
                assert_eq!(probe.directory(&big).unwrap(),reference);
                assert_eq!(probe.dirs.load(Relaxed),1);assert_eq!(probe.dir_errors.load(Relaxed),0);
                // Unsupported buffers are explicitly recorded and retried.
                let used_retry=probe.retry_count.load(Relaxed);
                assert!(used_retry<=1);
                outcomes.push((probe.counts.batches.load(Relaxed),used_retry));
            }
            let attrs=Probe::new(Profile::Attrs);
            let first=attrs.singleton(&paths[0]).unwrap().unwrap();
            assert_eq!(attrs.singleton(&alias).unwrap(),Some(first));
            assert_ne!(attrs.singleton(&paths[1]).unwrap(),Some(first));
            assert!(attrs.singleton(&big.join("missing")).ok().flatten().is_none());
            assert_eq!(attrs.attr_calls.load(Relaxed),4);
            assert_eq!(attrs.attr_matches.load(Relaxed),3);assert_eq!(attrs.attr_unknown.load(Relaxed),1);
            assert_eq!(attrs.attr_mismatches.load(Relaxed),0);assert_eq!(attrs.attr_first.load(Relaxed),2);
            // Fresh identity after same-name replacement while old inode still exists.
            let parked=big.join("parked.dat");let old=reference.1[paths[1].file_name().unwrap()];
            fs::rename(&paths[1],&parked).unwrap();fs::write(&paths[1],b"same").unwrap();
            let fresh=Probe::new(Profile::B128).directory(&big).unwrap();
            assert_ne!(fresh.1[paths[1].file_name().unwrap()],old);
            assert_eq!(fresh,v26l_directory_ids::enumerate(&big).unwrap());
            for path in paths {fs::remove_file(path).unwrap();}
            fs::remove_file(alias).unwrap();fs::remove_file(parked).unwrap();fs::remove_dir(big).unwrap();
            if live{println!("R34_OWNED_SMB_PARITY entries=421 baseline_batches={} b128_batches={} b128_retries={} b256_batches={} b256_retries={} attr_matches=3 attr_unknown=1",baseline.batches,outcomes[0].0,outcomes[0].1,outcomes[1].0,outcomes[1].1);}
        }
        #[test]
        fn r34_real_local_query_parity(){
            let temp=tempfile::tempdir().unwrap();fixture(temp.path(),false);
        }
        #[test]
        fn r34_owned_smb_query_parity(){
            let Some(nonce)=std::env::var_os("KROKIET_R34_FIXTURE_NONCE")else{println!("R34_OWNED_SMB_SKIP");return;};
            let nonce=nonce.to_str().expect("ASCII nonce");
            assert!(nonce.len()==32&&nonce.bytes().all(|x|x.is_ascii_hexdigit()));
            let token=std::env::var("KROKIET_R34_FIXTURE_TOKEN").expect("ownership token");
            assert!(token.len()==32&&token.bytes().all(|x|x.is_ascii_hexdigit()));
            let parent=PathBuf::from(r"W:\Incoming").join(format!("Krokiet_R22_Test_{nonce}"));
            use std::os::windows::fs::MetadataExt;
            for dir in [Path::new(r"W:\"),Path::new(r"W:\Incoming"),parent.as_path()]{
                let m=fs::symlink_metadata(dir).unwrap();assert!(m.is_dir()&&m.file_attributes()&0x400==0);
            }
            let marker=parent.join(".krokiet-r22-owned");
            let m=fs::symlink_metadata(&marker).unwrap();assert!(m.is_file()&&m.file_attributes()&0x400==0);
            assert_eq!(fs::read_to_string(marker).unwrap(),token);
            let root=parent.join("r34-query");fs::create_dir(&root).unwrap();
            fixture(&root,true);fs::remove_dir(&root).unwrap();
            println!("R34_OWNED_SMB_CLEANUP_PASS");
        }
    }
}
