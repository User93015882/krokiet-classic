#!/usr/bin/env python3
"""Fix v26AC Windows canonical-path mismatch. Run after v26AC patch."""
from pathlib import Path
import sys

root=Path(sys.argv[1] if len(sys.argv)>1 else 'czkawka')
core=root/'czkawka_core/src/tools/duplicate/core.rs'
if not core.is_file(): sys.exit(f'V26AD_ABORT: missing {core}')
s=core.read_text(encoding='utf-8')
if 'V26AD_CANONICAL_FILE_GUARD' in s: sys.exit('V26AD_ABORT: already applied')
if s.count('V26AC_LOCAL_HASH_SEND_DELAY')!=1: sys.exit('V26AD_ABORT: v26AC patch not found')
old='''                                            let allowed = root.starts_with(&local) && root != local
                                                && file_entry.path.starts_with(&root);
                                            if allowed {
                                                std::thread::sleep(std::time::Duration::from_millis(ms));
                                            }'''
new='''                                            // V26AD_CANONICAL_FILE_GUARD: canonicalize the
                                            // candidate too. On Windows canonicalize() commonly
                                            // yields a \\\\?\\ prefix whereas traversal paths do not.
                                            // Reject symlink escapes and paths outside the fixture.
                                            let canonical_file = file_entry.path.canonicalize().ok();
                                            let allowed = canonical_file.as_ref().is_some_and(|file| {
                                                root.starts_with(&local) && root != local
                                                    && file.starts_with(&root)
                                                    && file != &root
                                            });
                                            if allowed {
                                                std::thread::sleep(std::time::Duration::from_millis(ms));
                                            }'''
if s.count(old)!=1: sys.exit(f'V26AD_ABORT: expected 1 guard, found {s.count(old)}')
core.write_text(s.replace(old,new,1),encoding='utf-8')
print('V26AD_OK: candidate path canonicalization now matches fixture root; NAS remains excluded')
