#!/usr/bin/env python3
from pathlib import Path
import sys
if len(sys.argv)!=2: sys.exit("Usage: apply-v26al-r35-singleton-access.py czkawka")
root=Path(sys.argv[1]); here=Path(__file__).resolve().parent
files={}
def edit(rel,old,new,n=1):
 p=root/rel
 if p not in files: files[p]=p.read_text(encoding='utf-8')
 s=files[p]
 if s.count(old)!=n: sys.exit(f"R35_ABORT {rel}: expected {n} anchor(s), found {s.count(old)}: {old[:120]!r}")
 files[p]=s.replace(old,new,n)
mod='czkawka_core/src/tools/duplicate/mod.rs'; core='czkawka_core/src/tools/duplicate/core.rs'
edit(mod,'    r34_probe: Option<r34::Probe>,','    r34_probe: Option<r34::Probe>,\n    r35_probe: Option<r35::Probe>,')
edit(mod,'''                    }else{v26i_windows_file_identity(&f.path)};
                    probe.fallback_elapsed_ns''','''                    }else if let Some(r35)=shared_directory_cache.r35_probe.as_ref().filter(|_|v26w_direct){
                        r35.singleton(&f.path)
                    }else{v26i_windows_file_identity(&f.path)};
                    probe.fallback_elapsed_ns''')
edit(mod,'''                "KROKIET_R34_QUERY_PROFILE","KROKIET_V26Q_FAST_ROOT"''','''                "KROKIET_R34_QUERY_PROFILE","KROKIET_R35_SINGLETON_PROFILE","KROKIET_V26Q_FAST_ROOT"''')
edit(mod,'''                "KROKIET_R33_HARDLINK_SCHEDULE","KROKIET_V26Q_FAST_ROOT"''','''                "KROKIET_R33_HARDLINK_SCHEDULE","KROKIET_R35_SINGLETON_PROFILE","KROKIET_V26Q_FAST_ROOT"''')
edit(core,'''                let r33_plan=crate::tools::duplicate::r33::Plan::select(&grouped_file_entries,''','''                {
                    v26m_directory_cache.r35_probe=crate::tools::duplicate::r35::Probe::select(
                        std::env::var_os("KROKIET_R35_SINGLETON_PROFILE").is_some()
                        && self.get_hide_hard_links()
                        && crate::common::cache::r23::scan_scope(&self.common_data).is_some(),metadata_workers);
                }
                #[cfg(windows)]
                let r33_plan=crate::tools::duplicate::r33::Plan::select(&grouped_file_entries,''')
edit(core,'''                if let Some(ready)=v26m_directory_cache.r33_ready.as_ref() {''','''                if let Some(probe)=v26m_directory_cache.r35_probe.as_ref(){probe.report();}
                #[cfg(windows)]
                if let Some(ready)=v26m_directory_cache.r33_ready.as_ref() {''')
files[root/mod]+='\n'+(here/'r35-singleton-access.rs').read_text(encoding='utf-8')
for p,s in files.items():p.write_text(s,encoding='utf-8')
print('R35 applied: full-rights singleton candidate and advisory reduced-rights audit')
