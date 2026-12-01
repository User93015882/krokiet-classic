#!/usr/bin/env python3
"""v2.6AE release-candidate consolidation. Run AFTER v26AD, v26Y and all earlier patches.

Removes v26Y forced-cleanup diagnostic and v26AC/AD local producer sleep.
Preserves v26X opt-in remote maintenance and the existing SQLite writer.
Fail closed on unexpected source; no source files modified unless ALL checks pass.
"""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    sys.exit('Usage: python apply-v26ae.py czkawka')
root = Path(sys.argv[1]) / 'czkawka_core/src'
core = root / 'tools/duplicate/core.rs'
cache = root / 'common/cache.rs'
if not core.is_file() or not cache.is_file():
    sys.exit('V26AE_ABORT: source files missing')
cs = core.read_text(encoding='utf-8')
ks = cache.read_text(encoding='utf-8')
if 'V26AE_CONSOLIDATED' in cs:
    sys.exit('V26AE_ABORT: already applied')
required = [('V26AC_LOCAL_HASH_SEND_DELAY',cs),('V26AD_CANONICAL_FILE_GUARD',cs),
            ('NAS_DIAG_V26Y forced_cleanup',ks),('NAS_DIAG_V26X cache_cleanup_remote',ks)]
for marker, source in required:
    if source.count(marker) != 1:
        sys.exit(f'V26AE_ABORT: marker {marker!r} found {source.count(marker)} times; no changes')

# Replace the instrumented sender block, retaining the original send behaviour.
start = '                                if let Some(sender) = &checkpoint_sender {\n'
end = '                                hashmap_with_hash.entry(hash_string).or_default().push(file_entry);'
i = cs.find(start)
if i < 0 or cs.count(start) != 1:
    sys.exit('V26AE_ABORT: expected exactly one checkpoint sender anchor')
j = cs.find(end, i + len(start))
if j < 0 or cs[i:].count(end) < 1:
    sys.exit('V26AE_ABORT: expected exactly one post-sender insertion anchor')
old_core_block = cs[i:j]
if ('V26AC_LOCAL_HASH_SEND_DELAY' not in old_core_block or
        'V26AD_CANONICAL_FILE_GUARD' not in old_core_block or
        old_core_block.count('let _ = sender.send(file_entry.clone());') != 1 or
        old_core_block.count('std::thread::sleep') != 1):
    sys.exit('V26AE_ABORT: throttle code shape unexpectedly changed')
# Ensure no extra logic accidentally stripped from the modified block.
expected_core_fragments = ['let delay = std::env::var(', 'KROKIET_V26AC_LOCAL_DELAY_MS',
                           'KROKIET_V26AC_LOCAL_ROOT', 'canonical_file', 'let allowed =',
                           'std::thread::sleep(std::time::Duration::from_millis(ms));']
if any(x not in old_core_block for x in expected_core_fragments):
    sys.exit('V26AE_ABORT: unrecognised throttle code')
new_core_block = (start +
                  '                                    let _ = sender.send(file_entry.clone());\n' +
                  '                                }\n' +
                  '                                // V26AE_CONSOLIDATED: no test-only producer delay.\n')
cs_new = cs[:i] + new_core_block + cs[j:]

# Strip only v26Y opt-in force block; leave original v26X cleanup intact.
y_anchor = '        // v2.6Y: diagnostics only. Set to 1 to exercise the *existing* cache\n'
y_end = '        let effective_delete_outdated = effective_delete_outdated\n            || (delete_outdated_cache && v26y_force_cleanup);'
y_tail = '''        if v26y_force_cleanup && delete_outdated_cache {
            debug!(
                "NAS_DIAG_V26Y forced_cleanup cache={} normally_due={} active={} root={}",
                cache_file_name,
                should_clean,
                effective_delete_outdated,
                v26x_remote_root.as_ref().expect("checked").display(),
            );
        }
'''
a = ks.find(y_anchor)
b = ks.find(y_tail, a)
if a < 0 or b < 0 or ks.count(y_anchor) != 1 or ks.count(y_tail) != 1:
    sys.exit('V26AE_ABORT: cannot uniquely locate original v26Y diagnostic block')
old_y = ks[a:b+len(y_tail)]
if y_end not in old_y or old_y.count('v26y_force_cleanup') < 3:
    sys.exit('V26AE_ABORT: v26Y block does not match expected content')
ks_new = ks[:a] + ks[b+len(y_tail):]

for forbidden in ['V26AC_LOCAL_HASH_SEND_DELAY', 'V26AD_CANONICAL_FILE_GUARD',
                  'KROKIET_V26AC_LOCAL_DELAY_MS', 'KROKIET_V26AC_LOCAL_ROOT']:
    if forbidden in cs_new:
        sys.exit(f'V26AE_ABORT: leftover diagnostic: {forbidden}')
for forbidden in ['NAS_DIAG_V26Y forced_cleanup', 'v26y_force_cleanup',
                  'KROKIET_V26Y_FORCE_CACHE_CLEANUP']:
    if forbidden in ks_new:
        sys.exit(f'V26AE_ABORT: leftover diagnostic: {forbidden}')
if ks_new.count('NAS_DIAG_V26X cache_cleanup_remote') != 1:
    sys.exit('V26AE_ABORT: v26X marker changed unexpectedly')
# Writes occur after all validations; only local repository files are edited.
core.write_text(cs_new, encoding='utf-8')
cache.write_text(ks_new, encoding='utf-8')
print('V26AE_OK: removed local checkpoint throttle and forced-cleanup diagnostic; v26X retained.')
