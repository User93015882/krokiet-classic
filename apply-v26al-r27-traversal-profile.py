#!/usr/bin/env python3
"""R27: exact aggregate profiling and opt-in Rayon single-folder scheduling. No traversal or identity bypass."""
from pathlib import Path
import sys
if len(sys.argv)!=2: sys.exit("Usage: apply-v26al-r27-traversal-profile.py czkawka")
p=Path(sys.argv[1])/"czkawka_core/src/common/dir_traversal.rs"
s=p.read_text(encoding="utf-8")
def edit(old,new):
    global s
    if s.count(old)!=1: sys.exit(f"R27_ABORT expected one anchor, got {s.count(old)}: {old[:120]!r}")
    s=s.replace(old,new,1)
if "R27TraversalProfile" in s: sys.exit("R27 already applied")
edit("    pub(crate) fn run(self) -> DirTraversalResult<T> {","    pub(crate) fn run(self) -> DirTraversalResult<T> {")
edit("fn v26o_time_ns(start: V26OInstant) -> u64 {",
     (Path(__file__).parent/"r27-traversal-profile.rs").read_text(encoding="utf-8")+"\nfn v26o_time_ns(start: V26OInstant) -> u64 {")
edit("        let r25_scope = r25_requested()",'''        let r27_requested = r27_schedule_requested();
        let r27_scope = r27_requested
            && self.root_dirs == self.directories.included_directories
            && self.root_files.is_empty()
            && crate::common::cache::r23::directory_scope(&self.directories,self.recursive_search,self.tool_type).is_some();
        let r27_chunk = r27_chunk_limit(r27_requested,r27_scope);
        log::info!("NAS_DIAG_R27 schedule requested={} scope={} chunk={}",
            if r27_requested {"single"} else {"default"},
            if r27_scope {"verified"} else if r27_requested {"fallback"} else {"not-requested"},
            r27_chunk);
        let mut r27_profile = (std::env::var_os("KROKIET_R27_PROFILE").as_deref()
            == Some(std::ffi::OsStr::new("1"))).then(R27TraversalProfile::default);
        let r25_scope = r25_requested()''')
edit("            let segments: Vec<_> = metadata_pool.install(|| folders_to_check",
'''            let r27_wave = r27_profile.as_ref().map(|_| (V26OInstant::now(),folders_to_check.len()));
            let segments: Vec<_> = metadata_pool.install(|| folders_to_check''')
edit("                .with_max_len(2) // Avoiding checking too many folders in batch",
     "                .with_max_len(r27_chunk) // R27 opt-in scheduling only; default remains 2")
edit("                .map(|current_folder| {\n                    let mut dir_result",
'''                .map(|current_folder| {
                    let _r27_task = r27_profile.as_ref().map(R27TraversalProfile::task);
                    let mut dir_result''')
edit("                        let v26o_read_result = v26r_profiled(v26r_stats.as_ref(), false, || v26q_read_dir_probe(&current_folder, &mut warnings));",
'''                        let r27_listing_start = r27_profile.as_ref().map(|_| V26OInstant::now());
                        let v26o_read_result = v26r_profiled(v26r_stats.as_ref(), false, || v26q_read_dir_probe(&current_folder, &mut warnings));
                        if let (Some(profile),Some(started)) = (r27_profile.as_ref(),r27_listing_start) {
                            profile.listing.record(v26o_time_ns(started));
                            if let Some(ref entries) = v26o_read_result {
                                profile.entries.fetch_add(entries.len() as u64,V26OOrdering::Relaxed);
                            }
                        }''')
edit('''                            common_get_entry_data(&entry, &mut warnings, &current_folder)
                        }) else {
                            continue;''',
'''                            common_get_entry_data(&entry, &mut warnings, &current_folder)
                        }) else {
                            if let Some(profile)=r27_profile.as_ref() {
                                profile.entry_failures.fetch_add(1,V26OOrdering::Relaxed);
                            }
                            continue;''')
edit("            let required_size = segments.iter().map(|(segment, _, _)| segment.len()).sum::<usize>();",
'''            if let (Some(profile),Some((started,dirs))) = (r27_profile.as_mut(),r27_wave) {
                profile.wave(dirs,metadata_workers,v26o_time_ns(started));
            }
            let required_size = segments.iter().map(|(segment, _, _)| segment.len()).sum::<usize>();''')
edit("        if let Some(stats) = v26r_stats.as_deref() { v26r_report(stats); }",
'''        if let Some(profile)=r27_profile.as_ref() { profile.report(metadata_workers); }
        if let Some(stats) = v26r_stats.as_deref() { v26r_report(stats); }''')
p.write_text(s,encoding="utf-8")
print("R27 exact directory/wave profile and scoped single-folder scheduling applied")
