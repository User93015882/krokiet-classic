#!/usr/bin/env python3
"""v2.6AH identity mode visibility, applied after v2.6W and before build.

Diagnostic only; neither the identity algorithm nor file operations change.
"""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    sys.exit("Usage: python apply-v26ah-identity-scope.py czkawka")
p = Path(sys.argv[1]) / "czkawka_core/src/tools/duplicate/core.rs"
if not p.is_file():
    sys.exit("V26AH_ABORT: core.rs missing")
s = p.read_text(encoding="utf-8")
marker = "NAS_DIAG_V26AH identity_scope"
if marker in s:
    sys.exit("V26AH_ABORT: already applied")
anchor = "                let v26m_directory_cache = V26MDirectoryCache::v26w_from_groups(&grouped_file_entries);"
if s.count(anchor) != 1:
    sys.exit(f"V26AH_ABORT: cache initialization anchor count={s.count(anchor)}; no changes")
addition = r'''
                // V26AH: report what the *Krokiet process* actually inherited.
                // Never log user paths or identity values. This is a scope
                // diagnostic, not an enablement switch.
                let configured_direct = std::env::var_os("KROKIET_V26K_DIRECT_FALLBACK_ROOT")
                    .filter(|v| !v.is_empty())
                    .map(std::path::PathBuf::from)
                    .filter(|p| p.is_absolute());
                let configured_directory = std::env::var_os("KROKIET_V26L_DIRECTORY_ID_ROOT")
                    .filter(|v| !v.is_empty())
                    .map(std::path::PathBuf::from)
                    .filter(|p| p.is_absolute() && configured_direct.as_ref().is_some_and(|d| p.starts_with(d)));
                let mut candidate_files = 0usize;
                let mut direct_matches = 0usize;
                let mut directory_matches = 0usize;
                for (_size, files) in &grouped_file_entries {
                    if files.len() < 2 { continue; }
                    for entry in files {
                        candidate_files += 1;
                        if configured_direct.as_ref().is_some_and(|root| entry.path.starts_with(root)) {
                            direct_matches += 1;
                        }
                        if configured_directory.as_ref().is_some_and(|root| entry.path.starts_with(root)) {
                            directory_matches += 1;
                        }
                    }
                }
                info!("NAS_DIAG_V26AH identity_scope configured_direct={} configured_directory={} candidate_files={} direct_matches={} directory_matches={} (process_environment; no_paths)",
                    configured_direct.is_some(), configured_directory.is_some(), candidate_files,
                    direct_matches, directory_matches);
'''
s=s.replace(anchor,anchor+"\n"+addition,1)
p.write_text(s,encoding="utf-8")
print("V26AH_OK: identity scope observability inserted; no scanner behavior altered")
