// R32: advisory directory generation probe. Never substitutes old identities.
#[cfg(windows)]
pub(crate) mod r32 {
    use std::collections::HashMap;
    use std::ffi::{OsStr,OsString};
    use std::path::{Path,PathBuf};
    use std::sync::{Arc,Mutex};
    use std::time::Instant;
    use super::{r30,v26l_directory_ids};

    const MAX_DIRS:usize=20_000;
    const MAX_ENTRIES:usize=200_000;
    #[derive(Clone,Copy,Debug,PartialEq,Eq)]
    pub(super) struct Token {
        pub volume:u32,pub parent_id:u64,pub created:i64,pub written:i64,pub changed:i64,
    }
    #[derive(Debug,Default)]
    pub(super) struct Bracket {pub before:Option<Token>,pub after:Option<Token>,pub ns:u64}
    impl Bracket {
        fn stable(&self)->Option<Token>{self.before.filter(|v|Some(*v)==self.after)}
    }
    #[derive(Debug)]
    struct Capture {snapshot:r30::Snapshot,token:Token}
    #[derive(Debug,PartialEq,Eq)]
    enum Outcome {NoCapture,Unavailable,Changed,Equal,FalseIdentity,FalseMetadata,ReferenceError}
    fn outcome(saved:Option<&Capture>,now:Option<Token>,reference:Option<&r30::Snapshot>)->Outcome {
        let Some(saved)=saved else{return Outcome::NoCapture};
        let Some(now)=now else{return Outcome::Unavailable};
        if now!=saved.token{return Outcome::Changed;}
        let Some(reference)=reference else{return Outcome::ReferenceError;};
        if saved.snapshot==*reference{return Outcome::Equal;}
        if saved.snapshot.volume!=reference.volume || saved.snapshot.parent_id!=reference.parent_id
            || saved.snapshot.entries.len()!=reference.entries.len()
            || saved.snapshot.entries.iter().any(|(name,item)|reference.entries.get(name).is_none_or(|v|v.id!=item.id)) {
            Outcome::FalseIdentity
        }else{Outcome::FalseMetadata}
    }
    fn label(value:&Outcome)->&'static str {
        match value {Outcome::NoCapture=>"no_capture",Outcome::Unavailable=>"unavailable",
            Outcome::Changed=>"changed",Outcome::Equal=>"equal",Outcome::FalseIdentity=>"false_identity",
            Outcome::FalseMetadata=>"false_metadata",Outcome::ReferenceError=>"reference_error"}
    }
    #[derive(Debug,Default)]
    struct State {
        accepted:u64,retained:u64,retained_entries:usize,token_missing:u64,token_unstable:u64,capacity:u64,capture_ns:u64,
        captures:HashMap<PathBuf,Capture>,
        queries:u64,no_capture:u64,unavailable:u64,changed:u64,equal:u64,false_identity:u64,false_metadata:u64,ref_error:u64,
        probe_calls:u64,probe_ns:u64,eligible_probe_ns:u64,eligible_reference_ns:u64,reference_ns:u64,
    }
    #[derive(Debug,Default)]
    pub(crate) struct Probe {state:Mutex<State>}
    fn choice(verified:bool,valid:bool,native_active:bool)->&'static str {
        if !verified {"scope"}else if !valid {"invalid"}else if !native_active {"conflict"}else{"verified"}
    }
    fn ns(start:Instant)->u64 {start.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64}
    impl Probe {
        pub(crate) fn select(verified:bool,native_active:bool)->Option<Arc<Self>> {
            let request=std::env::var_os("KROKIET_R32_FRESHNESS_SHADOW")?;
            let roots=["KROKIET_V26K_DIRECT_FALLBACK_ROOT","KROKIET_V26L_DIRECTORY_ID_ROOT"].iter()
                .all(|k|std::env::var_os(k).as_deref()==Some(OsStr::new(r"W:\Incoming")));
            let single=std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref()==Some(OsStr::new("1"));
            let scope=choice(verified&&roots&&single,request.as_os_str()==OsStr::new("1"),native_active);
            log::info!("NAS_DIAG_R32 plan scope={} (shadow_only; independent_identity; no_paths)",scope);
            (scope=="verified").then(||Arc::new(Self::default()))
        }
        pub(super) fn observe(&self,folder:&Path,snapshot:r30::Snapshot,bracket:Bracket) {
            let mut s=self.state.lock().unwrap();s.accepted+=1;
            s.capture_ns=s.capture_ns.saturating_add(bracket.ns);
            let Some(token)=bracket.stable() else {
                if bracket.before.is_none() || bracket.after.is_none(){s.token_missing+=1;}else{s.token_unstable+=1;}
                return;
            };
            if token.volume!=snapshot.volume || token.parent_id!=snapshot.parent_id {s.token_unstable+=1;return;}
            let count=snapshot.entries.len();
            if s.captures.len()>=MAX_DIRS || s.retained_entries.saturating_add(count)>MAX_ENTRIES || s.captures.contains_key(folder) {
                s.capacity+=1;return;
            }
            s.retained+=1;s.retained_entries+=count;s.captures.insert(folder.to_path_buf(),Capture{snapshot,token});
        }
        // Run the lightweight probe first, then the original identity query
        // with a read-only snapshot capture. Only the latter result is returned.
        pub(super) fn identity(&self,folder:&Path)->Result<(u32,HashMap<OsString,u64>),()> {
            let saved=self.state.lock().unwrap().captures.remove(folder);
            let start=Instant::now();
            let token=saved.as_ref().and_then(|_|v26l_directory_ids::r32_probe_token(folder));
            let probe_time=if saved.is_some(){ns(start)}else{0};
            let started=Instant::now();
            let (result,reference)=v26l_directory_ids::enumerate_snapshot(folder);
            let ref_time=ns(started);
            let kind=outcome(saved.as_ref(),token,reference.as_ref());
            let mut s=self.state.lock().unwrap();s.queries+=1;
            s.reference_ns=s.reference_ns.saturating_add(ref_time);
            if saved.is_some(){s.probe_calls+=1;s.probe_ns=s.probe_ns.saturating_add(probe_time);}
            match kind {
                Outcome::NoCapture=>s.no_capture+=1,
                Outcome::Unavailable=>s.unavailable+=1,
                Outcome::Changed=>s.changed+=1,
                Outcome::Equal=>{
                    s.equal+=1;s.eligible_probe_ns=s.eligible_probe_ns.saturating_add(probe_time);
                    s.eligible_reference_ns=s.eligible_reference_ns.saturating_add(ref_time);
                },
                Outcome::FalseIdentity=>s.false_identity+=1,
                Outcome::FalseMetadata=>s.false_metadata+=1,
                Outcome::ReferenceError=>s.ref_error+=1,
            }
            result
        }
        pub(super) fn report(&self) {
            let s=self.state.lock().unwrap();
            log::info!("NAS_DIAG_R32 evidence accepted={} retained={} retained_entries={} token_missing={} token_unstable={} capacity={} capture_ns={} queries={} no_capture={} unavailable={} changed={} equal={} false_identity={} false_metadata={} ref_error={} probe_calls={} probe_ns={} equal_probe_ns={} equal_reference_ns={} reference_ns={} (shadow_only; reused=0; no_paths)",
                s.accepted,s.retained,s.retained_entries,s.token_missing,s.token_unstable,s.capacity,s.capture_ns,
                s.queries,s.no_capture,s.unavailable,s.changed,s.equal,s.false_identity,s.false_metadata,s.ref_error,
                s.probe_calls,s.probe_ns,s.eligible_probe_ns,s.eligible_reference_ns,s.reference_ns);
        }
    }
    #[cfg(test)]
    mod r32_freshness_tests {
        use super::*;
        use std::fs::{self,File};
        use std::io::Write;
        fn file(path:&Path,data:&[u8]) {
            let mut f=fs::OpenOptions::new().write(true).create_new(true).open(path).unwrap();
            f.write_all(data).unwrap();f.sync_all().unwrap();
        }
        fn synthetic(id:u64)->r30::Snapshot {
            r30::Snapshot{volume:1,parent_id:2,entries:HashMap::from([(OsString::from("file"),r30::NativeEntry{id,size:8,ticks:116444736010000000,attrs:0x20})])}
        }
        #[test]
        fn r32_guard_classification() {
            assert_eq!(choice(false,true,true),"scope");assert_eq!(choice(true,false,true),"invalid");
            assert_eq!(choice(true,true,false),"conflict");assert_eq!(choice(true,true,true),"verified");
            let t=Token{volume:1,parent_id:2,created:1,written:2,changed:3};
            assert_eq!(Bracket{before:Some(t),after:Some(t),ns:0}.stable(),Some(t));
            assert!(Bracket{before:Some(t),after:None,ns:0}.stable().is_none());
            let saved=Capture{snapshot:synthetic(4),token:t};
            assert_eq!(outcome(Some(&saved),Some(t),Some(&synthetic(4))),Outcome::Equal);
            assert_eq!(outcome(Some(&saved),Some(t),Some(&synthetic(5))),Outcome::FalseIdentity);
            let mut altered=synthetic(4);altered.entries.get_mut(OsStr::new("file")).unwrap().size=9;
            assert_eq!(outcome(Some(&saved),Some(t),Some(&altered)),Outcome::FalseMetadata);
            assert_eq!(outcome(Some(&saved),Some(t),None),Outcome::ReferenceError);
            assert_eq!(outcome(Some(&saved),Some(Token{changed:4,..t}),Some(&altered)),Outcome::Changed);
            assert_eq!(outcome(Some(&saved),None,Some(&altered)),Outcome::Unavailable);
            assert_eq!(outcome(None,Some(t),Some(&altered)),Outcome::NoCapture);
        }
        fn snapshot(folder:&Path)->(r30::Snapshot,Option<Token>) {
            let (list,bracket)=v26l_directory_ids::r32_ordered_bracket(folder);
            (list.expect("owned folder listing").0,bracket.stable())
        }
        fn observe_case<F:FnOnce()>(folder:&Path,case:&str,expected:&str,change:F) {
            let (before,token)=snapshot(folder);
            change();
            let now=v26l_directory_ids::r32_probe_token(folder);
            let (result,after)=v26l_directory_ids::enumerate_snapshot(folder);
            let saved=token.map(|token|Capture{snapshot:r30::Snapshot{volume:before.volume,parent_id:before.parent_id,entries:before.entries.clone()},token});
            match expected {
                "stable"=>assert_eq!(after.as_ref(),Some(&before)),
                "metadata"=>{let a=after.as_ref().expect("mutation reference");assert_ne!(a,&before);assert_eq!(a.entries.len(),before.entries.len());assert!(before.entries.iter().all(|(n,v)|a.entries.get(n).is_some_and(|x|x.id==v.id)));},
                "identity"=>{let a=after.as_ref().expect("mutation reference");assert!(a.volume!=before.volume||a.parent_id!=before.parent_id||a.entries.len()!=before.entries.len()||before.entries.iter().any(|(n,v)|a.entries.get(n).is_none_or(|x|x.id!=v.id)));},
                "missing"=>{assert!(result.is_err()&&after.is_none());},
                _=>unreachable!(),
            }
            let o=outcome(saved.as_ref(),now,after.as_ref());
            println!("R32_MUTATION case={} expected={} outcome={}",case,expected,label(&o));
        }
        fn run_cases(parent:&Path) {
            let root=parent.join("r32-probe");fs::create_dir(&root).unwrap();
            let dir=root.join("listing");fs::create_dir(&dir).unwrap();let p=dir.join("file");
            file(&p,b"original");
            observe_case(&dir,"stable","stable",||{});
            observe_case(&dir,"resize","metadata",||{fs::write(&p,b"larger file data").unwrap();});
            let modified=File::open(&p).unwrap().metadata().unwrap().modified().unwrap();
            let parked=root.join("parked");
            observe_case(&dir,"same_size_time_replace","identity",||{
                fs::rename(&p,&parked).unwrap();file(&p,b"another new data");
                let f=fs::OpenOptions::new().write(true).open(&p).unwrap();f.set_modified(modified).unwrap();
                assert_eq!(f.metadata().unwrap().len(),File::open(&parked).unwrap().metadata().unwrap().len());
                assert_eq!(f.metadata().unwrap().modified().unwrap(),modified);
            });
            fs::remove_file(&parked).unwrap();
            let renamed=dir.join("renamed");
            observe_case(&dir,"rename","identity",||fs::rename(&p,&renamed).unwrap());
            fs::rename(&renamed,&p).unwrap();
            let alias=dir.join("alias");
            // Establish support separately, then perform actual add/remove
            // tests. Unsupported SMB hardlinks must not become a positive gate.
            if fs::hard_link(&p,&alias).is_ok(){
                fs::remove_file(&alias).unwrap();
                observe_case(&dir,"hardlink_add","identity",||fs::hard_link(&p,&alias).unwrap());
                observe_case(&dir,"hardlink_remove","identity",||fs::remove_file(&alias).unwrap());
            }else{
                println!("R32_MUTATION case=hardlink_add expected=identity outcome=unsupported");
                println!("R32_MUTATION case=hardlink_remove expected=identity outcome=unsupported");
            }
            let offline=root.join("offline");
            observe_case(&dir,"unavailable","missing",||fs::rename(&dir,&offline).unwrap());
            fs::rename(&offline,&dir).unwrap();
            fs::remove_file(&p).unwrap();fs::remove_dir(&dir).unwrap();fs::remove_dir(&root).unwrap();
            println!("R32_MUTATION_CLEANUP_PASS");
        }
        #[test]
        fn r32_real_local_freshness() {
            let dir=tempfile::tempdir().unwrap();run_cases(dir.path());
        }
        #[test]
        fn r32_owned_smb_freshness() {
            let Some(nonce)=std::env::var_os("KROKIET_R32_FIXTURE_NONCE")else{println!("R32_OWNED_SMB_SKIP");return;};
            let nonce=nonce.to_str().expect("ASCII nonce");
            assert!(nonce.len()==32&&nonce.bytes().all(|x|x.is_ascii_hexdigit()));
            let token=std::env::var("KROKIET_R32_FIXTURE_TOKEN").expect("ownership token");
            assert!(token.len()==32&&token.bytes().all(|x|x.is_ascii_hexdigit()));
            let root=PathBuf::from(r"W:\Incoming").join(format!("Krokiet_R22_Test_{nonce}"));
            use std::os::windows::fs::MetadataExt;
            for dir in [Path::new(r"W:\"),Path::new(r"W:\Incoming"),root.as_path()] {
                let m=fs::symlink_metadata(dir).unwrap();assert!(m.is_dir()&&m.file_attributes()&0x400==0);
            }
            let marker=root.join(".krokiet-r22-owned");
            let m=fs::symlink_metadata(&marker).unwrap();assert!(m.is_file()&&m.file_attributes()&0x400==0);
            assert_eq!(fs::read_to_string(marker).unwrap(),token);
            run_cases(&root);
            println!("R32_OWNED_SMB_PASS");
        }
    }
}
