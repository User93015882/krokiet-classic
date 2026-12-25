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
scope_anchor = '                    let skip_remote_probe = v26x_remote_root.as_ref().is_some_and(|root| file_entry.get_path().starts_with(root));\n'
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
        let r21_fast = r21_force_cleanup && r21_profile.as_deref() == Some("fast");
        let r21_exact_matches = std::sync::atomic::AtomicUsize::new(0);
        let r21_normalized_matches = std::sync::atomic::AtomicUsize::new(0);
        let r21_outside = std::sync::atomic::AtomicUsize::new(0);
        let effective_delete_outdated = effective_delete_outdated || r21_force_cleanup;
        if r21_profile_enabled {
            debug!("NAS_DIAG_R21 cache_profile cache={} mode={} forced={} normally_due={}",
                cache_file_name, r21_profile.as_deref().unwrap_or("invalid"), r21_force_cleanup, should_clean);
        }
'''
tail = r'''        if r21_fast {
            let exact = r21_exact_matches.load(std::sync::atomic::Ordering::Relaxed);
            let normalized = r21_normalized_matches.load(std::sync::atomic::Ordering::Relaxed);
            let outside = r21_outside.load(std::sync::atomic::Ordering::Relaxed);
            debug!("NAS_DIAG_R21A cache_scope cache={} exact_matches={} normalized_matches={} outside_scope={} skipped_exists={} exercised={}",
                cache_file_name, exact, normalized, outside,
                v26x_skipped.load(std::sync::atomic::Ordering::Relaxed), exact + normalized > 0);
        }
        if r21_force_cleanup {
            debug!("NAS_DIAG_R21 cache_result cache={} mode={} skipped_exists={} entries_before={} entries_after={} timestamp_unchanged=true",
                cache_file_name, r21_profile.as_deref().unwrap_or("invalid"),
                v26x_skipped.load(std::sync::atomic::Ordering::Relaxed),
                initial_number_of_entries, vec_loaded_entries.len());
        }
        // A profiling run must not advance the ordinary maintenance schedule.
        if effective_delete_outdated && !r21_force_cleanup {
            update_cleaning_timestamp(cache_file_name);
        }'''
scope_replacement = r'''                    let skip_remote_probe = v26x_remote_root.as_ref().is_some_and(|root| {
                        let path = file_entry.get_path();
                        if !r21_fast {
                            return path.starts_with(root);
                        }
                        // R21A: apply only to explicitly verified Fast profile.
                        // Never rewrite cache paths, alter cache hits, or match siblings.
                        let matches = r21_cache_scope_matches(path.as_ref());
                        if matches {
                            if path.starts_with(root) {
                                r21_exact_matches.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                            } else {
                                r21_normalized_matches.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                            }
                        } else {
                            r21_outside.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                        }
                        matches
                    });
'''
for a in (anchor, timestamp, scope_anchor):
    if s.count(a) != 1:
        sys.exit("R21_ABORT unexpected cache source: " + repr(a))
s_new = s.replace(anchor, anchor + addition, 1).replace(timestamp, tail, 1).replace(scope_anchor, scope_replacement, 1)
helper = r'''

// Windows lexical scope only, with no network I/O. Component boundaries
// prevent an Incoming-old sibling from matching the verified root.
#[cfg(target_family = "windows")]
fn r21_cache_scope_matches(path: &std::path::Path) -> bool {
    use std::path::{Component, Prefix};
    let mut parts = path.components();
    let Some(Component::Prefix(prefix)) = parts.next() else { return false; };
    let drive = match prefix.kind() {
        Prefix::Disk(drive) | Prefix::VerbatimDisk(drive) => drive,
        _ => return false,
    };
    if !drive.eq_ignore_ascii_case(&b'W') || parts.next() != Some(Component::RootDir) {
        return false;
    }
    let Some(Component::Normal(folder)) = parts.next() else { return false; };
    if !folder.to_str().is_some_and(|name| name.eq_ignore_ascii_case("Incoming")) {
        return false;
    }
    // Cache entries are files: require a descendant with no parent traversal.
    let Some(Component::Normal(_)) = parts.next() else { return false; };
    parts.all(|component| matches!(component, Component::Normal(_)))
}

#[cfg(not(target_family = "windows"))]
fn r21_cache_scope_matches(_path: &std::path::Path) -> bool {
    false
}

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

    #[cfg(target_family = "windows")]
    #[test]
    fn r21a_cache_scope_is_component_safe() {
        use super::r21_cache_scope_matches as matches;
        for path in [
            r"W:\Incoming\file.bin",
            r"w:\incoming\file.bin",
            r"W:\INCOMING\dir\file.bin",
            r"\\?\W:\Incoming\file.bin",
            r"w:/incoming/sub/file.bin",
        ] {
            assert!(matches(Path::new(path)), "expected scope match: {path}");
        }
        for path in [
            r"W:\Incoming2\file.bin",
            r"W:\Incoming-old\file.bin",
            r"W:\Other\file.bin",
            r"X:\Incoming\file.bin",
            r"W:Incoming\file.bin",
            r"W:\Incoming",
            r"W:\Incoming\..\Other\file.bin",
            r"\\192.168.45.21\data\Incoming\file.bin",
            r"\\?\UNC\server\share\Incoming\file.bin",
        ] {
            assert!(!matches(Path::new(path)), "unexpected scope match: {path}");
        }
    }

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
    changes.append((p, old.replace("Build v2.6AL-R20-NAS", "Build v2.6AL-R21A-NAS", 1)))
for p, content in changes:
    p.write_text(content, encoding="utf-8")
print("R21A_CACHE_PROFILE applied; standard scheduled cleanup preserved")
