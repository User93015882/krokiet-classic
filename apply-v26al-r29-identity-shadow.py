#!/usr/bin/env python3
"""R29 read-only native listing metadata feasibility probe; no identities are reused."""
from pathlib import Path
import sys
if len(sys.argv)!=2: sys.exit("Usage: apply-v26al-r29-identity-shadow.py czkawka")
root=Path(sys.argv[1])
mod=root/"czkawka_core/src/tools/duplicate/mod.rs"
core=root/"czkawka_core/src/tools/duplicate/core.rs"
a=mod.read_text(encoding="utf-8")
b=core.read_text(encoding="utf-8")
def rep(s,old,new):
    if s.count(old)!=1: sys.exit(f"R29_ABORT expected unique anchor, got {s.count(old)}: {old[:120]!r}")
    return s.replace(old,new,1)
a=rep(a,"    r26_pairs: std::collections::HashMap<std::path::PathBuf, Vec<std::ffi::OsString>>,",
'''    r26_pairs: std::collections::HashMap<std::path::PathBuf, Vec<std::ffi::OsString>>,
    r29_expected: std::collections::HashMap<std::path::PathBuf, v26l_directory_ids::R29Expected>,''')
a=rep(a,"        let mut cache = Self::default();\n        let requested = r26_pair_requested();",
'''        let mut cache = Self::default();
        if r29_shadow_requested() {
            let profile = std::env::var_os("KROKIET_R29_IDENTITY_SHADOW");
            let valid = profile.as_deref() == Some(std::ffi::OsStr::new("1"));
            let roots = ["KROKIET_V26K_DIRECT_FALLBACK_ROOT", "KROKIET_V26L_DIRECTORY_ID_ROOT"]
                .iter().all(|key| std::env::var_os(key).as_deref()
                    == Some(std::ffi::OsStr::new(r"W:\\Incoming")));
            let singleton = std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT")
                .as_deref() == Some(std::ffi::OsStr::new("1"));
            let conflict = ["KROKIET_R25_WORKER_PROFILE","KROKIET_R26_IDENTITY_PROFILE",
                "KROKIET_R27_SCHEDULE","KROKIET_R28_WORKER_PROFILE"]
                .iter().any(|key| std::env::var_os(key).is_some());
            let reason = if !verified_scope || !roots || !singleton { "scope" }
                else if !valid { "invalid" } else if conflict { "conflict" } else { "verified" };
            if reason == "verified" {
                for (_, files) in groups {
                    if files.len() < 2 { continue; }
                    for file in files {
                        if let (Some(parent), Some(name)) = (file.path.parent(), file.path.file_name()) {
                            cache.r29_expected.entry(parent.to_path_buf()).or_default()
                                .insert(name.to_os_string(), (file.size, file.modified_date));
                        }
                    }
                }
                // The established singleton policy does not query these directories.
                cache.r29_expected.retain(|_, files| files.len() >= 2);
            }
            let entries: usize = cache.r29_expected.values().map(|files| files.len()).sum();
            log::info!("NAS_DIAG_R29 plan scope={} dirs={} candidates={} (shadow_only; no_paths)",
                reason, cache.r29_expected.len(), entries);
        }
        let requested = r26_pair_requested();''')
a=rep(a,'#[cfg(target_family = "windows")]\nmod v26l_directory_ids {',
'''#[cfg(target_family = "windows")]
pub(crate) fn r29_shadow_requested() -> bool {
    std::env::var_os("KROKIET_R29_IDENTITY_SHADOW").is_some()
}

#[cfg(target_family = "windows")]
mod v26l_directory_ids {''')
a=rep(a,'    pub(super) fn enumerate(folder: &Path) -> Result<(u32, HashMap<OsString,u64>), ()> {',
'''    pub(super) type R29Expected = HashMap<OsString,(u64,u64)>;
    #[derive(Default, Debug, PartialEq, Eq)]
    pub(super) struct R29Observation { pub matched: usize, pub mismatched: usize }

    // FILE_ID_BOTH_DIR_INFO: LastWriteTime +24, EndOfFile +40,
    // FileAttributes +56. Windows timestamps are 100ns since 1601.
    // Compare at the same whole-second precision as FileEntry; unknown,
    // pre-epoch, reparse, directory, and impossible size never count as matches.
    fn r29_metadata_matches(raw_time:u64, raw_size:u64, attrs:u32, expected:(u64,u64)) -> bool {
        const UNIX_EPOCH_TICKS:u64 = 116444736000000000;
        raw_time <= i64::MAX as u64 && raw_size <= i64::MAX as u64
            && attrs & (0x10 | 0x400) == 0 && expected.1 != 0
            && raw_size == expected.0
            && raw_time.checked_sub(UNIX_EPOCH_TICKS)
                .is_some_and(|ticks| ticks / 10000000 == expected.1)
    }

    pub(super) fn enumerate(folder: &Path) -> Result<(u32, HashMap<OsString,u64>), ()> {
        enumerate_impl(folder, None)
    }

    pub(super) fn enumerate_shadow(folder:&Path, expected:&R29Expected)
        -> (Result<(u32,HashMap<OsString,u64>),()>, R29Observation) {
        let mut observation = R29Observation::default();
        let result = enumerate_impl(folder, Some((expected, &mut observation)));
        // An incomplete native listing is untrusted; preserve original error and fallback.
        if result.is_err() { observation = R29Observation::default(); }
        (result, observation)
    }

    fn enumerate_impl(folder: &Path, mut shadow: Option<(&R29Expected,&mut R29Observation)>)
        -> Result<(u32, HashMap<OsString,u64>), ()> {''')
