// R38: independent fresh target-prefix query, audit only. A full original
// listing ALWAYS supplies identity results, including errors/fallbacks.
#[cfg(windows)]
pub(crate) mod r38 {
    use super::{FileEntry,v26aj_scope_matches,v26l_directory_ids,r34};
    use std::collections::{HashMap,HashSet};
    use std::ffi::{OsStr,OsString};
    use std::path::{Path,PathBuf};
    use std::sync::atomic::{AtomicU64,Ordering::Relaxed};
    use std::time::Instant;
    type Ids=Result<(u32,HashMap<OsString,u64>),()>;
    type Targets=HashMap<PathBuf,HashSet<OsString>>;
    const MAX_CANDIDATES:usize=200_000;
    fn targets(groups:&[(u64,Vec<FileEntry>)],root:&Path)->Option<Targets>{
        let mut sets=Targets::new();
        let mut count=0;
        for (_,files) in groups.iter().filter(|(_,files)|files.len()>1) {
            for file in files {
                let parent=file.path.parent()?;
                let name=file.path.file_name()?;
                if !v26aj_scope_matches(parent,root)||!v26aj_scope_matches(&file.path,root)
                    ||file.path.components().any(|c|matches!(c,std::path::Component::ParentDir))
                    ||count>=MAX_CANDIDATES
                    ||!sets.entry(parent.to_path_buf()).or_default().insert(name.to_os_string()){return None;}
                count+=1;
            }
        }
        sets.retain(|_,names|names.len()>1);
        Some(sets)
    }
    fn compare(full:&Ids,prefix:&Ids,names:&HashSet<OsString>)->bool{
        match (full,prefix){
            (Ok((a,f)),Ok((b,p)))=>*a!=0&&a==b&&names.iter().all(|name|
                f.get(name).is_some_and(|id|*id!=0&&p.get(name)==Some(id))),
            _=>false
        }
    }
    #[derive(Default,Debug)]
    struct Metrics {
        calls:AtomicU64,batches:AtomicU64,end:AtomicU64,entries:AtomicU64,
        open_ns:AtomicU64,info_ns:AtomicU64,batch_ns:AtomicU64,elapsed_ns:AtomicU64,max_ns:AtomicU64,
        slow_100ms:AtomicU64,slow_500ms:AtomicU64,
    }
    impl Metrics {
        fn record(&self,s:&r34::QueryStats,ns:u64){
            self.calls.fetch_add(s.batch_calls,Relaxed);self.batches.fetch_add(s.batches,Relaxed);
            self.end.fetch_add(s.end_calls,Relaxed);self.entries.fetch_add(s.entries,Relaxed);
            self.open_ns.fetch_add(s.open_ns,Relaxed);self.info_ns.fetch_add(s.info_ns,Relaxed);
            self.batch_ns.fetch_add(s.batch_ns,Relaxed);self.elapsed_ns.fetch_add(ns,Relaxed);
            self.max_ns.fetch_max(ns,Relaxed);self.slow_100ms.fetch_add(u64::from(ns>=100_000_000),Relaxed);
            self.slow_500ms.fetch_add(u64::from(ns>=500_000_000),Relaxed);
        }
        fn report(&self,kind:&str){
            log::info!("NAS_DIAG_R38 timing kind={} calls={} batches={} end={} entries={} open_ns={} info_ns={} batch_ns={} elapsed_ns={} max_ns={} slow100={} slow500={} (no_paths)",
                kind,self.calls.load(Relaxed),self.batches.load(Relaxed),self.end.load(Relaxed),self.entries.load(Relaxed),
                self.open_ns.load(Relaxed),self.info_ns.load(Relaxed),self.batch_ns.load(Relaxed),self.elapsed_ns.load(Relaxed),
                self.max_ns.load(Relaxed),self.slow_100ms.load(Relaxed),self.slow_500ms.load(Relaxed));
        }
    }
    #[derive(Debug)]
    pub(crate) struct Probe {
        audit:bool,sets:Targets,dirs:AtomicU64,covered:AtomicU64,full_errors:AtomicU64,
        prefix_errors:AtomicU64,matches:AtomicU64,mismatches:AtomicU64,prefix_first:AtomicU64,
        unplanned:AtomicU64,full:Metrics,prefix:Metrics,
    }
    impl Probe {
        pub(crate) fn select(groups:&[(u64,Vec<FileEntry>)],verified:bool,workers:usize)->Option<Self>{
            let raw=std::env::var_os("KROKIET_R38_PREFIX_PROFILE")?;
            let profile=match raw.to_str(){Some("baseline")=>"baseline",Some("audit")=>"audit",_=>"invalid"};
            let roots=["KROKIET_V26K_DIRECT_FALLBACK_ROOT","KROKIET_V26L_DIRECTORY_ID_ROOT"].iter()
                .all(|key|std::env::var_os(key).as_deref()==Some(OsStr::new(r"W:\Incoming")));
            let singleton=std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref()==Some(OsStr::new("1"));
            let conflict=workers!=2||["KROKIET_R25_WORKER_PROFILE","KROKIET_R26_IDENTITY_PROFILE","KROKIET_R27_SCHEDULE",
                "KROKIET_R28_WORKER_PROFILE","KROKIET_R29_IDENTITY_SHADOW","KROKIET_R30_TRAVERSAL_SHADOW",
                "KROKIET_R31_NATIVE_TRAVERSAL","KROKIET_R32_FRESHNESS_SHADOW","KROKIET_R33_HARDLINK_SCHEDULE",
                "KROKIET_R34_QUERY_PROFILE","KROKIET_R35_SINGLETON_PROFILE","KROKIET_V26Q_FAST_ROOT",
                "KROKIET_V26U_LARGE_DIR_LIST","KROKIET_V26Q_VALIDATE_ROOT"].iter().any(|key|std::env::var_os(key).is_some());
            let mut scope=if !verified||!roots||!singleton{"scope"}else if profile=="invalid"{"invalid"}else if conflict{"conflict"}else{"verified"};
            let sets=if scope=="verified"{targets(groups,Path::new(r"W:\Incoming"))}else{None};
            if scope=="verified"&&sets.is_none(){scope="capacity_or_input";}
            log::info!("NAS_DIAG_R38 plan profile={} scope={} dirs={} targets={} workers={} prefix_authority=false (no_paths)",
                profile,scope,sets.as_ref().map_or(0,|s|s.len()),sets.as_ref().map_or(0,|s|s.values().map(|n|n.len()).sum::<usize>()),workers);
            let sets=sets?;
            Some(Self{audit:profile=="audit",sets,dirs:AtomicU64::new(0),covered:AtomicU64::new(0),full_errors:AtomicU64::new(0),
                prefix_errors:AtomicU64::new(0),matches:AtomicU64::new(0),mismatches:AtomicU64::new(0),prefix_first:AtomicU64::new(0),
                unplanned:AtomicU64::new(0),full:Metrics::default(),prefix:Metrics::default()})
        }
        fn full(&self,path:&Path)->Ids{
            let mut stats=r34::QueryStats::default();let start=Instant::now();
            let result=v26l_directory_ids::enumerate_measured(path,65536,&mut stats);
            self.full.record(&stats,r34::elapsed_ns(start));
            if result.is_err(){self.full_errors.fetch_add(1,Relaxed);}
            result
        }
        fn prefix(&self,path:&Path,names:&HashSet<OsString>)->Ids{
            let mut stats=r34::QueryStats::default();let start=Instant::now();
            let result=v26l_directory_ids::enumerate_target_prefix(path,names,&mut stats);
            self.prefix.record(&stats,r34::elapsed_ns(start));
            if result.is_err(){self.prefix_errors.fetch_add(1,Relaxed);}
            result
        }
        pub(super) fn directory(&self,path:&Path)->Ids {
            let Some(names)=self.sets.get(path)else{
                self.unplanned.fetch_add(1,Relaxed);return v26l_directory_ids::enumerate(path);
            };
            let n=self.dirs.fetch_add(1,Relaxed);
            self.covered.fetch_add(names.len() as u64,Relaxed);
            if !self.audit{return self.full(path);}
            let (reference,candidate)=if n%2==0{
                let full=self.full(path);let prefix=self.prefix(path,names);(full,prefix)
            }else{
                self.prefix_first.fetch_add(1,Relaxed);
                let prefix=self.prefix(path,names);let full=self.full(path);(full,prefix)
            };
            if compare(&reference,&candidate,names){self.matches.fetch_add(1,Relaxed);}
            else{self.mismatches.fetch_add(1,Relaxed);}
            reference
        }
        pub(crate) fn report(&self){
            log::info!("NAS_DIAG_R38 evidence dirs={} targets={} full_errors={} prefix_errors={} matches={} mismatches={} prefix_first={} unplanned={} prefix_authority=false (no_paths)",
                self.dirs.load(Relaxed),self.covered.load(Relaxed),self.full_errors.load(Relaxed),self.prefix_errors.load(Relaxed),
                self.matches.load(Relaxed),self.mismatches.load(Relaxed),self.prefix_first.load(Relaxed),self.unplanned.load(Relaxed));
            self.full.report("full");self.prefix.report("prefix");
        }
    }
    #[cfg(test)]
    mod r38_prefix_tests {
        use super::*;
        #[test]
        fn r38_comparison_requires_every_exact_target(){
            let names=HashSet::from([OsString::from("One"),OsString::from("Two")]);
            let full=Ok((7,HashMap::from([(OsString::from("One"),42),(OsString::from("Two"),43),(OsString::from("Extra"),44)])));
            let valid=Ok((7,HashMap::from([(OsString::from("One"),42),(OsString::from("Two"),43)])));
            assert!(compare(&full,&valid,&names));
            assert!(!compare(&full,&Err(()),&names));assert!(!compare(&Err(()),&valid,&names));
            assert!(!compare(&full,&Ok((8,valid.as_ref().unwrap().1.clone())),&names));
            let mut wrong=valid.clone().unwrap();wrong.1.remove(OsStr::new("Two"));
            assert!(!compare(&full,&Ok(wrong.clone()),&names));
            wrong.1.insert(OsString::from("two"),43);assert!(!compare(&full,&Ok(wrong),&names));
        }
    }
}
