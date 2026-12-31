"""R38: independently measure early-stop opportunity; retain full authority."""
from pathlib import Path
import sys
root=Path(sys.argv[1]); p=root/'czkawka_core/src/tools/duplicate/mod.rs'; core=root/'czkawka_core/src/tools/duplicate/core.rs'
s=p.read_text(encoding='utf-8')
def rep(old,new):
    global s
    assert s.count(old)==1,(old[:100],s.count(old))
    s=s.replace(old,new,1)
rep('    r35_probe: Option<r35::Probe>,','    r35_probe: Option<r35::Probe>,\n    r38_probe: Option<r38::Probe>,')
rep('enumerate_impl_r34(folder,shadow,capture,order,bracket,65536,None)','enumerate_impl_r34(folder,shadow,capture,order,bracket,65536,None,None)')
rep('enumerate_impl_r34(folder,None,None,None,None,bytes,Some(stats))','enumerate_impl_r34(folder,None,None,None,None,bytes,Some(stats),None)')
rep('    fn enumerate_impl_r34(folder: &Path, mut shadow:', '''    // Independent, read-only candidate. No prefix is returned until all
    // requested names are found and the complete current batch was parsed.
    pub(super) fn enumerate_target_prefix(folder:&Path,targets:&std::collections::HashSet<OsString>,stats:&mut super::r34::QueryStats)
        -> Result<(u32,HashMap<OsString,u64>),()> {
        if targets.is_empty(){return Err(());}
        enumerate_impl_r34(folder,None,None,None,None,65536,Some(stats),Some(targets))
    }
    fn enumerate_impl_r34(folder: &Path, mut shadow:''')
rep('mut measure:Option<&mut super::r34::QueryStats>)','mut measure:Option<&mut super::r34::QueryStats>,targets:Option<&std::collections::HashSet<OsString>>)')
rep('return if seen_any && (error == 18 || error == 38) {','return if targets.is_none() && seen_any && (error == 18 || error == 38) {')
# Count exact target names once as each validated record is inserted; no repeated
# target-set full scans per batch. All current-batch records are validated.
rep('        let mut seen_any = false;\n        for _ in 0..100000 {','        let mut seen_any = false;\n        let mut target_hits=0usize;\n        for _ in 0..100000 {')
rep('                    if id == 0 || entries.insert(name, id).is_some() { return Err(()); }','''                    if targets.is_some_and(|t|t.contains(&name)){target_hits+=1;}
                    if id == 0 || entries.insert(name, id).is_some() { return Err(()); }''')
rep('                offset += next;\n            }\n        }\n        Err(()) // Defensive limit', '''                offset += next;
            }
            if targets.is_some_and(|t|target_hits==t.len()){
                return Ok((info.volume,entries));
            }
        }
        Err(()) // Defensive limit''')
rep('                            } else { v26l_directory_ids::enumerate(parent) };','''                            } else if let Some(probe)=shared_directory_cache.r38_probe.as_ref(){
                                probe.directory(parent)
                            } else { v26l_directory_ids::enumerate(parent) };''')
# The existing large owned fixture is extended, so all old invocations stay
# intact and no additional writes are made outside its pre-existing child.
rep('            let ordinary=v26l_directory_ids::enumerate(&big).unwrap();assert_eq!(reference,ordinary);','''            let ordinary=v26l_directory_ids::enumerate(&big).unwrap();assert_eq!(reference,ordinary);
            let names=std::collections::HashSet::from([paths[0].file_name().unwrap().to_os_string(),
                paths[1].file_name().unwrap().to_os_string(),alias.file_name().unwrap().to_os_string()]);
            let mut prefix_stats=QueryStats::default();
            let prefix=v26l_directory_ids::enumerate_target_prefix(&big,&names,&mut prefix_stats).unwrap();
            assert_eq!(prefix.0,reference.0);
            for n in &names {assert_eq!(prefix.1[n],reference.1[n]);}
            assert_eq!(prefix_stats.end_calls,0);
            assert_eq!(prefix_stats.batch_calls,prefix_stats.batches);
            let mut absent=names.clone();absent.insert(OsString::from("r38-absent"));
            assert!(v26l_directory_ids::enumerate_target_prefix(&big,&absent,&mut QueryStats::default()).is_err());''')
rep('            assert_eq!(fresh,v26l_directory_ids::enumerate(&big).unwrap());','''            assert_eq!(fresh,v26l_directory_ids::enumerate(&big).unwrap());
            let after=v26l_directory_ids::enumerate_target_prefix(&big,&names,&mut QueryStats::default()).unwrap();
            assert_eq!(fresh.0,after.0);
            for n in &names {assert_eq!(after.1[n],fresh.1[n]);}
            assert_ne!(after.1[paths[1].file_name().unwrap()],old);''')
rep('            if live{println!("R34_OWNED_SMB_PARITY','''            if live{println!("R38_OWNED_PREFIX_PARITY targets=3 full_calls={} prefix_calls={} missing_refused=true replacement_match=true authority=false",baseline.batch_calls,prefix_stats.batch_calls);}
            if live{println!("R34_OWNED_SMB_PARITY''')
s+='\n'+(Path(__file__).with_name('r38-target-prefix.rs')).read_text(encoding='utf-8')
p.write_text(s,encoding='utf-8')
s=core.read_text(encoding='utf-8')
rep('                #[cfg(windows)]\n                let r33_plan=','''                #[cfg(windows)]
                {
                    v26m_directory_cache.r38_probe=crate::tools::duplicate::r38::Probe::select(&grouped_file_entries,
                        self.get_hide_hard_links() && crate::common::cache::r23::scan_scope(&self.common_data).is_some(),metadata_workers);
                }
                #[cfg(windows)]
                let r33_plan=''')
rep('                if let Some(probe)=v26m_directory_cache.r35_probe.as_ref(){probe.report();}','''                if let Some(probe)=v26m_directory_cache.r35_probe.as_ref(){probe.report();}
                #[cfg(windows)]
                if let Some(probe)=v26m_directory_cache.r38_probe.as_ref(){probe.report();}''')
core.write_text(s,encoding='utf-8')
print('R38 targeted-prefix audit applied; complete original listing remains authoritative')