a=rep(a,'''                    if id == 0 || entries.insert(name, id).is_some() { return Err(()); }''',
'''                    if let Some((expected, observation)) = shadow.as_mut() {
                        if let Some(&want) = expected.get(&name) {
                            // Parsing a shadow field can never change the identity result.
                            let matches = u64_at(bytes, offset + 24)
                                .zip(u64_at(bytes, offset + 40))
                                .zip(u32_at(bytes, offset + 56))
                                .is_some_and(|((time,size),attrs)| r29_metadata_matches(time,size,attrs,want));
                            if matches { observation.matched += 1; } else { observation.mismatched += 1; }
                        }
                    }
                    if id == 0 || entries.insert(name, id).is_some() { return Err(()); }''')
a=rep(a,'''        Err(()) // Defensive limit rather than accepting incomplete data.
    }
}''',
'''        Err(()) // Defensive limit rather than accepting incomplete data.
    }

    #[cfg(test)]
    mod r29_shadow_tests {
        use super::*;
        #[test]
        fn r29_timestamp_size_and_attributes_fail_closed() {
            let epoch = 116444736000000000u64;
            let raw = epoch + 123 * 10000000 + 9999999;
            assert!(r29_metadata_matches(raw,42,0x20,(42,123)));
            assert!(!r29_metadata_matches(raw,43,0x20,(42,123)));
            assert!(!r29_metadata_matches(raw,42,0x20,(42,124)));
            assert!(!r29_metadata_matches(raw,42,0x400,(42,123)));
            assert!(!r29_metadata_matches(raw,42,0x10,(42,123)));
            assert!(!r29_metadata_matches(epoch-1,42,0,(42,0)));
            assert!(!r29_metadata_matches(u64::MAX,42,0,(42,123)));
            assert!(!r29_metadata_matches(raw,u64::MAX,0,(u64::MAX,123)));
        }
        #[test]
        fn r29_real_native_matches_and_mismatches_preserve_identity() {
            let dir = tempfile::tempdir().unwrap();
            let p = dir.path();
            std::fs::write(p.join("one"), b"same data").unwrap();
            std::fs::hard_link(p.join("one"), p.join("link")).unwrap();
            std::fs::write(p.join("copy"), b"same data").unwrap();
            let expected_for = |name:&str| {
                let meta = std::fs::metadata(p.join(name)).unwrap();
                (OsString::from(name), (meta.len(), meta.modified().unwrap()
                    .duration_since(std::time::UNIX_EPOCH).unwrap().as_secs()))
            };
            let expected = R29Expected::from([expected_for("one"),expected_for("link"),expected_for("copy")]);
            let reference = enumerate(p).unwrap();
            let (shadow, report) = enumerate_shadow(p,&expected);
            assert_eq!(shadow.unwrap(),reference);
            assert_eq!(report,R29Observation{matched:3,mismatched:0});
            assert_eq!(reference.1[OsStr::new("one")],reference.1[OsStr::new("link")]);
            assert_ne!(reference.1[OsStr::new("one")],reference.1[OsStr::new("copy")]);
            let mut changed = expected;
            changed.get_mut(OsStr::new("one")).unwrap().0 += 1;
            changed.insert(OsString::from("missing"),(10,1));
            let (shadow,report) = enumerate_shadow(p,&changed);
            assert_eq!(shadow.unwrap(),reference);
            assert_eq!(report,R29Observation{matched:2,mismatched:1});
            let (missing,report) = enumerate_shadow(&p.join("not-present"),&changed);
            assert!(missing.is_err());
            assert_eq!(report,R29Observation::default());
        }
    }
}''')
a=rep(a,"                            let result = v26l_directory_ids::enumerate(parent);",
'''                            let result = if let Some(expected) = shared_directory_cache.r29_expected.get(parent) {
                                let (result, report) = v26l_directory_ids::enumerate_shadow(parent, expected);
                                let missing = expected.len().saturating_sub(report.matched + report.mismatched);
                                let status = if result.is_ok() && report.matched == expected.len()
                                    && report.mismatched == 0 { "match" } else { "fallback" };
                                log::info!("NAS_DIAG_R29 directory status={} expected={} matched={} mismatched={} missing={} (shadow_only; no_paths)",
                                    status, expected.len(), report.matched, report.mismatched, missing);
                                result
                            } else { v26l_directory_ids::enumerate(parent) };''')
b=rep(b,'''                    crate::tools::duplicate::r26_pair_requested()
                    && self.get_hide_hard_links()''',
'''                    (crate::tools::duplicate::r26_pair_requested() || crate::tools::duplicate::r29_shadow_requested())
                    && self.get_hide_hard_links()''')
mod.write_text(a,encoding="utf-8")
core.write_text(b,encoding="utf-8")
print("R29 applied (native identity/filtering unchanged; opt-in shadow only)")
