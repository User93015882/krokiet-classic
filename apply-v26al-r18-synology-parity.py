#!/usr/bin/env python3
"""R18: exact duplicate-group membership parity on a disposable Synology SMB fixture."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r18-synology-parity.py czkawka")
root=Path(sys.argv[1])
p=root/"czkawka_core/src/tools/duplicate/core.rs"
s=p.read_text(encoding="utf-8")
if "V26AL_R18_SYNOLOGY_PARITY" in s:sys.exit("R18_ABORT already applied")
if "fn v26al_r12_digest(" not in s:sys.exit("R18_ABORT canonical R12 fingerprint prerequisite absent")
s+=r'''

// V26AL_R18_SYNOLOGY_PARITY: a real duplicate-engine scan with identity
// optimisation disabled/enabled in sequence on the SAME static fixture.
// Only runs on explicit acknowledgement and disposable W:\ root.
#[cfg(all(test,target_family="windows"))]
mod v26al_r18_synology_parity_tests {
    use super::*;
    use crate::common::traits::Search;
    use std::path::{Path,PathBuf};
    use std::sync::{Arc,atomic::AtomicBool};
    use std::collections::BTreeSet;
    #[test]
    fn v26al_r18_synology_exact_membership_parity() {
        let Some(root)=std::env::var_os("KROKIET_R18_FIXTURE_DIR").map(PathBuf::from) else {
            println!("R18_SKIPPED no NAS fixture path provided");return;
        };
        assert_eq!(std::env::var("KROKIET_R18_ACK").as_deref(),
            Ok("verified-data-share-owned-test-folder"));
        assert_eq!(root.parent(),Some(Path::new("W:\\")),
            "R18 requires direct child of verified W: share");
        assert!(root.file_name().unwrap().to_string_lossy().starts_with("Krokiet_R18_Test_"));
        assert!(root.is_dir());
        assert!(!std::fs::symlink_metadata(&root).unwrap().file_type().is_symlink());
        let token=std::env::var("KROKIET_R18_TOKEN").expect("R18 owner token");
        assert_eq!(std::fs::read_to_string(root.join(".krokiet-r18-owned")).unwrap(),token);
        let names=std::fs::read_dir(&root).unwrap().collect::<Result<Vec<_>,_>>().unwrap();
        assert_eq!(names.len(),1001,"fixture must have exactly 1000 files plus owner token");
        let fixture=names.iter().filter(|e|e.file_name().to_string_lossy().starts_with("fixture_")).count();
        assert_eq!(fixture,1000,"fixture count changed");
        // The Windows launcher runs two independent test processes with
        // baseline/directory settings fixed BEFORE either process starts.
        // Never mutate process environment from a running Rust test.
        let mode=std::env::var("KROKIET_BENCHMARK_MODE").expect("R18 mode required");
        assert!(mode=="baseline" || mode=="directory","R18 unsupported scan mode");
        let configured=std::env::var_os("KROKIET_V26L_DIRECTORY_ID_ROOT").unwrap_or_default();
        if mode=="directory" {
            assert_eq!(PathBuf::from(configured),root,
                "R18 directory mode MUST explicitly target the fixture root");
            assert_eq!(std::env::var("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT").as_deref(),Ok("1"));
        }else{
            assert!(configured.is_empty(),"R18 baseline MUST disable directory identity");
            assert!(std::env::var_os("KROKIET_V26K_DIRECT_FALLBACK_ROOT").unwrap_or_default().is_empty(),
                "R18 baseline MUST disable direct identity fallback");
        }
        fn scan(root:&Path, mode:&str)->Vec<Vec<String>> {
            let params=DuplicateFinderParameters::new(
                CheckingMethod::Hash,HashType::Blake3,false,0,0,true);
            let mut finder=DuplicateFinder::new(params);
            finder.set_included_paths(vec![root.to_path_buf()]);
            finder.set_recursive_search(true);
            finder.set_minimal_file_size(0);
            finder.set_use_cache(false);
            finder.set_hide_hard_links(true);
            assert!(finder.get_hide_hard_links());
            finder.search(&Arc::new(AtomicBool::new(false)),None);
            assert_eq!(finder.get_information().number_of_groups_by_hash,20,
                "{mode}: expected exactly 20 duplicate groups");
            assert_eq!(finder.get_information().number_of_duplicated_files_by_hash,180,
                "{mode}: expected 180 extra copies");
            let groups:Vec<Vec<String>>=finder.files_with_identical_hashes.values()
                .flat_map(|size_groups|size_groups.iter().map(|members|
                    members.iter().map(|f|f.path.to_string_lossy().to_string()).collect()))
                .collect();
            let (count,members,digest)=v26al_r12_digest(&groups);
            assert_eq!((count,members),(20,200),
                "{mode}: 20 groups of 10 files expected");
            println!("R18_SCAN mode={} groups={} members={} extra_copies=180 blake3={} no_cache=true",
                mode,count,members,digest);
            groups
        }
        let groups=scan(&root,&mode);
        let digest=v26al_r12_digest(&groups);
        // Independent fixture oracle: known 20 groups, each with exactly
        // fixture_(10*g)..fixture_(10*g+9). No unique file may enter any group.
        // Windows/Synology may return a canonical UNC path rather than the
        // mapped drive spelling used by the fixture creator. Prove every
        // result resolves inside the exact owned folder, then compare exact
        // fixture member filenames. Windows canonical path spellings can
        // differ in ASCII casing on Synology SMB (Krokiet vs krokiet).
        // Validate the canonical parents case-insensitively on Windows,
        // then use verified relative fixture names for parity fingerprinting.
        // Keep the raw R12 path fingerprint as a diagnostic above.
        let canonical_root=std::fs::canonicalize(&root).unwrap();
        let canonical_root_name=canonical_root.to_string_lossy().to_ascii_lowercase();
        let canonical: BTreeSet<Vec<String>>=groups.iter().map(|group|{
            let mut members=Vec::with_capacity(group.len());
            for path in group {
                let p=Path::new(path);
                let parent=p.parent().expect("result file has no parent");
                let canonical_parent=std::fs::canonicalize(parent).unwrap();
                assert_eq!(canonical_parent.to_string_lossy().to_ascii_lowercase(),canonical_root_name,
                    "R18 result outside exact disposable fixture folder");
                let name=p.file_name().unwrap().to_string_lossy().to_ascii_lowercase();
                assert!(name.starts_with("fixture_") && name.ends_with(".dat"),
                    "R18 unexpected file in a duplicate group");
                members.push(name);
            }
            members.sort();
            members
        }).collect();
        assert_eq!(canonical.len(),20,"duplicate groups must be distinct");
        for g in 0..20 {
            let expected:Vec<String>=(g*10..g*10+10).map(|i|
                format!("fixture_{i:04}.dat")).collect();
            assert!(canonical.contains(&expected),
                "expected fixture group {} absent or has incorrect members; scanned_group_members={:?}",
                g,canonical.iter().next());
        }
        // Compare semantically identical group membership across processes,
        // independent of Windows' inconsistent SMB path-capitalisation.
        let normalised_groups:Vec<Vec<String>>=canonical.into_iter().collect();
        let fingerprint=v26al_r12_digest(&normalised_groups);
        assert_eq!((fingerprint.0,fingerprint.1),(20,200));
        println!("R18_PASS FIXTURE_ORACLE mode={} groups=20 members=200 extra_copies=180 fingerprint={} raw_path_fingerprint={} expected_fixture_membership=true",
            mode,fingerprint.2,digest.2);
    }
}
'''
p.write_text(s,encoding="utf-8")
for rel in ["krokiet/ui/main_window.slint","krokiet/ui/screens/about.slint","krokiet/ui/popups/popup_search_method_r2.slint"]:
    file=root/rel
    t=file.read_text(encoding="utf-8")
    old="Build v2.6AL-R17-NAS"
    if t.count(old)!=1:sys.exit("R18_ABORT GUI label mismatch: "+rel)
    file.write_text(t.replace(old,"Build v2.6AL-R18-NAS"),encoding="utf-8")
print("R18_SYNOLOGY_PARITY_COMPILED real scanner; exact group/member oracle")
