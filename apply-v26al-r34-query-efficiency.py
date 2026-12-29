#!/usr/bin/env python3
"""R34: optional fresh hardlink query profiling, bounded buffers and attribute shadow."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: apply-v26al-r34-query-efficiency.py czkawka")
root=Path(sys.argv[1]);here=Path(__file__).resolve().parent
files={}
def edit(rel,old,new,n=1):
 p=root/rel
 if p not in files:files[p]=p.read_text(encoding='utf-8')
 s=files[p]
 if s.count(old)!=n:sys.exit(f"R34_ABORT {rel}: expected {n} anchor(s), found {s.count(old)}: {old[:150]!r}")
 files[p]=s.replace(old,new,n)
mod='czkawka_core/src/tools/duplicate/mod.rs';core='czkawka_core/src/tools/duplicate/core.rs'
edit(mod,'    r33_ready: Option<r33::Ready>,','    r33_ready: Option<r33::Ready>,\n    r34_probe: Option<r34::Probe>,')
# Existing native, shadow and traversal callers retain exact 64 KiB defaults.
edit(mod,'''    fn enumerate_impl(folder: &Path, mut shadow: Option<(&R29Expected,&mut R29Observation)>,
        mut capture:Option<&mut super::r30::Snapshot>,mut order:Option<&mut Vec<OsString>>,
        mut bracket:Option<&mut super::r32::Bracket>)
        -> Result<(u32, HashMap<OsString,u64>), ()> {
        const BUFFER_BYTES: usize = 65536;''',
'''    fn enumerate_impl(folder: &Path, shadow: Option<(&R29Expected,&mut R29Observation)>,
        capture:Option<&mut super::r30::Snapshot>,order:Option<&mut Vec<OsString>>,
        bracket:Option<&mut super::r32::Bracket>)
        -> Result<(u32, HashMap<OsString,u64>), ()> {
        enumerate_impl_r34(folder,shadow,capture,order,bracket,65536,None)
    }
    pub(super) fn enumerate_measured(folder:&Path,bytes:usize,stats:&mut super::r34::QueryStats)
        -> Result<(u32,HashMap<OsString,u64>),()> {
        if !matches!(bytes,65536|131072|262144){return Err(());}
        enumerate_impl_r34(folder,None,None,None,None,bytes,Some(stats))
    }
    fn enumerate_impl_r34(folder: &Path, mut shadow: Option<(&R29Expected,&mut R29Observation)>,
        mut capture:Option<&mut super::r30::Snapshot>,mut order:Option<&mut Vec<OsString>>,
        mut bracket:Option<&mut super::r32::Bracket>,buffer_bytes:usize,mut measure:Option<&mut super::r34::QueryStats>)
        -> Result<(u32, HashMap<OsString,u64>), ()> {''')
edit(mod,'''        let raw = unsafe { CreateFileW(wide.as_ptr(), 0x0001 | 0x0080, 7,
            std::ptr::null_mut(), 3, flags, std::ptr::null_mut()) };
        if raw.is_null() || raw as isize == -1 { return Err(()); }''',
'''        let open_start=measure.as_ref().map(|_|std::time::Instant::now());
        let raw = unsafe { CreateFileW(wide.as_ptr(), 0x0001 | 0x0080, 7,
            std::ptr::null_mut(), 3, flags, std::ptr::null_mut()) };
        if let (Some(stats),Some(start))=(measure.as_deref_mut(),open_start){
            stats.open_calls+=1;stats.open_ns=super::r34::elapsed_ns(start);
        }
        if raw.is_null() || raw as isize == -1 { return Err(()); }''')
edit(mod,'''        if unsafe { GetFileInformationByHandle(handle.0, &mut info) } == 0 || info.volume == 0 {
            return Err(());
        }''','''        let info_start=measure.as_ref().map(|_|std::time::Instant::now());
        let info_ok=unsafe { GetFileInformationByHandle(handle.0, &mut info) };
        if let (Some(stats),Some(start))=(measure.as_deref_mut(),info_start){
            stats.info_calls+=1;stats.info_ns=super::r34::elapsed_ns(start);
        }
        if info_ok == 0 || info.volume == 0 {return Err(());}''')
edit(mod,'let mut storage = vec![0_u64; BUFFER_BYTES / 8];','let mut storage = vec![0_u64; buffer_bytes / 8];')
edit(mod,'''        for _ in 0..100000 {
            let success = unsafe { GetFileInformationByHandleEx(handle.0, 10,
                storage.as_mut_ptr().cast::<c_void>(), BUFFER_BYTES as u32) };
            if success == 0 {
                let error = unsafe { GetLastError() };''',
'''        for _ in 0..100000 {
            // Enlarged buffers are experimental: zero spare data before each
            // call, and reject malformed records instead of accepting stale bytes.
            if buffer_bytes>65536{storage.fill(0);}
            let batch_start=measure.as_ref().map(|_|std::time::Instant::now());
            let success = unsafe { GetFileInformationByHandleEx(handle.0, 10,
                storage.as_mut_ptr().cast::<c_void>(), buffer_bytes as u32) };
            // Read the thread-local Win32 error before timing or other calls.
            let error=if success==0{unsafe{GetLastError()}}else{0};
            if let (Some(stats),Some(start))=(measure.as_deref_mut(),batch_start){
                let ns=super::r34::elapsed_ns(start);
                stats.batch_calls+=1;stats.batch_ns=stats.batch_ns.saturating_add(ns);
                stats.max_batch_ns=stats.max_batch_ns.max(ns);
                if success!=0{stats.batches+=1;}else if error==18||error==38{stats.end_calls+=1;}
            }
            if success == 0 {''')
edit(mod,'storage.as_ptr().cast::<u8>(), BUFFER_BYTES)','storage.as_ptr().cast::<u8>(), buffer_bytes)')
edit(mod,'''                let name_bytes_slice = bytes.get(start..end).ok_or(())?;''','''                if buffer_bytes>65536&&(name_bytes==0||
                    (next!=0&&offset.checked_add(next).is_none_or(|boundary|end>boundary))){
                    return Err(());
                }
                let name_bytes_slice = bytes.get(start..end).ok_or(())?;''')
edit(mod,'''                let name = OsString::from_wide(&units);''','''                if buffer_bytes>65536&&units.contains(&0){return Err(());}
                let name = OsString::from_wide(&units);''')
edit(mod,'''                    if id == 0 || entries.insert(name, id).is_some() { return Err(()); }''',
'''                    if id == 0 || entries.insert(name, id).is_some() { return Err(()); }
                    if let Some(stats)=measure.as_deref_mut(){stats.entries+=1;}''')
edit(mod,'|p| p >= BUFFER_BYTES','|p| p >= buffer_bytes')
# Only the former lazy directory query and singleton direct path are affected.
edit(mod,'''                            } else { v26l_directory_ids::enumerate(parent) };''',
'''                            } else if let Some(probe)=shared_directory_cache.r34_probe.as_ref() {
                                probe.directory(parent)
                            } else { v26l_directory_ids::enumerate(parent) };''')
edit(mod,'''                    let result = v26i_windows_file_identity(&f.path);
                    probe.fallback_elapsed_ns = probe.fallback_elapsed_ns.saturating_add(''',
'''                    let result = if let Some(r34)=shared_directory_cache.r34_probe.as_ref().filter(|_|v26w_direct){
                        r34.singleton(&f.path)
                    }else{v26i_windows_file_identity(&f.path)};
                    probe.fallback_elapsed_ns = probe.fallback_elapsed_ns.saturating_add(''')
# Mutual exclusion; two experiments cannot silently combine.
edit(mod,'''                "KROKIET_R30_TRAVERSAL_SHADOW","KROKIET_R31_NATIVE_TRAVERSAL","KROKIET_R32_FRESHNESS_SHADOW",
                "KROKIET_V26Q_FAST_ROOT"''',
'''                "KROKIET_R30_TRAVERSAL_SHADOW","KROKIET_R31_NATIVE_TRAVERSAL","KROKIET_R32_FRESHNESS_SHADOW",
                "KROKIET_R34_QUERY_PROFILE","KROKIET_V26Q_FAST_ROOT"''')
edit(core,'''                let r33_plan=crate::tools::duplicate::r33::Plan::select(&grouped_file_entries,''',
'''                {
                    v26m_directory_cache.r34_probe=crate::tools::duplicate::r34::Probe::select(
                        std::env::var_os("KROKIET_R34_QUERY_PROFILE").is_some()
                        && self.get_hide_hard_links()
                        && crate::common::cache::r23::scan_scope(&self.common_data).is_some(),metadata_workers);
                }
                #[cfg(windows)]
                let r33_plan=crate::tools::duplicate::r33::Plan::select(&grouped_file_entries,''')
edit(core,'''                if let Some(ready)=v26m_directory_cache.r33_ready.as_ref() {''',
'''                if let Some(probe)=v26m_directory_cache.r34_probe.as_ref(){probe.report();}
                #[cfg(windows)]
                if let Some(ready)=v26m_directory_cache.r33_ready.as_ref() {''')
files[root/mod]+='\n'+(here/'r34-query-efficiency.rs').read_text(encoding='utf-8')
for p,s in files.items():p.write_text(s,encoding='utf-8')
print('R34 applied: bounded fresh directory query buffers, API timings and advisory singleton attribute shadow')
