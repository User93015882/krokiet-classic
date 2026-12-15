#!/usr/bin/env python3
"""v2.6AL-R10 NAS benchmark candidate: distinctly labelled and parity-tested.

Do not alter identity algorithms, checksum implementation or defaults.
Experimental fast paths are enabled ONLY by the explicit launchers.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r10-nas-candidate.py czkawka")
root=Path(sys.argv[1])
paths={
    "main":root/"krokiet/ui/main_window.slint",
    "about":root/"krokiet/ui/screens/about.slint",
    "popup":root/"krokiet/ui/popups/popup_search_method_r2.slint",
    "module":root/"czkawka_core/src/tools/duplicate/mod.rs",
}
if any(not p.is_file() for p in paths.values()):sys.exit("R10_ABORT missing source")
data={k:p.read_text(encoding="utf-8") for k,p in paths.items()}
if any("V26AL_R10_NAS_PARITY" in s for s in data.values()):sys.exit("R10_ABORT already applied")
def one(key,old,new,label):
    n=data[key].count(old)
    if n!=1:sys.exit(f"R10_ABORT {label} occurrence count {n} (expected 1); no changes")
    data[key]=data[key].replace(old,new,1)
one("main",'title: "Krokiet 12.0.2  |  Build v2.6AL-R9";',
    'title: "Krokiet 12.0.2  |  Build v2.6AL-R10-NAS";',"title")
one("about",'text: "Krokiet 12.0.2  |  Build v2.6AL-R9";',
    'text: "Krokiet 12.0.2  |  Build v2.6AL-R10-NAS";',"about")
one("popup",'Krokiet 12.0.2   •   Build v2.6AL-R9   •   Scan engine unchanged',
    'Krokiet 12.0.2   •   Build v2.6AL-R10-NAS   •   Scan engine unchanged',"popup")
if "fn v26i_windows_file_identity(path: &Path)" not in data["module"] or "mod v26l_directory_ids" not in data["module"]:
    sys.exit("R10_ABORT identity APIs not found")
data["module"]+=r'''
// V26AL_R10_NAS_PARITY: validate Win32 directory entry identity against
// independent per-file Win32 lookup. Never runs against user/NAS data.
#[cfg(all(test, target_family = "windows"))]
mod v26al_r10_nas_parity_tests {
    use super::*;
    use std::fs;
    use tempfile::TempDir;

    #[test]
    fn directory_identity_matches_file_identity_including_true_hardlinks() {
        let tmp = TempDir::new().expect("temporary NTFS test directory");
        let base = tmp.path();
        let original = base.join("original.dat");
        let linked = base.join("linked.dat");
        let independent = base.join("independent.dat");
        fs::write(&original, b"same bytes for all three files").unwrap();
        fs::write(&independent, b"same bytes for all three files").unwrap();
        fs::hard_link(&original, &linked).expect("Windows hard link fixture");

        let original_id = v26i_windows_file_identity(&original).unwrap().unwrap();
        let linked_id = v26i_windows_file_identity(&linked).unwrap().unwrap();
        let independent_id = v26i_windows_file_identity(&independent).unwrap().unwrap();
        assert_eq!(original_id, linked_id, "hard linked paths share identity");
        assert_ne!(original_id, independent_id, "same bytes do not imply hard link");

        let (volume, entries) = v26l_directory_ids::enumerate(base)
            .expect("directory identity enumeration must work on NTFS fixture");
        for (filename, expected) in [
            ("original.dat", original_id),
            ("linked.dat", linked_id),
            ("independent.dat", independent_id)
        ] {
            assert_eq!(volume, expected.0, "volume mismatch for {filename}");
            let seen = *entries.get(std::ffi::OsStr::new(filename))
                .unwrap_or_else(|| panic!("missing directory identity for {filename}"));
            assert_eq!(seen, expected.1, "file ID mismatch for {filename}");
        }
    }
}
'''
for key,path in paths.items():path.write_text(data[key],encoding="utf-8")
print("R10_NAS_OK: labelled candidate; Win32 hardlink and directory-identity parity regression installed")
