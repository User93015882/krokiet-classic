#!/usr/bin/env python3
"""R12: opt-in deterministic duplicate-result group fingerprint, no scan changes.
Writes one privacy-preserving digest per completed content-hash scan to app
diagnostics and an append-only comparison file. Windows CI checks stability.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r12-result-parity.py czkawka")
base=Path(sys.argv[1])
core=base/"czkawka_core/src/tools/duplicate/core.rs"
main=base/"krokiet/ui/main_window.slint"
about=base/"krokiet/ui/screens/about.slint"
popup=base/"krokiet/ui/popups/popup_search_method_r2.slint"
paths=(core,main,about,popup)
if any(not p.is_file() for p in paths):sys.exit("R12_ABORT required source missing")
d={p:p.read_text(encoding="utf-8") for p in paths}
if any("V26AL_R12_RESULT_PARITY" in s for s in d.values()):sys.exit("R12_ABORT already applied")
def one(p,old,new,label):
    n=d[p].count(old)
    if n!=1:sys.exit(f"R12_ABORT {label}: expected exactly one anchor, found {n}; unchanged")
    d[p]=d[p].replace(old,new,1)
one(core,'''        self.hash_reference_folders();

        // Clean unused data''',r'''        self.hash_reference_folders();

        // V26AL_R12_RESULT_PARITY: after final reference-folder filtering and
        // only for successfully completed content-hash scans. No file I/O to NAS.
        if std::env::var_os("KROKIET_PARITY_FINGERPRINT")
            .as_deref() == Some(std::ffi::OsStr::new("1")) {
            let mut groups: Vec<Vec<String>> = Vec::new();
            if self.common_data.use_reference_folders {
                for size_groups in self.files_with_identical_hashes_referenced.values() {
                    for (original, copies) in size_groups {
                        let mut members = vec![original.path.to_string_lossy().to_string()];
                        members.extend(copies.iter().map(|f| f.path.to_string_lossy().to_string()));
                        groups.push(members);
                    }
                }
            } else {
                for size_groups in self.files_with_identical_hashes.values() {
                    for group in size_groups {
                        groups.push(group.iter().map(|f| f.path.to_string_lossy().to_string()).collect());
                    }
                }
            }
            v26al_r12_write_parity(&groups);
        }

        // Clean unused data''',"final-result hook")
d[core]+=r'''

// V26AL_R12_RESULT_PARITY: lengths delimit names and group membership;
// sorts remove Rayon/result-map ordering variation. Only the digest is logged.
fn v26al_r12_digest(groups: &[Vec<String>]) -> (usize, usize, String) {
    let mut group_hashes = Vec::with_capacity(groups.len());
    let mut members = 0usize;
    for group in groups {
        let mut paths: Vec<&str> = group.iter().map(String::as_str).collect();
        paths.sort_unstable();
        members += paths.len();
        let mut hasher = blake3::Hasher::new();
        hasher.update(&(paths.len() as u64).to_le_bytes());
        for path in paths {
            let bytes = path.as_bytes();
            hasher.update(&(bytes.len() as u64).to_le_bytes());
            hasher.update(bytes);
        }
        group_hashes.push(hasher.finalize().to_hex().to_string());
    }
    group_hashes.sort_unstable();
    let mut overall = blake3::Hasher::new();
    overall.update(&(group_hashes.len() as u64).to_le_bytes());
    for digest in &group_hashes { overall.update(digest.as_bytes()); }
    (groups.len(), members, overall.finalize().to_hex().to_string())
}

fn v26al_r12_write_parity(groups: &[Vec<String>]) {
    use std::io::Write;
    let (group_count, members, fingerprint) = v26al_r12_digest(groups);
    let run_id = std::env::var("KROKIET_BENCHMARK_RUN_ID").unwrap_or_default();
    let run_id: String = run_id.chars().take(64)
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-').collect();
    let mode = std::env::var("KROKIET_BENCHMARK_MODE").unwrap_or_default();
    let mode = match mode.as_str() {
        "baseline" | "direct" | "directory" => mode.as_str(),
        _ => "unlabelled",
    };
    log::info!("NAS_RESULT_PARITY run_id={} mode={} groups={} members={} blake3={} (canonical_group_membership; no_paths)",
        run_id, mode, group_count, members, fingerprint);
    let Some(root) = std::env::var_os("LOCALAPPDATA") else { return; };
    let folder = std::path::PathBuf::from(root).join("KrokietClassic").join("logs");
    if std::fs::create_dir_all(&folder).is_err() { return; }
    if let Ok(mut output) = std::fs::OpenOptions::new().create(true).append(true)
        .open(folder.join("duplicate_parity.log")) {
        let _ = writeln!(output, "run_id={} mode={} groups={} members={} blake3={}",
            run_id, mode, group_count, members, fingerprint);
    }
}

#[cfg(test)]
mod v26al_r12_parity_tests {
    use super::v26al_r12_digest;
    #[test]
    fn fingerprint_independent_of_group_and_member_order() {
        let a = vec![
            vec!["W:/Incoming/a.dat".into(), "W:/Incoming/b.dat".into()],
            vec!["W:/Incoming/c.dat".into(), "W:/Incoming/d.dat".into()]
        ];
        let b = vec![
            vec!["W:/Incoming/d.dat".into(), "W:/Incoming/c.dat".into()],
            vec!["W:/Incoming/b.dat".into(), "W:/Incoming/a.dat".into()]
        ];
        assert_eq!(v26al_r12_digest(&a), v26al_r12_digest(&b));
    }
    #[test]
    fn fingerprint_detects_changed_group_membership_even_with_same_counts() {
        let a = vec![
            vec!["a".into(), "b".into()],
            vec!["c".into(), "d".into()]
        ];
        let b = vec![
            vec!["a".into(), "c".into()],
            vec!["b".into(), "d".into()]
        ];
        let da = v26al_r12_digest(&a);
        let db = v26al_r12_digest(&b);
        assert_eq!(da.0, db.0);
        assert_eq!(da.1, db.1);
        assert_ne!(da.2, db.2);
    }
}
'''
one(main,'title: "Krokiet 12.0.2  |  Build v2.6AL-R11-NAS";','title: "Krokiet 12.0.2  |  Build v2.6AL-R12-NAS";',"window")
one(about,'text: "Krokiet 12.0.2  |  Build v2.6AL-R11-NAS";','text: "Krokiet 12.0.2  |  Build v2.6AL-R12-NAS";',"About")
one(popup,'Krokiet 12.0.2   •   Build v2.6AL-R11-NAS   •   Scan engine unchanged','Krokiet 12.0.2   •   Build v2.6AL-R12-NAS   •   Scan engine unchanged',"popup")
for p,s in d.items():p.write_text(s,encoding="utf-8")
print("R12_OK: final result membership fingerprint and two regression tests")
