#!/usr/bin/env python3
"""R13: add self-contained NAS fixture integration test to Windows test binary.
No behaviour changes to shipped GUI. Fail closed on unknown source.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r13-smb-tests.py czkawka")
root=Path(sys.argv[1])
p=root/"czkawka_core/src/tools/duplicate/tests.rs"
s=p.read_text(encoding="utf-8")
if "V26AL_R13_SMB_INTEGRATION" in s:sys.exit("R13_ABORT already applied")
if "fn test_find_duplicates_by_hash()" not in s:sys.exit("R13_ABORT unexpected test file")
s+=r'''

// V26AL_R13_SMB_INTEGRATION: execute only when launched with an explicit
// drive-scoped fixture root. No real user files are read, modified or deleted.
// TempDir owns and deletes only its randomly named child of the approved root.
#[cfg(target_family = "windows")]
#[test]
fn v26al_r13_smb_fixture_test() {
    use std::path::PathBuf;
    use crate::common::traits::Search;
    let Some(base) = std::env::var_os("KROKIET_R13_FIXTURE_PARENT").map(PathBuf::from) else {
        println!("R13_SKIPPED no explicit fixture parent");
        return;
    };
    // Restrict this harness to an explicitly selected mapped Windows drive.
    // Caller must also explicitly set the run acknowledgement.
    assert_eq!(std::env::var("KROKIET_R13_ACK").as_deref(), Ok("disposable-fixtures-only"));
    assert!(base.is_absolute() && base.components().count() >= 2, "must be an absolute subdirectory");
    assert!(base.exists() && base.is_dir(), "fixture parent unavailable");
    assert!(!fs::symlink_metadata(&base).unwrap().file_type().is_symlink(), "reparse/symlink parent not accepted");
    let tmp = tempfile::Builder::new().prefix("krokiet-r13-fixtures-")
        .tempdir_in(&base).expect("create isolated temporary test directory");
    let dir = tmp.path();
    let a = dir.join("same_a.dat");
    let b = dir.join("same_b.dat");
    let c = dir.join("different.dat");
    let link = dir.join("real_hardlink.dat");
    fs::write(&a, b"R13 duplicate bytes 2026 - content A").unwrap();
    fs::write(&b, b"R13 duplicate bytes 2026 - content A").unwrap();
    fs::write(&c, b"R13 different bytes 2026 - content B").unwrap();
    assert_eq!(fs::metadata(&a).unwrap().len(), fs::metadata(&c).unwrap().len(),
        "fixture requires same-size different-content");
    let hardlink_created = match fs::hard_link(&a, &link) {
        Ok(()) => true,
        Err(e) => {
            println!("R13_HARDLINK_UNSUPPORTED: {e} -- cannot pass hardlink coverage for this SMB server");
            false
        }
    };
    let params = DuplicateFinderParameters::new(
        CheckingMethod::Hash, HashType::Blake3, false, 0, 0, true);
    let mut finder = DuplicateFinder::new(params);
    finder.set_included_paths(vec![dir.to_path_buf()]);
    finder.set_recursive_search(true);
    finder.set_minimal_file_size(0);
    finder.set_use_cache(false);
    // R13_FIX: hard-link exclusion is disabled by default in CommonToolData.
    finder.set_hide_hard_links(true);
    assert!(finder.get_hide_hard_links(), "hard-link exclusion must be active");
    finder.search(&Arc::new(AtomicBool::new(false)), None);
    let result = finder.get_information();
    assert_eq!(result.number_of_groups_by_hash, 1,
        "equal-size different-content must not become a duplicate");
    assert_eq!(result.number_of_duplicated_files_by_hash, 1,
        "exact duplicate must be detected and real hardlink must be excluded");
    println!("R13_PASS mode={} groups=1 extra_copies=1 hardlink_created={} no_cache=true",
        std::env::var("KROKIET_BENCHMARK_MODE").unwrap_or_default(), hardlink_created);

    // Revalidation after deletion/recreation and changed bytes: controlled
    // sequential mutation, NOT a genuine concurrent-enumeration race.
    fs::write(&b, b"R13 different bytes 2026 - content B").unwrap();
    let mut second = DuplicateFinder::new(DuplicateFinderParameters::new(
        CheckingMethod::Hash, HashType::Blake3, false, 0, 0, true));
    second.set_included_paths(vec![dir.to_path_buf()]);
    second.set_recursive_search(true);
    second.set_minimal_file_size(0);
    second.set_use_cache(false);
    second.set_hide_hard_links(true);
    assert!(second.get_hide_hard_links(), "hard-link exclusion must remain active");
    second.search(&Arc::new(AtomicBool::new(false)), None);
    assert_eq!(second.get_information().number_of_groups_by_hash, usize::from(hardlink_created) * 0,
        "sequentially modified files must not reuse old duplicate results");
    println!("R13_PASS sequential_content_modification_scan no_cache=true");
}
'''
# Correct second scan: b and c have same content only if deliberately written
# with different byte literals? The test above sets b exactly c -> should be one
# group. Instead make b unique, keeping same length.
s=s.replace('fs::write(&b, b"R13 different bytes 2026 - content B").unwrap();','fs::write(&b, b"R13 distinct! bytes 2026 - content C").unwrap();')
# Label the R13 validation package distinctly from the R12 release candidate.
ui_replacements = [
    ("krokiet/ui/main_window.slint", 'Build v2.6AL-R12-NAS', 'Build v2.6AL-R13-NAS'),
    ("krokiet/ui/screens/about.slint", 'Build v2.6AL-R12-NAS', 'Build v2.6AL-R13-NAS'),
    ("krokiet/ui/popups/popup_search_method_r2.slint", 'Build v2.6AL-R12-NAS', 'Build v2.6AL-R13-NAS'),
]
changes = []
for relative, old, new in ui_replacements:
    f = root/relative
    if not f.is_file():sys.exit("R13_ABORT missing UI file "+relative)
    data = f.read_text(encoding="utf-8")
    if data.count(old) != 1:sys.exit("R13_ABORT version label mismatch "+relative)
    changes.append((f,data.replace(old,new,1)))
p.write_text(s,encoding="utf-8")
for f,data in changes:f.write_text(data,encoding="utf-8")
print("R13_SMB_TESTS_OK: integrated real duplicate engine and temporary fixtures")
