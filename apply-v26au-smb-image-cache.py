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
change(
'''        let effective_delete_outdated = delete_outdated_cache && should_clean;

        vec_loaded_entries = vec_loaded_entries
            .into_par_iter()
            .filter(|file_entry| {
                if !check_func(file_entry) {
                    return false;
                }

                if effective_delete_outdated && !file_entry.get_path().exists() {
                    return false;
                }

                true
            })
            .collect();''',
'''        let effective_delete_outdated = delete_outdated_cache && should_clean;
        let avoided_probes = std::sync::atomic::AtomicUsize::new(0);
        let performed_probes = std::sync::atomic::AtomicUsize::new(0);

        vec_loaded_entries = vec_loaded_entries
            .into_par_iter()
            .filter(|file_entry| {
                // Reject changed size/mtime even if path was discovered.
                if !check_func(file_entry) {
                    return false;
                }

                if effective_delete_outdated {
                    if already_seen_in_scan(file_entry) {
                        avoided_probes.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                    } else {
                        performed_probes.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                        if !file_entry.get_path().exists() {
                            return false;
                        }
                    }
                }

                true
            })
            .collect();

        if cache_file_name.starts_with("cache_similar_images_") {
            log::info!(
                "NAS_DIAG_V26AU image_cache_validation cleanup={} reuse_traversal={} disk_exists_checks={} entries_before={} entries_after={}",
                effective_delete_outdated,
                avoided_probes.load(std::sync::atomic::Ordering::Relaxed),
                performed_probes.load(std::sync::atomic::Ordering::Relaxed),
                initial_number_of_entries,
                vec_loaded_entries.len()
            );
        }''',
"cache cleanup logic")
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
