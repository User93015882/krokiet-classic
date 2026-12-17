#!/usr/bin/env python3
"""R19: read-only real Synology duplicate-result parity and repeatable timing."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r19-real-nas-benchmark.py czkawka")
root=Path(sys.argv[1])
p=root/"czkawka_core/src/tools/duplicate/core.rs"
s=p.read_text(encoding="utf-8")
if "V26AL_R19_REAL_NAS_BENCHMARK" in s:sys.exit("R19_ABORT already patched")
if "V26AL_R18_SYNOLOGY_PARITY" not in s or "fn v26al_r12_digest(" not in s:
    sys.exit("R19_ABORT R18 and R12 prerequisites missing")
s+=r'''

// V26AL_R19_REAL_NAS_BENCHMARK: full real-world read-only duplicate scan.
// No fixture creation, file modification, deletion, or GUI action.
// Windows host verifies W: points to the expected Synology SMB share.
#[cfg(all(test,target_family="windows"))]
mod v26al_r19_real_nas_benchmark {
    use super::*;
    use crate::common::traits::Search;
    use std::path::{Path,PathBuf};
    use std::sync::{Arc,atomic::AtomicBool};
    use std::time::Instant;
    #[test]
    fn v26al_r19_real_nas_scan() {
        // CI compiles the test without having a Synology mapping. The real
        // launcher must explicitly supply this acknowledgement; a skipped
        // CI test is NEVER reported as a successful real NAS benchmark.
        let Some(ack)=std::env::var_os("KROKIET_R19_ACK") else {
            println!("R19_SKIPPED no verified real NAS source in CI");return;
        };
        assert_eq!(ack, std::ffi::OsStr::new("read-only-verified-synology-data-incoming"),
            "R19 requires explicit Windows-side mapped-share verification");
        let root=PathBuf::from("W:\\Incoming");
        assert!(root.is_dir(),"R19 read-only source is unavailable");
        assert!(!std::fs::symlink_metadata(&root).unwrap().file_type().is_symlink());
        let mode=std::env::var("KROKIET_BENCHMARK_MODE").expect("R19 mode missing");
        assert!(mode=="baseline" || mode=="directory","R19 mode unsupported");
        let v26l=std::env::var_os("KROKIET_V26L_DIRECTORY_ID_ROOT").unwrap_or_default();
        let v26k=std::env::var_os("KROKIET_V26K_DIRECT_FALLBACK_ROOT").unwrap_or_default();
        if mode=="baseline" {
            assert!(v26l.is_empty()&&v26k.is_empty(),"R19 baseline fast path not disabled");
            assert!(std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").unwrap_or_default().is_empty(),
                "R19 baseline single-candidate fast path not disabled");
        }else{
            assert_eq!(Path::new(&v26l),root.as_path(),"R19 fast path root mismatch");
            assert_eq!(Path::new(&v26k),root.as_path(),"R19 direct-fallback root mismatch");
            assert_eq!(std::env::var("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref(),Ok("1"),
                "R19 directory mode missing single-candidate switch");
        }
        assert!(std::env::var_os("KROKIET_V26Q_FAST_ROOT").unwrap_or_default().is_empty());
        assert!(std::env::var_os("KROKIET_V26U_LARGE_DIR_LIST").unwrap_or_default().is_empty());
        let started=Instant::now();
        let params=DuplicateFinderParameters::new(
            CheckingMethod::Hash,HashType::Blake3,false,0,0,true);
        let mut finder=DuplicateFinder::new(params);
        finder.set_included_paths(vec![root]);
        finder.set_recursive_search(true);
        finder.set_minimal_file_size(0);
        finder.set_use_cache(false);
        finder.set_hide_hard_links(true);
        assert!(finder.get_hide_hard_links());
        finder.search(&Arc::new(AtomicBool::new(false)),None);
        let info=finder.get_information();
        let groups:Vec<Vec<String>>=finder.files_with_identical_hashes.values()
            .flat_map(|size_groups|size_groups.iter().map(|entries|{
                entries.iter().map(|entry|{
                    // Normalise casing and Win32/UNC spelling, but preserve
                    // every folder component so exact member identity survives.
                    let path=entry.path.to_string_lossy().replace('/',"\\");
                    let lower=path.to_ascii_lowercase();
                    let prefix=if lower.starts_with("w:\\incoming\\") {
                        "w:\\incoming\\"
                    }else if lower.starts_with("\\\\?\\unc\\192.168.45.21\\data\\incoming\\") {
                        "\\\\?\\unc\\192.168.45.21\\data\\incoming\\"
                    }else if lower.starts_with("\\\\192.168.45.21\\data\\incoming\\") {
                        "\\\\192.168.45.21\\data\\incoming\\"
                    }else{
                        panic!("R19 unexpected duplicate-member path representation (path redacted)");
                    };
                    // Stable relative path; preserve all levels for exact group parity.
                    lower[prefix.len()..].to_string()
                }).collect()
            })).collect();
        let (group_count,members,digest)=v26al_r12_digest(&groups);
        assert_eq!(group_count,info.number_of_groups_by_hash,
            "R19 group count disagrees with DuplicateFinder summary");
        assert_eq!(members.saturating_sub(group_count),info.number_of_duplicated_files_by_hash,
            "R19 extra-copy count disagrees with DuplicateFinder summary");
        assert!(group_count>0&&members>group_count,
            "R19 empty/invalid results: do not treat inaccessible share as parity");
        println!("R19_PASS REAL_NAS_SCAN mode={} groups={} members={} extra_copies={} fingerprint={} elapsed_ms={} no_cache=true read_only=true",
            mode,group_count,members,info.number_of_duplicated_files_by_hash,
            digest,started.elapsed().as_millis());
    }
}
'''
p.write_text(s,encoding="utf-8")
for rel in ["krokiet/ui/main_window.slint","krokiet/ui/screens/about.slint","krokiet/ui/popups/popup_search_method_r2.slint"]:
    f=root/rel
    t=f.read_text(encoding="utf-8")
    old="Build v2.6AL-R18-NAS"
    if t.count(old)!=1:sys.exit("R19_ABORT unexpected GUI version label: "+rel)
    f.write_text(t.replace(old,"Build v2.6AL-R19-NAS"),encoding="utf-8")
print("R19_REAL_NAS_READONLY_TEST_INSTALLED")
