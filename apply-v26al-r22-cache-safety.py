#!/usr/bin/env python3
"""R22 adds a test-only exact-membership oracle for the unchanged R21A engine."""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    sys.exit("Usage: python apply-v26al-r22-cache-safety.py czkawka")
root = Path(sys.argv[1])
core = root / "czkawka_core/src/tools/duplicate/core.rs"
cache = root / "czkawka_core/src/common/cache.rs"
source = core.read_text(encoding="utf-8")
if "V26AL_R22_CACHE_SAFETY" in source or "fn v26al_r12_digest(" not in source:
    sys.exit("R22_ABORT missing parity prerequisite or already applied")
if "NAS_DIAG_R21A cache_scope" not in cache.read_text(encoding="utf-8"):
    sys.exit("R22_ABORT R21A cache profile prerequisite missing")
test = r'''

// V26AL_R22_CACHE_SAFETY: only compiled into the Rust Windows test executable.
// The regular Krokiet scanner and cache policies are NOT changed.
#[cfg(all(test, target_family = "windows"))]
mod v26al_r22_cache_safety_tests {
    use super::*;
    use crate::common::config_cache_path::set_config_cache_path_test;
    use crate::common::logger::{filtering_messages, setup_logger};
    use crate::common::tool_data::DeleteMethod;
    use crate::common::traits::Search;
    use std::collections::BTreeSet;
    use std::os::windows::fs::MetadataExt;
    use std::path::{Path, PathBuf};

    const BYTES: u64 = 524_288;
    const IN_BASE: &str = r"W:\Incoming";
    const W_BASE: &str = "W:\\";
    const MARKER: &str = ".krokiet-r22-owned";

    fn env(name: &str) -> String {
        std::env::var(name).unwrap_or_else(|_| panic!("R22 missing {name}"))
    }

    fn regular_dir(path: &Path) {
        let m = std::fs::symlink_metadata(path).expect("R22 required directory missing");
        assert!(m.is_dir() && m.file_attributes() & 0x400 == 0,
                "R22 unexpected non-directory/reparse point");
    }

    fn owned(dir: &Path, token: &str) {
        regular_dir(dir);
        let marker = dir.join(MARKER);
        let m = std::fs::symlink_metadata(&marker).expect("R22 ownership marker missing");
        assert!(m.is_file() && m.file_attributes() & 0x400 == 0);
        assert_eq!(std::fs::read_to_string(marker).unwrap(), token);
    }

    fn groups_for(case: &str) -> BTreeSet<Vec<String>> {
        let raw: Vec<Vec<&str>> = match case {
            "seed" => vec![vec!["in/a1.dat","in/a2.dat","in/a3.dat"],vec!["in/b1.dat","in/b2.dat"],vec!["in/c1.dat","in/c2.dat"],vec!["in/r1.dat","in/r2.dat"],vec!["out/o1.dat","out/o2.dat"]],
            "warm" => vec![vec!["in/a1.dat","in/a2.dat","in/a3.dat"],vec!["in/b1.dat","in/b2.dat"],vec!["in/c1.dat","in/c2.dat"],vec!["in/r1.dat","in/r2.dat"]],
            "deleted" => vec![vec!["in/a1.dat","in/a2.dat"],vec!["in/b1.dat","in/b2.dat"],vec!["in/c1.dat","in/c2.dat"],vec!["in/r1.dat","in/r2.dat"]],
            "renamed" => vec![vec!["in/a1.dat","in/a2.dat"],vec!["in/b1.dat","in/b2.dat"],vec!["in/c1.dat","in/c2.dat"],vec!["in/r1.dat","in/r3.dat"]],
            "modified" => vec![vec!["in/a1.dat","in/a2.dat"],vec!["in/b2.dat","in/c1.dat","in/c2.dat"],vec!["in/r1.dat","in/r3.dat"]],
            "added" | "outside" | "reconnected" => vec![vec!["in/a1.dat","in/a2.dat"],vec!["in/b1.dat","in/b3.dat"],vec!["in/b2.dat","in/c1.dat","in/c2.dat"],vec!["in/r1.dat","in/r3.dat"]],
            "unavailable" => vec![],
            _ => panic!("R22 unknown case"),
        };
        raw.into_iter().map(|group| {
            let mut members: Vec<String> = group.into_iter().map(str::to_owned).collect();
            members.sort();
            members
        }).collect()
    }

    #[test]
    fn v26al_r22_oracle_distinguishes_renames_and_same_size_modification() {
        assert_eq!(groups_for("warm").len(), 4);
        assert_eq!(groups_for("seed").len(), 5);
        assert_ne!(groups_for("deleted"), groups_for("renamed"));
        assert_ne!(groups_for("renamed"), groups_for("modified"));
        assert!(groups_for("unavailable").is_empty());
        assert_eq!(groups_for("outside"), groups_for("reconnected"));
    }

    fn canonical_parent(path: &Path) -> String {
        std::fs::canonicalize(path).expect("R22 cannot canonicalize fixture directory")
            .to_string_lossy().to_ascii_lowercase()
    }

    fn member_name(path: &Path, inside: &str, outside: &str) -> String {
        let parent = canonical_parent(path.parent().expect("R22 cache/result missing parent"));
        let prefix = if parent == inside {"in"} else if parent == outside {"out"}
                     else {panic!("R22 unexpected result/cache path outside owned fixtures")};
        let name = path.file_name().unwrap().to_string_lossy().to_ascii_lowercase();
        assert!(name.ends_with(".dat"), "R22 non-fixture member");
        format!("{prefix}/{name}")
    }

    // JSON is emitted by the real cache writer. It is test-only, local and
    // inspected independently to distinguish retained stale records from results.
    fn cache_names(cache: &Path, prehash: bool, inside: &str, outside: &str) -> BTreeSet<String> {
        let name = get_duplicate_cache_file(HashType::Blake3, prehash).replace(".bin", ".json");
        let rows: Vec<DuplicateEntry> = serde_json::from_reader(
            std::fs::File::open(cache.join(name)).expect("R22 missing fixture cache JSON")
        ).expect("R22 invalid fixture cache JSON");
        rows.iter().map(|row| member_name(&row.path, inside, outside)).collect()
    }

    #[test]
    fn v26al_r22_run_owned_fixture_case() {
        let Some(nonce) = std::env::var_os("KROKIET_R22_NONCE") else {
            println!("R22_SKIPPED no owned NAS fixture supplied");
            return;
        };
        let nonce = nonce.to_str().expect("R22 non-ASCII fixture identifier");
        assert!(nonce.len() == 32 && nonce.bytes().all(|b| b.is_ascii_hexdigit()));
        assert_eq!(env("KROKIET_R22_ACK"), "verified-synology-owned-fixtures-only");
        let token = env("KROKIET_R22_TOKEN");
        assert!(token.len() == 32 && token.bytes().all(|b| b.is_ascii_hexdigit()));
        let case = env("KROKIET_R22_CASE");
        let mode = env("KROKIET_R21_CACHE_PROFILE");
        assert!(mode == "reference" || mode == "fast");
        assert!(env("KROKIET_BENCHMARK_RUN_ID").starts_with("R21-R22-"));
        assert_eq!(env("KROKIET_V26L_DIRECTORY_ID_ROOT"), IN_BASE);
        assert_eq!(env("KROKIET_V26K_DIRECT_FALLBACK_ROOT"), IN_BASE);
        if mode == "fast" {
            assert_eq!(env("KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT"), IN_BASE);
        } else {
            assert!(std::env::var_os("KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT").is_none());
        }
        regular_dir(Path::new(IN_BASE));
        let root = Path::new(IN_BASE).join(format!("Krokiet_R22_Test_{nonce}"));
        let offline = Path::new(IN_BASE).join(format!("Krokiet_R22_Test_{nonce}_offline"));
        let outside = Path::new(W_BASE).join(format!("Incoming_R22_Test_{nonce}"));
        owned(&outside, &token);
        if case == "unavailable" {
            assert!(!root.exists(), "R22 unavailable fixture still accessible");
            owned(&offline, &token);
        } else {
            owned(&root, &token);
            assert!(!offline.exists(), "R22 unexpected offline folder");
        }

        // Every invocation is a fresh Rust test process with separate local config/cache.
        // Test-only initializer bypasses any production default folder.
        let cache = PathBuf::from(env("KROKIET_R22_CACHE"));
        let config = PathBuf::from(env("KROKIET_R22_CONFIG"));
        regular_dir(&cache);
        regular_dir(&config);
        assert_ne!(cache, config);
        set_config_cache_path_test(cache.clone(), config);
        let effective = crate::common::config_cache_path::get_config_cache_path().unwrap();
        assert_eq!(effective.cache_folder, cache);
        setup_logger(true, "r22-engine", filtering_messages);
        let mut finder = DuplicateFinder::new(DuplicateFinderParameters::new(
            CheckingMethod::Hash, HashType::Blake3, true, 0, 0, true));
        let roots = if case == "seed" {vec![root.clone(), outside.clone()]} else {vec![root.clone()]};
        finder.set_included_paths(roots);
        finder.set_recursive_search(true);
        finder.set_minimal_file_size(BYTES);
        finder.set_maximal_file_size(BYTES);
        finder.set_use_cache(true);
        finder.set_delete_outdated_cache(true);
        finder.set_hide_hard_links(true);
        finder.set_save_also_as_json(true);
        finder.set_delete_method(DeleteMethod::None);
        assert_eq!(finder.get_delete_method(), DeleteMethod::None);
        finder.search(&Arc::new(AtomicBool::new(false)), None);

        if case == "unavailable" {
            assert!(finder.get_text_messages().critical.is_some(), "R22 missing source did not report a critical error");
            assert_eq!(finder.get_information().number_of_groups_by_hash, 0);
            assert!(finder.files_with_identical_hashes.is_empty());
            println!("R22_PASS case=unavailable mode={mode} groups=0 members=0 fingerprint=none critical_error=true");
            return;
        }

        assert!(!finder.get_stopped_search(), "R22 scan stopped");
        assert!(finder.get_text_messages().critical.is_none(), "R22 scan reported a critical error");
        assert!(finder.get_text_messages().errors.is_empty(), "R22 scan errors");
        let inside_name = canonical_parent(&root);
        let outside_name = canonical_parent(&outside);
        let expected = groups_for(&case);
        let mut actual = BTreeSet::new();
        for group in finder.files_with_identical_hashes.values().flatten() {
            let mut members: Vec<String> = group.iter().map(|entry|
                member_name(&entry.path, &inside_name, &outside_name)).collect();
            members.sort();
            assert!(actual.insert(members), "R22 duplicate group repeated");
        }
        assert_eq!(actual, expected, "R22 exact fixture membership mismatch for {case}/{mode}");
        let groups: Vec<Vec<String>> = actual.into_iter().collect();
        let (count, members, digest) = v26al_r12_digest(&groups);
        assert_eq!(finder.get_information().number_of_groups_by_hash, count);
        assert_eq!(finder.get_information().number_of_duplicated_files_by_hash, members-count);

        // Seed must cache both inside and outside paths. When intentionally
        // deleted outside the scope, o1 must be pruned in BOTH profiles.
        // When a3 is deleted inside, Fast is permitted to retain its cache row,
        // but the exact membership oracle above must never return that file.
        for prehash in [true, false] {
            let names = cache_names(&cache, prehash, &inside_name, &outside_name);
            if case == "seed" {
                for required in ["in/a1.dat","in/a2.dat","in/a3.dat","in/b2.dat","in/r2.dat","out/o1.dat","out/o2.dat"] {
                    assert!(names.contains(required), "R22 seed did not cache {required}");
                }
            }
            if matches!(case.as_str(), "outside" | "reconnected") {
                assert!(!names.contains("out/o1.dat"), "R22 stale outside-scope entry was not pruned");
                assert!(names.contains("out/o2.dat"), "R22 existing outside-scope entry was lost");
            }
            if !matches!(case.as_str(), "seed" | "warm") {
                assert_eq!(names.contains("in/a3.dat"), mode == "fast",
                    "R22 stale inside cache row did not follow the selected policy");
            }
        }
        println!("R22_PASS case={case} mode={mode} groups={count} members={members} fingerprint={digest} critical_error=false");
    }
}
'''
core.write_text(source + test, encoding="utf-8")
for rel in ("krokiet/ui/main_window.slint", "krokiet/ui/screens/about.slint",
            "krokiet/ui/popups/popup_search_method_r2.slint"):
    p = root / rel
    s = p.read_text(encoding="utf-8")
    if s.count("Build v2.6AL-R21A-NAS") != 1:
        sys.exit("R22_ABORT unexpected GUI label: " + rel)
    p.write_text(s.replace("Build v2.6AL-R21A-NAS", "Build v2.6AL-R22-NAS"), encoding="utf-8")
print("R22_TEST_ONLY exact fixture oracle added; R21A production cache policy unchanged")
