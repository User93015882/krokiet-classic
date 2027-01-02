from pathlib import Path
import sys
root = Path(sys.argv[1])
p = root / 'czkawka_core/src/common/cache.rs'
s = p.read_text(encoding='utf-8')
def replace(old,new):
    global s
    assert s.count(old)==1, (old,s.count(old))
    s=s.replace(old,new)
replace('pub mod r24;', 'pub mod r24;\nmod r41;')
replace('        vec_loaded_entries = vec_loaded_entries\n            .into_par_iter()',
'''        let r41_audit = r41::Audit::select(r23_plan.action, cache_file_name);
        let r41_start = r41_audit.as_ref().map(|_| std::time::Instant::now());
        vec_loaded_entries = vec_loaded_entries
            .into_par_iter()''')
replace('''                    } else if !file_entry.get_path().exists() {
                        return false;
                    }''','''                    } else {
                        let path = file_entry.get_path();
                        let exists = if let Some(audit) = &r41_audit {
                            audit.exists(path, r23_plan.matches(path))
                        } else { path.exists() };
                        if !exists { return false; }
                    }''')
replace('''            .collect();

        if effective_delete_outdated && v26x_remote_root.is_some()''','''            .collect();
        if let (Some(audit), Some(start)) = (r41_audit, r41_start) {
            audit.finish(cache_file_name, start.elapsed().as_nanos().min(u64::MAX as u128) as u64);
        }

        if effective_delete_outdated && v26x_remote_root.is_some()''')
p.write_text(s,encoding='utf-8')
(p.parent/'cache/r41.rs').write_text(Path(__file__).with_name('r41-cache-audit.rs').read_text(encoding='utf-8'),encoding='utf-8')
