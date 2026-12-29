#!/usr/bin/env python3
"""R33: opt-in fresh hardlink stage tasks, preserving legacy filtering."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: apply-v26al-r33-directory-schedule.py czkawka")
root=Path(sys.argv[1]);here=Path(__file__).resolve().parent
files={}
def edit(rel,old,new,n=1):
 p=root/rel
 if p not in files:files[p]=p.read_text(encoding='utf-8')
 s=files[p]
 if s.count(old)!=n:sys.exit(f"R33_ABORT {rel}: expected {n} anchor(s), found {s.count(old)}: {old[:120]!r}")
 files[p]=s.replace(old,new,n)
mod='czkawka_core/src/tools/duplicate/mod.rs';core='czkawka_core/src/tools/duplicate/core.rs'
edit(mod,'    r32_probe: Option<std::sync::Arc<r32::Probe>>,','    r32_probe: Option<std::sync::Arc<r32::Probe>>,\n    r33_ready: Option<r33::Ready>,')
edit(mod,'    r26_direct_ns: u64,','    r26_direct_ns: u64,\n    r33_directory_uses: u64,\n    r33_singleton_uses: u64,')
edit(mod,'''            let from_directory = if !v26w_direct && v26l_root.as_ref().is_some_and(|root| v26aj_scope_matches(&f.path, root)) {
                f.path.parent().and_then(|parent| {''','''            let from_directory = if !v26w_direct && v26l_root.as_ref().is_some_and(|root| v26aj_scope_matches(&f.path, root)) {
                if let Some(result)=shared_directory_cache.r33_ready.as_ref().and_then(|r|r.directory_identity(&f.path)) {
                    probe.r33_directory_uses+=1;
                    result
                } else {
                f.path.parent().and_then(|parent| {''')
edit(mod,'''                            .copied().map(|id| (*volume, id)))
                    })
                })
            } else { None };''','''                            .copied().map(|id| (*volume, id)))
                    })
                })
                }
            } else { None };''')
edit(mod,'''                let result = v26i_windows_file_identity(&f.path);
                probe.fallback_elapsed_ns = probe.fallback_elapsed_ns.saturating_add(
                    fallback_started.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64
                );
                result''','''                // Only the singleton tasks used the exact ordinary direct API
                // earlier in this hardlink stage. Missing/failed directories
                // still make the ordinary per-file direct fallback now.
                if let Some((id,elapsed))=shared_directory_cache.r33_ready.as_ref()
                    .filter(|_|v26w_direct).and_then(|r|r.singleton_identity(&f.path)) {
                    probe.r33_singleton_uses+=1;
                    probe.fallback_elapsed_ns=probe.fallback_elapsed_ns.saturating_add(elapsed);
                    Ok(id)
                }else{
                    let result = v26i_windows_file_identity(&f.path);
                    probe.fallback_elapsed_ns = probe.fallback_elapsed_ns.saturating_add(
                        fallback_started.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64
                    );
                    result
                }''')
edit(core,'''                let id_r26_direct_ns = AtomicU64::new(0);''','''                let id_r26_direct_ns = AtomicU64::new(0);
                let id_r33_directory_uses=AtomicU64::new(0);
                let id_r33_singleton_uses=AtomicU64::new(0);''')
edit(core,'''                let progress_handler = prepare_thread_handler_common(progress_sender, ToolStage::Duplicate(DuplicateStage::HidingHardLinks), grouped_file_entries.len(), 0);
                self.files_with_identical_size = metadata_pool.install''','''                #[cfg(windows)]
                let r33_plan=crate::tools::duplicate::r33::Plan::select(&grouped_file_entries,
                    std::env::var_os("KROKIET_R33_HARDLINK_SCHEDULE").is_some()
                    && self.get_hide_hard_links()
                    && crate::common::cache::r23::scan_scope(&self.common_data).is_some(),metadata_workers);
                #[cfg(windows)]
                let progress_count=grouped_file_entries.len().saturating_add(r33_plan.as_ref().map_or(0,|p|p.task_count()));
                #[cfg(not(windows))]
                let progress_count=grouped_file_entries.len();
                let progress_handler = prepare_thread_handler_common(progress_sender, ToolStage::Duplicate(DuplicateStage::HidingHardLinks), progress_count, 0);
                #[cfg(windows)]
                if let Some(plan)=r33_plan {
                    // The hardlink stage, not traversal, owns these fresh
                    // independent lookups. Cancellation discards all partial work.
                    let Some(ready)=plan.run(&metadata_pool,stop_flag,||{progress_handler.increase_items(1);}) else {
                        progress_handler.join_thread();
                        return WorkContinueStatus::Stop;
                    };
                    let stats=&ready.stats;
                    id_v26l_queries.fetch_add(stats.dirs,Ordering::Relaxed);
                    id_v26l_errors.fetch_add(stats.dir_errors,Ordering::Relaxed);
                    if std::env::var_os("KROKIET_V26V_ID_TIMING").as_deref()==Some(std::ffi::OsStr::new("1")){
                        id_v26v_query_elapsed_ns.fetch_add(stats.dir_ns,Ordering::Relaxed);
                        id_v26v_query_max_ns.fetch_max(stats.dir_max_ns,Ordering::Relaxed);
                        id_v26v_query_timed.fetch_add(stats.dirs,Ordering::Relaxed);
                    }
                    v26m_directory_cache.r33_ready=Some(ready);
                }
                self.files_with_identical_size = metadata_pool.install''')
edit(core,'''                            id_r26_direct_ns.fetch_add(identity_probe.r26_direct_ns, Ordering::Relaxed);''','''                            id_r26_direct_ns.fetch_add(identity_probe.r26_direct_ns, Ordering::Relaxed);
                            id_r33_directory_uses.fetch_add(identity_probe.r33_directory_uses,Ordering::Relaxed);
                            id_r33_singleton_uses.fetch_add(identity_probe.r33_singleton_uses,Ordering::Relaxed);''')
edit(core,'''                if let Some(probe)=v26m_directory_cache.r32_probe.as_ref() { probe.report(); }''','''                if let Some(probe)=v26m_directory_cache.r32_probe.as_ref() { probe.report(); }
                #[cfg(windows)]
                if let Some(ready)=v26m_directory_cache.r33_ready.as_ref() {
                    ready.report(id_r33_directory_uses.load(Ordering::Relaxed),id_r33_singleton_uses.load(Ordering::Relaxed),
                        id_v26l_queries.load(Ordering::Relaxed),id_v26l_fallbacks.load(Ordering::Relaxed));
                }''')
files[root/mod]+='\n'+(here/'r33-directory-schedule.rs').read_text(encoding='utf-8')
for p,s in files.items():p.write_text(s,encoding='utf-8')
print('R33 applied: same fresh identity APIs, independent task queue, original group reduction/fallback')
