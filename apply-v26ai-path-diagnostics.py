#!/usr/bin/env python3
"""v2.6AI: Diagnose Windows identity-scope path representation.
Applied after v26AH. No file IDs, raw paths, or filename values logged.
No scanner decisions, hashing, caching or deletion modified.
"""
from pathlib import Path
import sys
if len(sys.argv) != 2: sys.exit("Usage: python apply-v26ai-path-diagnostics.py czkawka")
p=Path(sys.argv[1])/"czkawka_core/src/tools/duplicate/core.rs"
if not p.is_file(): sys.exit("V26AI_ABORT: missing core.rs")
s=p.read_text(encoding="utf-8")
if "NAS_DIAG_V26AI path_classification" in s: sys.exit("V26AI_ABORT: already applied")
needle='''                let mut candidate_files = 0usize;
                let mut direct_matches = 0usize;
                let mut directory_matches = 0usize;
                for (_size, files) in &grouped_file_entries {'''
replacement='''                // v26AI: lexical-only classification. These counters never enable a
                // scan mode. Avoid canonicalize(): it would cause network I/O.
                let mut v26ai_drive = 0usize;
                let mut v26ai_unc = 0usize;
                let mut v26ai_verbatim = 0usize;
                let mut v26ai_relative = 0usize;
                let mut v26ai_casefold_matches = 0usize;
                let mut v26ai_verbatim_matches = 0usize;
                let mut candidate_files = 0usize;
                let mut direct_matches = 0usize;
                let mut directory_matches = 0usize;
                for (_size, files) in &grouped_file_entries {'''
if s.count(needle)!=1:sys.exit(f"V26AI_ABORT: counter anchor count={s.count(needle)}")
s=s.replace(needle,replacement,1)
needle='''                        candidate_files += 1;
                        if configured_direct.as_ref().is_some_and(|root| entry.path.starts_with(root)) {'''
replacement=r'''                        candidate_files += 1;
                        let raw = entry.path.to_string_lossy().replace('/', "\\");
                        let folded = raw.to_lowercase();
                        if folded.starts_with(r"\\?\") {
                            v26ai_verbatim += 1;
                        } else if folded.starts_with(r"\\") {
                            v26ai_unc += 1;
                        } else if raw.as_bytes().get(1) == Some(&b':') {
                            v26ai_drive += 1;
                        } else {
                            v26ai_relative += 1;
                        }
                        if let Some(root) = configured_directory.as_ref() {
                            let root_str = root.to_string_lossy().replace('/', "\\").trim_end_matches('\\').to_lowercase();
                            let original = folded.trim_end_matches('\\');
                            if original == root_str || original.starts_with(&(root_str.clone() + "\\")) {
                                v26ai_casefold_matches += 1;
                            }
                            // Only compare representation, never rewrite actual candidate paths.
                            let stripped = if folded.starts_with(r"\\?\unc\") {
                                format!(r"\{}", &folded[7..])
                            } else if folded.starts_with(r"\\?\") {
                                folded[4..].to_string()
                            } else {
                                folded.clone()
                            };
                            if stripped == root_str || stripped.starts_with(&(root_str.clone() + "\\")) {
                                v26ai_verbatim_matches += 1;
                            }
                        }
                        if configured_direct.as_ref().is_some_and(|root| entry.path.starts_with(root)) {'''
if s.count(needle)!=1:sys.exit(f"V26AI_ABORT: loop anchor count={s.count(needle)}")
s=s.replace(needle,replacement,1)
needle='''                    direct_matches, directory_matches);
'''
replacement='''                    direct_matches, directory_matches);
                info!("NAS_DIAG_V26AI path_classification drive={} unc={} verbatim={} other={} casefold_matches={} normalized_matches={} (classification_only; no_paths)",
                    v26ai_drive, v26ai_unc, v26ai_verbatim, v26ai_relative,
                    v26ai_casefold_matches, v26ai_verbatim_matches);
'''
if s.count(needle)!=1:sys.exit(f"V26AI_ABORT: log anchor count={s.count(needle)}")
s=s.replace(needle,replacement,1)
p.write_text(s,encoding="utf-8")
print("V26AI_OK: path representation counters added without altering identity decisions")
