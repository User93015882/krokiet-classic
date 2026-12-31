"""Record privacy-preserving failures without changing hard-link filtering."""
from pathlib import Path
import sys
p = Path(sys.argv[1]) / 'czkawka_core/src/tools/duplicate/mod.rs'
s = p.read_text(encoding='utf-8')
def replace(old, new):
    global s
    assert s.count(old) == 1, f'R37 patch anchor mismatch: {old}'
    s = s.replace(old, new, 1)
replace('''                    if namespace.is_empty() {
                        probe.direct_unusable += 1;''', '''                    if namespace.is_empty() {
                        log::info!("NAS_DIAG_R37 identity_failure kind=namespace code=0 source={} (no_paths)", if v26w_direct {"singleton"} else {"other"});
                        probe.direct_unusable += 1;''')
replace('''                Ok(None) | Err(_) => {
                    // Conservatively retain any file with an unknown ID.
                    probe.direct_unusable += 1;''', '''                result => {
                    // Conservatively retain any file with an unknown ID.
                    // Diagnostic only: never include paths, volume IDs or file IDs.
                    let (kind, code) = match result {
                        Ok(None) => ("unknown", 0),
                        Err(error) => ("error", error.raw_os_error().unwrap_or(0)),
                        Ok(Some(_)) => unreachable!("handled above"),
                    };
                    log::info!("NAS_DIAG_R37 identity_failure kind={} code={} source={} (no_paths)", kind, code, if v26w_direct {"singleton"} else {"other"});
                    probe.direct_unusable += 1;''')
p.write_text(s, encoding='utf-8')
print('R37 diagnostic-only identity patch applied')
