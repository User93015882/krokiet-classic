#!/usr/bin/env python3
"""v2.6AU — NAS-safe Similar Images cache cleaning.

Existing traversal is authoritative for presence+metadata of *matching*
in-scope image entries, so do not repeat SMB Path::exists() on those.
Cache entries absent from traversal still receive existing disk-cleaning
behaviour. Size/date mismatches are rejected BEFORE any presence shortcut.
Only Similar Images cache filenames are optimised.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26au-smb-image-cache.py czkawka")
p=Path(sys.argv[1])/"czkawka_core/src/common/cache.rs"
if not p.is_file():sys.exit("V26AU_ABORT: cache.rs missing")
s=p.read_text(encoding="utf-8")
if "V26AU_SMB_CACHE" in s:sys.exit("V26AU_ABORT: already applied")
def change(old,new,name,expected=1):
    global s
    hits=s.count(old)
    if hits!=expected:sys.exit(f"V26AU_ABORT: {name}: expected {expected} anchor(s); found {hits}; unchanged")
    s=s.replace(old,new,1)
# Already present in the fully completed directory traversal; the cache
# path key and both metadata fields match. No additional filesystem calls.
change(
'''    let (text_messages, vec_loaded_cache) = load_cache_from_file_generalized(cache_file_name, delete_outdated_cache, check_file);
    let Some(vec_loaded_entries) = vec_loaded_cache else {''',
'''    // V26AU_SMB_CACHE: a successful traversal already verified these paths
    // and their metadata. Keep this scoped to Similar Images until tested.
    let enable_scan_presence = cache_file_name.starts_with("cache_similar_images_");
    let already_seen_in_scan = |entry: &T| {
        enable_scan_presence && used_files.contains_key(entry.get_path().to_string_lossy().as_ref())
    };
    let (text_messages, vec_loaded_cache) =
        load_cache_from_file_generalized(cache_file_name, delete_outdated_cache, check_file, already_seen_in_scan);
    let Some(vec_loaded_entries) = vec_loaded_cache else {''',
"by-path signature",expected=2)
change(
'''    let (text_messages, vec_loaded_cache) = load_cache_from_file_generalized(cache_file_name, delete_outdated_cache, check_file);
    let Some(vec_loaded_entries) = vec_loaded_cache else {''',
'''    // Do not alter duplicate-by-size and BLAKE3 cache validation.
    let (text_messages, vec_loaded_cache) =
        load_cache_from_file_generalized(cache_file_name, delete_outdated_cache, check_file, |_entry: &T| false);
    let Some(vec_loaded_entries) = vec_loaded_cache else {''',
"by-size signature")
change(
'''fn load_cache_from_file_generalized<T, F>(cache_file_name: &str, delete_outdated_cache: bool, check_func: F) -> (Messages, Option<Vec<T>>)
where
    for<'a> T: Deserialize<'a> + ResultEntry + Sized + Send + Sync + Clone,
    F: Fn(&T) -> bool + Send + Sync,
{''',
'''fn load_cache_from_file_generalized<T, F, G>(
    cache_file_name: &str,
    delete_outdated_cache: bool,
    check_func: F,
    already_seen_in_scan: G,
) -> (Messages, Option<Vec<T>>)
where
    for<'a> T: Deserialize<'a> + ResultEntry + Sized + Send + Sync + Clone,
    F: Fn(&T) -> bool + Send + Sync,
    G: Fn(&T) -> bool + Send + Sync,
{''',
"generic loader signature")
# Integrate with the already-applied v26X cleanup, preserving its opt-in
# BLAKE3-only remote probe shortcut; V26AU affects Similar Images only.
change(
'''        let v26x_skipped = std::sync::atomic::AtomicUsize::new(0);
''',
'''        let v26x_skipped = std::sync::atomic::AtomicUsize::new(0);
        let v26au_reused = std::sync::atomic::AtomicUsize::new(0);
        let v26au_disk_checks = std::sync::atomic::AtomicUsize::new(0);
''',
"v26X counters anchor")
change(
'''                if effective_delete_outdated {
                    let skip_remote_probe = v26x_remote_root.as_ref().is_some_and(|root| file_entry.get_path().starts_with(root));
                    if skip_remote_probe {
                        v26x_skipped.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                    } else if !file_entry.get_path().exists() {
                        return false;
                    }
                }
''',
'''                if effective_delete_outdated {
                    // V26AU_SMB_CACHE: successful traversal already verified
                    // the same path; check_func above enforces size/mtime.
                    if already_seen_in_scan(file_entry) {
                        v26au_reused.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                    } else {
                        // Unchanged v26X opt-in duplicate cache behaviour.
                        let skip_remote_probe = v26x_remote_root.as_ref().is_some_and(|root| file_entry.get_path().starts_with(root));
                        if skip_remote_probe {
                            v26x_skipped.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                        } else {
                            if cache_file_name.starts_with("cache_similar_images_") {
                                v26au_disk_checks.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                            }
                            if !file_entry.get_path().exists() {
                                return false;
                            }
                        }
                    }
                }
''',
"existing v26X cleanup branch")
change(
'''        if effective_delete_outdated && v26x_remote_root.is_some() {
''',
'''        if cache_file_name.starts_with("cache_similar_images_") {
            log::info!(
                "NAS_DIAG_V26AU image_cache_validation cleanup={} reuse_traversal={} disk_exists_checks={} entries_before={} entries_after={}",
                effective_delete_outdated,
                v26au_reused.load(std::sync::atomic::Ordering::Relaxed),
                v26au_disk_checks.load(std::sync::atomic::Ordering::Relaxed),
                initial_number_of_entries,
                vec_loaded_entries.len()
            );
        }
        if effective_delete_outdated && v26x_remote_root.is_some() {
''',
"existing v26X diagnostics anchor")
# Add tests directly inside cache module test suite to cover the entire loader.
anchor='''    #[test]
    fn test_extract_loaded_cache() {'''
tests=r'''    // V26AU_SMB_CACHE: simulate the completed in-scope traversal and
    // actual cache-file round-trip. No network or destructive operations.
    #[test]
    fn v26au_image_cache_uses_traversal_and_rejects_changed_metadata() {
        setup_cache_path();
        let dir = TempDir::new().unwrap();
        let file = dir.path().join("existing.png");
        fs::write(&file, b"safe-image-fixture").unwrap();
        let meta = fs::metadata(&file).unwrap();
        let mtime = meta.modified().unwrap().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs();
        let path = file.to_string_lossy().into_owned();
        let cache_name = format!("cache_similar_images_v26au_{}_metadata", std::process::id());
        let mut old = BTreeMap::new();
        old.insert(path.clone(), TestEntry::new(&path, meta.len(), mtime, 42));
        save_cache_to_file_generalized(&cache_name, &old, false, 0);

        let (messages, retained) = load_cache_from_file_generalized_by_path::<TestEntry>(&cache_name, true, &old);
        assert!(messages.errors.is_empty());
        assert_eq!(retained.unwrap().len(), 1);

        let mut changed = BTreeMap::new();
        changed.insert(path.clone(), TestEntry::new(&path, meta.len() + 1, mtime, 7));
        let (_, invalidated) = load_cache_from_file_generalized_by_path::<TestEntry>(&cache_name, true, &changed);
        assert_eq!(invalidated.unwrap().len(), 0);
    }

    #[test]
    fn v26au_image_cache_cleans_paths_absent_from_traversal() {
        setup_cache_path();
        let dir = TempDir::new().unwrap();
        let missing = dir.path().join("deleted-image.png");
        let name = missing.to_string_lossy().into_owned();
        let cache_name = format!("cache_similar_images_v26au_{}_missing", std::process::id());
        let mut old = BTreeMap::new();
        old.insert(name.clone(), TestEntry::new(&name, 10, 123, 1));
        save_cache_to_file_generalized(&cache_name, &old, false, 0);
        let scanned = BTreeMap::new();
        let (_, retained) = load_cache_from_file_generalized_by_path::<TestEntry>(&cache_name, true, &scanned);
        assert!(retained.unwrap().is_empty(), "deleted/out-of-scope entries must not survive scheduled cleaning");
    }

'''
change(anchor,tests+anchor,"Rust regression tests")
p.write_text(s,encoding="utf-8")
print("V26AU_OK: similar image traversal-based cache validation; by-size cache untouched; tests added")
