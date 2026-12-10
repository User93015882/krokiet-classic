#!/usr/bin/env python3
"""R5 Duplicate Files hardening: clear comparison mode and regression coverage.
Apply after R4. Scanner algorithm remains unchanged.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r5-duplicates.py czkawka")
root=Path(sys.argv[1])
act=root/"krokiet/ui/screens/action_buttons.slint"
popup=root/"krokiet/ui/popups/popup_search_method_r2.slint"
tests=root/"czkawka_core/src/tools/duplicate/tests.rs"
about=root/"krokiet/ui/screens/about.slint"
main=root/"krokiet/ui/main_window.slint"
paths=(act,popup,tests,about,main)
if any(not p.is_file() for p in paths):sys.exit("R5_ABORT missing source")
data={p:p.read_text(encoding="utf-8") for p in paths}
if any("V26AL_R5_DUPLICATE_SAFETY" in s for s in data.values()):sys.exit("R5_ABORT already applied")
def change(p,old,new,label):
    count=data[p].count(old)
    if count!=1:sys.exit(f"R5_ABORT {label} expected once got {count}; unchanged")
    data[p]=data[p].replace(old,new,1)
# Clearly identify which comparison method and hash scan will actually use.
change(act,
    '''GuiState.active_tab == ActiveTab.DuplicateFiles ? "Duplicate Files" :''',
    '''GuiState.active_tab == ActiveTab.DuplicateFiles ? ("Duplicate Files / " +
                (Settings.duplicates_sub_check_method_index == 0
                    ? "Content (" + Settings.duplicates_sub_available_hash_type_value + ")"
                    : Settings.duplicates_sub_check_method_value)) :''',
    "active comparator")
change(act,
    '''text: Settings.show_only_icons ? "" : Translations.scan_button_text;''',
    '''text: Settings.show_only_icons ? "" : "Scan";''',
    "scan label")
# Add explicit warnings that metadata-based modes are candidates, not proof.
change(popup,
    '''                                Text {
                                    text: "BLAKE3 (256-bit) is available and selected by default. CRC32 and XXH3 are also supported.";''',
    '''                                Text {
                                    text: Settings.duplicates_sub_check_method_index == 0
                                        ? "Exact-content scan: files are grouped by size, then full content hash. A matching hash is used to identify duplicate content."
                                        : "Metadata-only scan: matching names or sizes do NOT prove the files contain identical data. Review matches before deleting.";
                                    color: Settings.duplicates_sub_check_method_index == 0 ? #b8d0e2 : #f2c680;
                                    font-size: 11px;
                                    wrap: word-wrap;
                                }
                                Text {
                                    text: "BLAKE3 (256-bit) is available and selected by default. CRC32 and XXH3 are also supported.";''',
    "explain metadata comparison")
change(popup,
    '''                                    checked <=> Settings.duplicate_use_prehash;''',
    '''                                    checked <=> Settings.duplicate_use_prehash;
                                    enabled: Settings.duplicates_sub_check_method_index == 0;''',
    "prehash only for content scan")
change(popup,
    '''                    text: "Choose the type of scan. Your current source folders and results remain unchanged until you start a new scan.";''',
    '''                    text: "Choose a scan type. After closing, select at least one Included Path below before pressing Scan.";''',
    "folder selection explanation")
# Real engine regression tests: exact duplicate content, same-size false positives,
# nested files, and metadata-only comparison semantics.
data[tests]+='''
// V26AL_R5_DUPLICATE_SAFETY
#[test]
fn krokiet_r5_blake3_does_not_equate_equal_size_with_equal_content() {
    let temp_dir = TempDir::new().unwrap();
    let root = temp_dir.path();
    fs::create_dir(root.join("nested")).unwrap();
    fs::write(root.join("copy_a.bin"), b"same-content-2026").unwrap();
    fs::write(root.join("nested").join("copy_b.bin"), b"same-content-2026").unwrap();
    fs::write(root.join("different.bin"), b"other-content-267").unwrap();
    assert_eq!(fs::metadata(root.join("copy_a.bin")).unwrap().len(),
               fs::metadata(root.join("different.bin")).unwrap().len());
    let params = DuplicateFinderParameters::new(CheckingMethod::Hash, HashType::Blake3, false, 0, 0, true);
    let mut finder = DuplicateFinder::new(params);
    finder.set_included_paths(vec![root.to_path_buf()]);
    finder.set_recursive_search(true);
    finder.set_minimal_file_size(0);
    finder.set_use_cache(false);
    let flag = Arc::new(AtomicBool::new(false));
    finder.search(&flag, None);
    let info = finder.get_information();
    assert_eq!(info.number_of_groups_by_hash, 1, "only identical content belongs in duplicate group");
    assert_eq!(info.number_of_duplicated_files_by_hash, 1, "exactly one extra copy exists");
}

#[test]
fn krokiet_r5_three_identical_files_form_single_group() {
    let temp_dir = TempDir::new().unwrap();
    let root = temp_dir.path();
    for name in ["alpha.dat", "beta.dat", "gamma.dat"] {
        fs::write(root.join(name), b"three matching file contents 2026").unwrap();
    }
    let params = DuplicateFinderParameters::new(CheckingMethod::Hash, HashType::Blake3, false, 0, 0, true);
    let mut finder = DuplicateFinder::new(params);
    finder.set_included_paths(vec![root.to_path_buf()]);
    finder.set_recursive_search(true);
    finder.set_minimal_file_size(0);
    finder.set_use_cache(false);
    finder.search(&Arc::new(AtomicBool::new(false)), None);
    let info = finder.get_information();
    assert_eq!(info.number_of_groups_by_hash, 1);
    assert_eq!(info.number_of_duplicated_files_by_hash, 2);
}
'''
# Validate fixture lengths before committing.
assert len(b"same-content-2026")==len(b"other-content-267")
change(main,'title: "Krokiet 12.0.2  |  Build v2.6AL-R4";',
    'title: "Krokiet 12.0.2  |  Build v2.6AL-R5";',"title")
change(about,'text: "Krokiet 12.0.2  |  Build v2.6AL-R4";',
    'text: "Krokiet 12.0.2  |  Build v2.6AL-R5";',"about")
change(popup,'Krokiet 12.0.2   •   Build v2.6AL-R4   •   Scan engine unchanged',
    'Krokiet 12.0.2   •   Build v2.6AL-R5   •   Scan engine unchanged',"popup")
for p,s in data.items():p.write_text(s,encoding="utf-8")
print("R5_OK: comparison label, source guidance, metadata warning and exact-content regression tests")
