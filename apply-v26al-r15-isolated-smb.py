#!/usr/bin/env python3
"""R15: additive isolated-SMB fault probes. Requires explicit UNC test root.
No changes to production duplicate or network code.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r15-isolated-smb.py czkawka")
root=Path(sys.argv[1])
p=root/"czkawka_core/src/tools/duplicate/tests.rs"
s=p.read_text(encoding="utf-8")
if "V26AL_R15_ISOLATED_SMB" in s:sys.exit("R15_ABORT already applied")
if "V26AL_R14_RESILIENCE" not in s:sys.exit("R15_ABORT missing R14 tests")
s+=r'''

// V26AL_R15_ISOLATED_SMB. Windows-only, requires an explicit isolated UNC
// share and scripted precondition. These tests do not reconfigure SMB/ACLs.
#[cfg(target_family = "windows")]
#[test]
fn v26al_r15_isolated_smb_fault_probe() {
    use std::path::PathBuf;
    use crate::common::model::FileEntry;
    use crate::tools::duplicate::{filter_hard_links_profiled, V26MDirectoryCache};
    use crate::common::traits::Search;
    let Some(root) = std::env::var_os("KROKIET_R15_UNC_ROOT").map(PathBuf::from) else {
        println!("R15_SKIPPED no isolated UNC root");
        return;
    };
    assert_eq!(std::env::var("KROKIET_R15_ACK").as_deref(), Ok("isolated-local-share-only"));
    assert!(root.to_string_lossy().starts_with(r"\\localhost\KrokietR15_"),
        "R15 only accepts a uniquely named localhost test share");
    let mode=std::env::var("KROKIET_R15_EXPECT").expect("R15_EXPECT required");
    let a=root.join("a.dat");
    let b=root.join("b.dat");
    let contents=b"R15 same duplicate bytes";
    let size=contents.len() as u64;
    let entries=vec![a.clone(),b.clone()].into_iter().map(|path|
        FileEntry{path,size,modified_date:1}).collect();
    match mode.as_str() {
        "available" => {
            assert_eq!(fs::read(&a).unwrap(),contents,"share must be reachable");
            assert_eq!(fs::read(&b).unwrap(),contents,"share must be reachable");
            let mut finder=DuplicateFinder::new(DuplicateFinderParameters::new(
                CheckingMethod::Hash,HashType::Blake3,false,0,0,true));
            finder.set_included_paths(vec![root]);
            finder.set_use_cache(false);
            finder.set_hide_hard_links(true);
            finder.set_minimal_file_size(0);
            finder.set_recursive_search(true);
            finder.search(&Arc::new(AtomicBool::new(false)),None);
            assert_eq!(finder.get_information().number_of_groups_by_hash,1);
            println!("R15_PASS SMB_AVAILABLE duplicate_group_verified=1");
        },
        "denied" | "offline" => {
            // These error categories are verified by the PowerShell host;
            // assert the real SMB path is inaccessible before testing safety.
            assert!(fs::read(&a).is_err(),"fault not active: file still readable");
            let (filtered,_probe)=filter_hard_links_profiled(entries,&V26MDirectoryCache::default());
            assert_eq!(filtered.len(),2,
                "identity failure must not silently discard duplicate candidates");
            println!("R15_PASS SMB_{} inaccessible=true candidates_retained=2",
                mode.to_uppercase());
        },
        _ => panic!("unrecognised R15 scenario"),
    }
}
'''
# Add a controlled concurrent-write smoke test; no parity claim on unstable data.
s+=r'''

#[cfg(target_family = "windows")]
#[test]
fn v26al_r15_concurrent_modification_smoke() {
    use crate::common::traits::Search;
    use std::sync::atomic::{AtomicUsize,Ordering};
    use std::time::Duration;
    let Some(root)=std::env::var_os("KROKIET_R15_UNC_ROOT") else {
        println!("R15_SKIPPED no local SMB share");return;
    };
    if std::env::var("KROKIET_R15_EXPECT").as_deref()!=Ok("available") {
        println!("R15_SKIPPED churn requires available share");return;
    }
    assert_eq!(std::env::var("KROKIET_R15_ACK").as_deref(),Ok("isolated-local-share-only"));
    let base=std::path::PathBuf::from(root);
    assert!(base.to_string_lossy().starts_with(r"\\localhost\KrokietR15_"));
    let tmp=tempfile::Builder::new().prefix("r15-churn-").tempdir_in(&base).unwrap();
    let path=tmp.path();
    for i in 0..1200 {
        fs::write(path.join(format!("fixture_{i:04}.dat")),vec![b'x';256]).unwrap();
    }
    let target=path.join("fixture_0000.dat");
    let active=Arc::new(AtomicBool::new(true));
    let writes=Arc::new(AtomicUsize::new(0));
    let running=active.clone();
    let counter=writes.clone();
    let worker=std::thread::spawn(move||{
        while running.load(Ordering::Relaxed) {
            if fs::write(&target,vec![b'z';256]).is_ok() {
                counter.fetch_add(1,Ordering::Relaxed);
            }
            std::thread::sleep(Duration::from_millis(2));
        }
    });
    let mut scanner=DuplicateFinder::new(DuplicateFinderParameters::new(
        CheckingMethod::Hash,HashType::Blake3,false,0,0,true));
    scanner.set_included_paths(vec![path.to_path_buf()]);
    scanner.set_use_cache(false);
    scanner.set_hide_hard_links(true);
    scanner.set_minimal_file_size(0);
    scanner.set_recursive_search(true);
    scanner.search(&Arc::new(AtomicBool::new(false)),None);
    active.store(false,Ordering::Relaxed);
    worker.join().unwrap();
    assert!(writes.load(Ordering::Relaxed)>0,"no concurrent writes took place");
    println!("R15_PASS CONCURRENT_CHURN_SMOKE writes={} scanner_returned=true; no stable-result parity asserted",
        writes.load(Ordering::Relaxed));
}
'''
p.write_text(s,encoding="utf-8")
labels=[
("krokiet/ui/main_window.slint",'Build v2.6AL-R14-NAS','Build v2.6AL-R15-NAS'),
("krokiet/ui/screens/about.slint",'Build v2.6AL-R14-NAS','Build v2.6AL-R15-NAS'),
("krokiet/ui/popups/popup_search_method_r2.slint",'Build v2.6AL-R14-NAS','Build v2.6AL-R15-NAS')]
changes=[]
for rel,old,new in labels:
    f=root/rel
    t=f.read_text(encoding="utf-8")
    if t.count(old)!=1:sys.exit(f"R15_ABORT unexpected label {rel}")
    changes.append((f,t.replace(old,new,1)))
p.write_text(s,encoding="utf-8")
for f,data in changes:f.write_text(data,encoding="utf-8")
print("R15_TESTS_INSTALLED isolated local SMB availability/fault probes")
