#!/usr/bin/env python3
"""R21 opt-in forced cache-maintenance A/B profile; default scan unchanged."""
from pathlib import Path
import sys
if len(sys.argv) != 2:
    sys.exit("Usage: python apply-v26al-r21-cache-profile.py czkawka")
root = Path(sys.argv[1])
cache = root / "czkawka_core/src/common/cache.rs"
s = cache.read_text(encoding="utf-8")
if "NAS_DIAG_R21 cache_profile" in s:
    sys.exit("R21_ABORT already applied")
if s.count("NAS_DIAG_V26X cache_cleanup_remote") != 1:
    sys.exit("R21_ABORT missing V26X")
anchor = '        let v26x_skipped = std::sync::atomic::AtomicUsize::new(0);\n'
timestamp = '        if effective_delete_outdated {\n            update_cleaning_timestamp(cache_file_name);\n        }'
addition = r'''        // R21 test only: exercise both cache maintenance policies on demand.
        // Guard on the verified launcher scope, an R21 run ID, and BLAKE3 cache.
        // Never override a disabled Delete automatically outdated cache setting.
        let r21_profile = std::env::var("KROKIET_R21_CACHE_PROFILE").ok();
        let r21_run_id = std::env::var("KROKIET_BENCHMARK_RUN_ID").ok();
        let r21_directory_root = std::env::var("KROKIET_V26L_DIRECTORY_ID_ROOT").ok();
        let r21_profile_enabled = r21_cache_profile_allowed(
            &cache_file_name, r21_run_id.as_deref(), r21_directory_root.as_deref(),
            r21_profile.as_deref(), v26x_remote_root.as_deref());
        let r21_force_cleanup = r21_profile_enabled && delete_outdated_cache;
        let effective_delete_outdated = effective_delete_outdated || r21_force_cleanup;
        if r21_profile_enabled {
            debug!("NAS_DIAG_R21 cache_profile cache={} mode={} forced={} normally_due={}",
                cache_file_name, r21_profile.as_deref().unwrap_or("invalid"), r21_force_cleanup, should_clean);
        }
'''
tail = r'''        if r21_force_cleanup {
            debug!("NAS_DIAG_R21 cache_result cache={} mode={} skipped_exists={} entries_before={} entries_after={} timestamp_unchanged=true",
                cache_file_name, r21_profile.as_deref().unwrap_or("invalid"),
                v26x_skipped.load(std::sync::atomic::Ordering::Relaxed),
                initial_number_of_entries, vec_loaded_entries.len());
        }
        // A profiling run must not advance the ordinary maintenance schedule.
        if effective_delete_outdated && !r21_force_cleanup {
            update_cleaning_timestamp(cache_file_name);
        }'''
for a in (anchor, timestamp):
    if s.count(a) != 1:
        sys.exit("R21_ABORT unexpected cache source: " + repr(a))
s_new = s.replace(anchor, anchor + addition, 1).replace(timestamp, tail, 1)
helper = r'''
fn r21_cache_profile_allowed(cache: &str, run_id: Option<&str>,
    directory_root: Option<&str>, mode: Option<&str>, skip_root: Option<&std::path::Path>) -> bool {
    cache.starts_with("cache_duplicates_Blake3_")
        && run_id.is_some_and(|value| value.starts_with("R21-"))
        && directory_root == Some(r"W:\Incoming")
        && match mode {
            Some("reference") => skip_root.is_none(),
            Some("fast") => skip_root == Some(std::path::Path::new(r"W:\Incoming")),
            _ => false,
        }
}

#[cfg(test)]
mod r21_cache_profile_tests {
    use super::r21_cache_profile_allowed as allowed;
    use std::path::Path;

    #[test]
    fn r21_profile_requires_explicit_mode_run_and_verified_scope() {
        let cache = "cache_duplicates_Blake3_prehash_120.bin";
        let id = Some("R21-fast-test");
        let root = Some(r"W:\Incoming");
        let skip = Some(Path::new(r"W:\Incoming"));
        assert!(allowed(cache, id, root, Some("fast"), skip));
        assert!(allowed("cache_duplicates_Blake3_120.bin", id, root, Some("reference"), None));
        assert!(!allowed(cache, None, root, Some("fast"), skip));
        assert!(!allowed(cache, Some("R20-test"), root, Some("fast"), skip));
        assert!(!allowed(cache, id, None, Some("fast"), skip));
        assert!(!allowed(cache, id, Some(r"C:\Incoming"), Some("fast"), skip));
        assert!(!allowed(cache, id, root, None, skip));
        assert!(!allowed(cache, id, root, Some("fast"), None));
        assert!(!allowed(cache, id, root, Some("fast"), Some(Path::new(r"W:\Other"))));
        assert!(!allowed(cache, id, root, Some("reference"), skip));
        assert!(!allowed("cache_images.bin", id, root, Some("fast"), skip));
    }
}
'''
s_new += "\n" + helper
changes = [(cache, s_new)]
for name in ("krokiet/ui/main_window.slint", "krokiet/ui/screens/about.slint", "krokiet/ui/popups/popup_search_method_r2.slint"):
    p = root / name
    old = p.read_text(encoding="utf-8")
    if old.count("Build v2.6AL-R20-NAS") != 1:
        sys.exit("R21_ABORT unexpected GUI label " + name)
    changes.append((p, old.replace("Build v2.6AL-R20-NAS", "Build v2.6AL-R21-NAS", 1)))
for p, content in changes:
    p.write_text(content, encoding="utf-8")
print("R21_CACHE_PROFILE applied; standard scheduled cleanup preserved")
