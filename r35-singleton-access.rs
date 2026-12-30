// R35: test a singleton lookup with exactly FILE_GENERIC_READ rights.
// Narrower data/attribute masks are advisory only, never used for suppression.
#[cfg(windows)]
pub(crate) mod r35 {
    use super::{v26i_windows_file_identity,v26i_windows_handle_identity};
    use std::{ffi::OsStr,path::Path,sync::atomic::{AtomicU64,Ordering::Relaxed},time::Instant};
    use std::os::windows::fs::OpenOptionsExt;
    type Id=(u32,u64);
    type ResultId=std::io::Result<Option<Id>>;
    const EXACT:u32=0x0012_0089; // READ_CONTROL|SYNCHRONIZE|READ_DATA|READ_EA|READ_ATTRIBUTES
    const NARROW:u32=0x0010_0081; // advisory only, omits READ_CONTROL and READ_EA
    const ATTR:u32=0x80; // advisory only
    fn usable(id:&ResultId)->Option<Id>{id.as_ref().ok().and_then(|v|*v)}
    fn strict_open(path:&Path,mask:u32)->ResultId {
        let file=std::fs::OpenOptions::new().read(true).access_mode(mask)
            .share_mode(7).custom_flags(0x00200000).open(path)?;
        // A reparse point, directory or unusable file ID is not authoritative.
        v26i_windows_handle_identity(&file,true)
    }
    fn ns(start:Instant)->u64{start.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64}
    #[derive(Debug,Clone,Copy,PartialEq,Eq)]
    enum Profile{Baseline,Exact,Audit}
    impl Profile{
        fn parse(s:&OsStr)->Option<Self>{match s.to_str()?{"baseline"=>Some(Self::Baseline),"exact"=>Some(Self::Exact),"audit"=>Some(Self::Audit),_=>None}}
        fn name(self)->&'static str{match self{Self::Baseline=>"baseline",Self::Exact=>"exact",Self::Audit=>"audit"}}
    }
    fn scope(verified:bool,profile:Option<Profile>,conflict:bool)->&'static str{
        if !verified{"scope"}else if profile.is_none(){"invalid"}else if conflict{"conflict"}else{"verified"}
    }
    #[derive(Debug,Default)]
    struct Timing{calls:AtomicU64,total:AtomicU64,max:AtomicU64}
    impl Timing{
        fn measure<F:FnOnce()->ResultId>(&self,f:F)->ResultId{
            let start=Instant::now();let r=f();let n=ns(start);
            self.calls.fetch_add(1,Relaxed);self.total.fetch_add(n,Relaxed);self.max.fetch_max(n,Relaxed);r
        }
    }
    #[derive(Debug,Default)]
    struct Comparison{matches:AtomicU64,mismatch:AtomicU64,both_unknown:AtomicU64,ref_unknown_candidate_known:AtomicU64}
    impl Comparison{
        fn compare(&self,reference:&ResultId,candidate:&ResultId){
            match (usable(reference),usable(candidate)){
                (Some(a),Some(b)) if a==b=>{self.matches.fetch_add(1,Relaxed);}
                (None,None)=>{self.both_unknown.fetch_add(1,Relaxed);}
                (None,Some(_))=>{self.ref_unknown_candidate_known.fetch_add(1,Relaxed);}
                _=>{self.mismatch.fetch_add(1,Relaxed);}
            }
        }
    }
    #[derive(Debug)]
    pub(crate) struct Probe{
        profile:Profile,files:AtomicU64,unknown:AtomicU64,exact_used:AtomicU64,fallback:AtomicU64,exact_first:AtomicU64,
        legacy:Timing,exact:Timing,narrow:Timing,attrs:Timing,
        exact_cmp:Comparison,narrow_cmp:Comparison,attr_cmp:Comparison,
    }
    impl Probe{
        fn new(profile:Profile)->Self{
            Self{profile,files:AtomicU64::new(0),unknown:AtomicU64::new(0),exact_used:AtomicU64::new(0),fallback:AtomicU64::new(0),exact_first:AtomicU64::new(0),
                legacy:Default::default(),exact:Default::default(),narrow:Default::default(),attrs:Default::default(),
                exact_cmp:Default::default(),narrow_cmp:Default::default(),attr_cmp:Default::default()}
        }
        pub(crate) fn select(verified:bool,workers:usize)->Option<Self>{
            let raw=std::env::var_os("KROKIET_R35_SINGLETON_PROFILE")?;
            let profile=Profile::parse(&raw);
            let roots=["KROKIET_V26K_DIRECT_FALLBACK_ROOT","KROKIET_V26L_DIRECTORY_ID_ROOT"].iter()
                .all(|k|std::env::var_os(k).as_deref()==Some(OsStr::new(r"W:\Incoming")));
            let singleton=std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref()==Some(OsStr::new("1"));
            let conflict=workers!=2||["KROKIET_R25_WORKER_PROFILE","KROKIET_R26_IDENTITY_PROFILE","KROKIET_R27_SCHEDULE",
                "KROKIET_R28_WORKER_PROFILE","KROKIET_R29_IDENTITY_SHADOW","KROKIET_R30_TRAVERSAL_SHADOW",
                "KROKIET_R31_NATIVE_TRAVERSAL","KROKIET_R32_FRESHNESS_SHADOW","KROKIET_R33_HARDLINK_SCHEDULE",
                "KROKIET_R34_QUERY_PROFILE","KROKIET_V26Q_FAST_ROOT","KROKIET_V26U_LARGE_DIR_LIST","KROKIET_V26Q_VALIDATE_ROOT"]
                .iter().any(|k|std::env::var_os(k).is_some());
            let decision=scope(verified&&roots&&singleton,profile,conflict);
            log::info!("NAS_DIAG_R35 plan profile={} scope={} workers={} exact_mask=0x00120089 reduced_authority=false (fresh_singleton; no_paths)",profile.map_or("invalid",Profile::name),decision,workers);
            if decision=="verified"{profile.map(Self::new)}else{None}
        }
        fn legacy(&self,path:&Path)->ResultId{self.legacy.measure(||v26i_windows_file_identity(path))}
        fn exact(&self,path:&Path)->ResultId{self.exact.measure(||strict_open(path,EXACT))}
        pub(super) fn singleton(&self,path:&Path)->ResultId{
            let i=self.files.fetch_add(1,Relaxed);
            let r=match self.profile{
                Profile::Baseline=>self.legacy(path),
                Profile::Exact=>{
                    let a=self.exact(path);
                    if usable(&a).is_some(){self.exact_used.fetch_add(1,Relaxed);a}
                    else{self.fallback.fetch_add(1,Relaxed);self.legacy(path)}
                }
                Profile::Audit=>{
                    let (a,b)=if i%2==0{let a=self.legacy(path);let b=self.exact(path);(a,b)}
                        else{self.exact_first.fetch_add(1,Relaxed);let b=self.exact(path);let a=self.legacy(path);(a,b)};
                    self.exact_cmp.compare(&a,&b);
                    let narrow=self.narrow.measure(||strict_open(path,NARROW));
                    let attrs=self.attrs.measure(||strict_open(path,ATTR));
                    self.narrow_cmp.compare(&a,&narrow);self.attr_cmp.compare(&a,&attrs);
                    a // ordinary opens always authoritative in audit
                }
            };
            if usable(&r).is_none(){self.unknown.fetch_add(1,Relaxed);}r
        }
        pub(crate) fn report(&self){
            log::info!("NAS_DIAG_R35 singleton files={} unknown={} exact_used={} fallback={} exact_first={} reduced_used=0 (fresh_singleton; no_paths)",
                self.files.load(Relaxed),self.unknown.load(Relaxed),self.exact_used.load(Relaxed),self.fallback.load(Relaxed),self.exact_first.load(Relaxed));
            for (name,t) in [("legacy",&self.legacy),("exact",&self.exact),("narrow",&self.narrow),("attrs",&self.attrs)]{
                log::info!("NAS_DIAG_R35 timing method={} calls={} total_ns={} max_ns={} (no_paths)",name,t.calls.load(Relaxed),t.total.load(Relaxed),t.max.load(Relaxed));
            }
            for (name,c) in [("exact",&self.exact_cmp),("narrow",&self.narrow_cmp),("attrs",&self.attr_cmp)]{
                log::info!("NAS_DIAG_R35 comparison method={} matches={} mismatch={} both_unknown={} ref_unknown_candidate_known={} (shadow_only; no_paths)",
                    name,c.matches.load(Relaxed),c.mismatch.load(Relaxed),c.both_unknown.load(Relaxed),c.ref_unknown_candidate_known.load(Relaxed));
            }
        }
    }
    #[cfg(test)]
    mod r35_singleton_tests{
        use super::*;
        use std::{fs,path::PathBuf,process::Command};
        use std::os::windows::fs::MetadataExt;
        fn sid()->Option<String>{
            let out=Command::new("whoami").args(["/user","/fo","csv","/nh"]).output().ok()?;
            if !out.status.success(){return None;}
            String::from_utf8_lossy(&out.stdout).split('"').find(|s|s.starts_with("S-1-")&&s.bytes().all(|c|c.is_ascii_digit()||c==b'S'||c==b'-')).map(str::to_string)
        }
        fn acl(path:&Path,args:&[&str])->bool{
            Command::new("icacls").arg(path).args(args).output().is_ok_and(|o|o.status.success())
        }
        // Only a newly created owned fixture file is ever modified. Never
        // touch a parent or inherited permissions. Restore explicit deny and
        // confirm readability before allowing successful cleanup.
        fn deny_test(path:&Path,sid:&str,rights:&str)->(bool,bool,bool){
            fs::write(path,b"owned").unwrap();
            let principal=format!("*{sid}");let deny=format!("{principal}:({rights})");
            let changed=acl(path,&["/deny",&deny]);
            let legacy=v26i_windows_file_identity(path);
            let exact=strict_open(path,EXACT);
            let narrow=strict_open(path,NARROW);
            let attrs=strict_open(path,ATTR);
            let denied=changed&&legacy.as_ref().err().and_then(|e|e.raw_os_error())==Some(5);
            let direct=Probe::new(Profile::Exact).singleton(path);
            // Remove the explicit deny even if setting it reported failure.
            let restored=acl(path,&["/remove:d",&principal]);
            let readable=usable(&v26i_windows_file_identity(path)).is_some();
            assert!(readable,"R35 owned ACL fixture was not restored");
            assert!(!changed||restored,"R35 owned ACL restore failed");
            fs::remove_file(path).unwrap();
            if denied{
                assert!(usable(&exact).is_none(),"exact rights bypass ordinary denial");
                assert!(usable(&direct).is_none(),"fallback bypassed ordinary denial");
            }
            (denied,denied&&usable(&narrow).is_some(),denied&&usable(&attrs).is_some())
        }
        fn fixture(root:&Path,local:bool)->(bool,bool,bool,bool,bool){
            let a=root.join("a.dat");let b=root.join("b.dat");let link=root.join("link.dat");
            fs::write(&a,b"same").unwrap();fs::write(&b,b"same").unwrap();fs::hard_link(&a,&link).unwrap();
            let direct=Probe::new(Profile::Exact);let audit=Probe::new(Profile::Audit);
            let a_id=usable(&direct.singleton(&a)).unwrap();
            assert_eq!(usable(&v26i_windows_file_identity(&a)),Some(a_id));
            assert_eq!(usable(&direct.singleton(&link)),Some(a_id));
            assert_ne!(usable(&direct.singleton(&b)),Some(a_id));
            for path in [&a,&b,&link]{assert_eq!(usable(&audit.singleton(path)),usable(&v26i_windows_file_identity(path)));}
            assert_eq!(audit.exact_cmp.matches.load(Relaxed),3);
            let missing=root.join("missing.dat");
            assert!(usable(&direct.singleton(&missing)).is_none());assert!(usable(&audit.singleton(&missing)).is_none());
            assert_eq!(audit.exact_cmp.both_unknown.load(Relaxed),1);
            assert!(usable(&strict_open(root,EXACT)).is_none());
            assert!(direct.fallback.load(Relaxed)>0);
            let symlink=root.join("symlink.dat");
            let reparse=std::os::windows::fs::symlink_file(&a,&symlink).is_ok();
            if reparse{
                assert!(usable(&strict_open(&symlink,EXACT)).is_none());
                assert_eq!(usable(&direct.singleton(&symlink)),usable(&v26i_windows_file_identity(&symlink)));
                fs::remove_file(symlink).unwrap();
            }
            // A sharing denial requires the ordinary fallback and retains
            // unknown if conventional access cannot open the file.
            let held=std::fs::OpenOptions::new().read(true).share_mode(0).open(&a).unwrap();
            let sharing=usable(&v26i_windows_file_identity(&a)).is_none();
            if sharing{assert!(usable(&direct.singleton(&a)).is_none());}
            drop(held);
            let parked=root.join("parked.dat");
            let old=usable(&direct.singleton(&b)).unwrap();
            fs::rename(&b,&parked).unwrap();fs::write(&b,b"same").unwrap();
            let fresh=usable(&direct.singleton(&b)).unwrap();assert_ne!(fresh,old);
            assert_eq!(usable(&v26i_windows_file_identity(&b)),Some(fresh));
            for p in [&a,&b,&link,&parked]{fs::remove_file(p).unwrap();}
            let mut rd=false;let mut rea=false;let mut reduced_known=false;
            if let Some(principal)=sid(){
                let (d,n,a)=deny_test(&root.join("deny-rd.dat"),&principal,"RD");
                rd=d;reduced_known|=n||a;
                let (d,n,a)=deny_test(&root.join("deny-rea.dat"),&principal,"REA");
                rea=d;reduced_known|=n||a;
            }
            if local{assert!(rd,"local NTFS read-data denial not verified");assert!(sharing,"local sharing denial not verified");}
            (rd,rea,reduced_known,reparse,sharing)
        }
        #[test]
        fn r35_scope_and_advisory_comparison(){
            assert_eq!(EXACT,0x0002_0000|0x0010_0000|0x1|0x8|0x80);
            assert_eq!(scope(false,Some(Profile::Exact),false),"scope");
            assert_eq!(scope(true,None,false),"invalid");
            assert_eq!(scope(true,Some(Profile::Exact),true),"conflict");
            assert_eq!(scope(true,Some(Profile::Audit),false),"verified");
            let cmp=Comparison::default();
            cmp.compare(&Ok(None),&Ok(Some((7,9))));
            assert_eq!(cmp.ref_unknown_candidate_known.load(Relaxed),1);
        }
        #[test]
        fn r35_local_permission_and_fallback(){
            let dir=tempfile::tempdir().unwrap();
            let (rd,rea,reduced,reparse,sharing)=fixture(dir.path(),true);
            println!("R35_LOCAL_ACCESS rd_denied={} rea_denied={} reduced_known={} reparse={} sharing_denied={} exact_parity=true cleanup=PASS",rd,rea,reduced,reparse,sharing);
        }
        #[test]
        fn r35_owned_smb_permissions(){
            let Some(nonce)=std::env::var_os("KROKIET_R35_FIXTURE_NONCE")else{println!("R35_OWNED_SMB_SKIP");return;};
            let nonce=nonce.to_str().expect("ASCII nonce");
            let token=std::env::var("KROKIET_R35_FIXTURE_TOKEN").expect("ownership token");
            assert!(nonce.len()==32&&nonce.bytes().all(|x|x.is_ascii_hexdigit()));
            assert!(token.len()==32&&token.bytes().all(|x|x.is_ascii_hexdigit()));
            let parent=PathBuf::from(r"W:\Incoming").join(format!("Krokiet_R22_Test_{nonce}"));
            for dir in [Path::new(r"W:\"),Path::new(r"W:\Incoming"),parent.as_path()]{
                let m=fs::symlink_metadata(dir).unwrap();assert!(m.is_dir()&&m.file_attributes()&0x400==0);
            }
            let marker=parent.join(".krokiet-r22-owned");let m=fs::symlink_metadata(&marker).unwrap();
            assert!(m.is_file()&&m.file_attributes()&0x400==0);assert_eq!(fs::read_to_string(marker).unwrap(),token);
            let root=parent.join("r35-access");fs::create_dir(&root).unwrap();
            let (rd,rea,reduced,reparse,sharing)=fixture(&root,false);fs::remove_dir(&root).unwrap();
            println!("R35_OWNED_SMB_PARITY rd_denied={} rea_denied={} reduced_known={} reparse={} sharing_denied={} exact_parity=true cleanup=PASS",rd,rea,reduced,reparse,sharing);
        }
    }
}
