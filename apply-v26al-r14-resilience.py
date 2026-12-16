#!/usr/bin/env python3
"""R14: deterministic missing-path/renamed-parent identity fail-safe tests.
Additive tests only. No changes to production identity algorithm or defaults.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r14-resilience.py czkawka")
root=Path(sys.argv[1])
p=root/"czkawka_core/src/tools/duplicate/tests.rs"
s=p.read_text(encoding="utf-8")
if "V26AL_R14_RESILIENCE" in s:sys.exit("R14_ABORT already applied")
if "V26AL_R13_SMB_INTEGRATION" not in s:sys.exit("R14_ABORT missing R13 prerequisite")
s+=r'''

// V26AL_R14_RESILIENCE: deterministic fault simulations on disposable files.
// Missing paths/renamed parents exercise conservative identity fallbacks.
// They do NOT represent actual SMB disconnect, ACL denial or live race proof.
#[cfg(target_family = "windows")]
#[test]
fn v26al_r14_identity_missing_file_is_not_silently_discarded() {
    use crate::common::model::FileEntry;
    use crate::tools::duplicate::{filter_hard_links_profiled, V26MDirectoryCache};
    let tmp = if let Some(parent) = std::env::var_os("KROKIET_R13_FIXTURE_PARENT") {
        assert_eq!(std::env::var("KROKIET_R13_ACK").as_deref(), Ok("disposable-fixtures-only"));
        tempfile::Builder::new().prefix("krokiet-r14-resilience-")
            .tempdir_in(std::path::PathBuf::from(parent)).unwrap()
    } else {
        tempfile::TempDir::new().unwrap()
    };
    let good = tmp.path().join("good.dat");
    let absent = tmp.path().join("absent.dat");
    fs::write(&good, b"R14 synthetic file").unwrap();
    fs::write(&absent, b"R14 synthetic file").unwrap();
    let size = fs::metadata(&good).unwrap().len();
    let entries = vec![good.clone(), absent.clone()].into_iter().map(|path|
        FileEntry { path, size, modified_date: 1 }).collect();
    fs::remove_file(&absent).unwrap();
    let cache = V26MDirectoryCache::default();
    let (retained, _probe) = filter_hard_links_profiled(entries, &cache);
    assert_eq!(retained.len(), 2, "unknown file identities must not be silently dropped");
    println!("R14_PASS missing_file_retained count=2");
}

#[cfg(target_family = "windows")]
#[test]
fn v26al_r14_identity_unavailable_parent_is_not_silently_discarded() {
    use crate::common::model::FileEntry;
    use crate::tools::duplicate::{filter_hard_links_profiled, V26MDirectoryCache};
    let tmp = if let Some(parent) = std::env::var_os("KROKIET_R13_FIXTURE_PARENT") {
        assert_eq!(std::env::var("KROKIET_R13_ACK").as_deref(), Ok("disposable-fixtures-only"));
        tempfile::Builder::new().prefix("krokiet-r14-resilience-")
            .tempdir_in(std::path::PathBuf::from(parent)).unwrap()
    } else {
        tempfile::TempDir::new().unwrap()
    };
    let folder = tmp.path().join("original_parent");
    let renamed = tmp.path().join("renamed_parent");
    fs::create_dir(&folder).unwrap();
    let a = folder.join("a.dat");
    let b = folder.join("b.dat");
    fs::write(&a, b"R14 fixture").unwrap();
    fs::write(&b, b"R14 fixture").unwrap();
    let size = fs::metadata(&a).unwrap().len();
    let entries = vec![a,b].into_iter().map(|path|
        FileEntry { path, size, modified_date: 1 }).collect();
    fs::rename(&folder, &renamed).unwrap();
    let (retained, _probe) = filter_hard_links_profiled(entries, &V26MDirectoryCache::default());
    assert_eq!(retained.len(), 2, "unavailable directory must never discard unknown candidates");
    println!("R14_PASS unavailable_parent_retained count=2");
}

#[cfg(target_family = "windows")]
#[test]
fn v26al_r14_scan_after_delete_and_recreate_has_no_stale_duplicate() {
    use crate::common::traits::Search;
    let tmp = if let Some(parent) = std::env::var_os("KROKIET_R13_FIXTURE_PARENT") {
        assert_eq!(std::env::var("KROKIET_R13_ACK").as_deref(), Ok("disposable-fixtures-only"));
        tempfile::Builder::new().prefix("krokiet-r14-resilience-")
            .tempdir_in(std::path::PathBuf::from(parent)).unwrap()
    } else {
        tempfile::TempDir::new().unwrap()
    };
    let a = tmp.path().join("a.dat");
    let b = tmp.path().join("b.dat");
    fs::write(&a, b"same-for-first-scan").unwrap();
    fs::write(&b, b"same-for-first-scan").unwrap();
    fn scan(root: &std::path::Path) -> usize {
        let params=DuplicateFinderParameters::new(CheckingMethod::Hash, HashType::Blake3, false, 0, 0, true);
        let mut finder = DuplicateFinder::new(params);
        finder.set_included_paths(vec![root.to_path_buf()]);
        finder.set_minimal_file_size(0);
        finder.set_recursive_search(true);
        finder.set_use_cache(false);
        finder.set_hide_hard_links(true);
        finder.search(&Arc::new(AtomicBool::new(false)), None);
        finder.get_information().number_of_groups_by_hash
    }
    assert_eq!(scan(tmp.path()), 1);
    fs::remove_file(&b).unwrap();
    fs::write(&b, b"different-after-reuse").unwrap();
    assert_eq!(scan(tmp.path()), 0, "replacement must not retain stale duplicate group");
    println!("R14_PASS replacement_no_stale_result no_cache=true");
}
'''
# Assert in the isolated fixture code that our known reference is present.
# (No real user files are modified by these tests.)
p.write_text(s,encoding="utf-8")
labels=[
("krokiet/ui/main_window.slint",'Build v2.6AL-R13-NAS','Build v2.6AL-R14-NAS'),
("krokiet/ui/screens/about.slint",'Build v2.6AL-R13-NAS','Build v2.6AL-R14-NAS'),
("krokiet/ui/popups/popup_search_method_r2.slint",'Build v2.6AL-R13-NAS','Build v2.6AL-R14-NAS')
]
for rel,old,new in labels:
    file=root/rel
    txt=file.read_text(encoding="utf-8")
    if txt.count(old)!=1:sys.exit(f"R14_ABORT unexpected UI label: {rel}")
    file.write_text(txt.replace(old,new,1),encoding="utf-8")
print("R14_TESTS_INSTALLED missing identity, renamed directory, replaced content")
