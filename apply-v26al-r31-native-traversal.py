#!/usr/bin/env python3
"""R31 native directory enumeration opt-in; hardlinks remain independently queried."""
from pathlib import Path
import sys
if len(sys.argv)!=2: sys.exit("Usage: apply-v26al-r31-native-traversal.py czkawka")
root=Path(sys.argv[1]);here=Path(__file__).resolve().parent
files={}
def edit(rel,old,new,n=1):
    p=root/rel
    if p not in files:files[p]=p.read_text(encoding="utf-8")
    s=files[p]
    if s.count(old)!=n:sys.exit(f"R31_ABORT {rel}: wanted {n} anchors, got {s.count(old)}: {old[:140]!r}")
    files[p]=s.replace(old,new,n)
mod="czkawka_core/src/tools/duplicate/mod.rs"
core="czkawka_core/src/tools/duplicate/core.rs"
trav="czkawka_core/src/common/dir_traversal.rs"
# Retain native packet order, but only for the active R31 directory listing.
# Original R29/R30 and hardlink query call sites request no order and do not
# change their open flags. Never hand the native identity map to traversal.
edit(mod,"enumerate_impl(folder, None, None)","enumerate_impl(folder, None, None, None)")
edit(mod,"enumerate_impl(folder, Some((expected, &mut observation)), None)","enumerate_impl(folder, Some((expected, &mut observation)), None, None)")
edit(mod,"enumerate_impl(folder,None,Some(&mut capture))","enumerate_impl(folder,None,Some(&mut capture),None)")
edit(mod,'''    fn enumerate_impl(folder: &Path, mut shadow: Option<(&R29Expected,&mut R29Observation)>,
        mut capture:Option<&mut super::r30::Snapshot>)''',
'''    pub(super) fn enumerate_ordered_snapshot(folder:&Path)->Option<(super::r30::Snapshot,Vec<OsString>)> {
        let mut capture=super::r30::Snapshot::default();
        let mut order=Vec::new();
        let (_,ids)=enumerate_impl(folder,None,Some(&mut capture),Some(&mut order)).ok()?;
        if ids.len()!=capture.entries.len() || ids.len()!=order.len() {return None;}
        Some((capture,order))
    }
    fn enumerate_impl(folder: &Path, mut shadow: Option<(&R29Expected,&mut R29Observation)>,
        mut capture:Option<&mut super::r30::Snapshot>,mut order:Option<&mut Vec<OsString>>)''')
edit(mod,'''        let raw = unsafe { CreateFileW(wide.as_ptr(), 0x0001 | 0x0080, 7,
            std::ptr::null_mut(), 3, 0x02000000, std::ptr::null_mut()) };''',
'''        // R31 never intentionally opens a reparse target as native input.
        // All previous native identity/shadow calls keep their original flags.
        let flags=0x02000000 | if order.is_some() {0x00200000} else {0};
        let raw = unsafe { CreateFileW(wide.as_ptr(), 0x0001 | 0x0080, 7,
            std::ptr::null_mut(), 3, flags, std::ptr::null_mut()) };''')
edit(mod,'''        if let Some(s)=capture.as_deref_mut() {
            s.volume=info.volume;''',
'''        if order.is_some() && (info.attrs & 0x400!=0 || info.attrs & 0x10==0) {return Err(());}
        if let Some(s)=capture.as_deref_mut() {
            s.volume=info.volume;''')
edit(mod,'''                                s.entries.insert(name.clone(),super::r30::NativeEntry{id,size,ticks,attrs});''',
'''                                s.entries.insert(name.clone(),super::r30::NativeEntry{id,size,ticks,attrs});
                                if let Some(o)=order.as_deref_mut() {o.push(name.clone());}''')
# Only duplicate size collection with verified scope, hiding hardlinks, opts in.
edit(core,'''        let builder = DirTraversalBuilder::new()
            .common_data(&self.common_data)
            .group_by(|fe| fe.size)''',
'''        #[cfg(windows)]
        let r31_plan=crate::tools::duplicate::r31::Plan::select(
            std::env::var_os("KROKIET_R31_NATIVE_TRAVERSAL").is_some()
            && self.get_hide_hard_links()
            && crate::common::cache::r23::scan_scope(&self.common_data).is_some());
        let builder = DirTraversalBuilder::new()
            .common_data(&self.common_data)
            .group_by(|fe| fe.size)''')
edit(core,"        let builder=builder.r30_shadow(r30_shadow.clone());","        let builder=builder.r30_shadow(r30_shadow.clone()).r31_plan(r31_plan);")
edit(trav,"    r30_shadow: Option<Arc<crate::tools::duplicate::r30::Shadow>>,",
'''    r30_shadow: Option<Arc<crate::tools::duplicate::r30::Shadow>>,
    #[cfg(windows)]
    r31_plan: Option<Arc<crate::tools::duplicate::r31::Plan>>,''',2)
edit(trav,"            r30_shadow: None,","            r30_shadow: None,\n            #[cfg(windows)]\n            r31_plan: None,")
edit(trav,"            r30_shadow: self.r30_shadow,","            r30_shadow: self.r30_shadow,\n            #[cfg(windows)]\n            r31_plan: self.r31_plan,",2)
edit(trav,"    pub(crate) fn common_data(mut self, common_tool_data: &CommonToolData) -> Self {",
'''    #[cfg(windows)]
    pub(crate) fn r31_plan(mut self, plan:Option<Arc<crate::tools::duplicate::r31::Plan>>) -> Self {
        self.r31_plan=plan;
        self
    }
    pub(crate) fn common_data(mut self, common_tool_data: &CommonToolData) -> Self {''')
edit(trav,"        let r30_shadow=self.r30_shadow.clone();","        let r30_shadow=self.r30_shadow.clone();\n        #[cfg(windows)]\n        let r31_plan=self.r31_plan.clone();")
# Insert before existing native V26U and standard branches. Logical listing
# counts/entry totals stay comparable; standard API type/metadata call counters
# count only actual standard calls, not invented native ones.
edit(trav,'''                        // V26Q2_NATIVE_FAST: opt-in only; the original Rust scan below remains intact.''',
'''                        // R31: one complete native query, or the original traversal
                        // for this directory and all its descendants. No mixing of
                        // partial native records into standard results.
                        #[cfg(windows)]
                        if let Some(plan)=r31_plan.as_ref() {
                            let listing_start=V26OInstant::now();
                            if let Some(entries)=plan.query(&current_folder) {
                                let listing_ns=v26o_time_ns(listing_start);
                                let count=entries.len();
                                let filter_start=V26OInstant::now();
                                let mut native_files=0usize;
                                for native in entries {
                                    if check_if_stop_received(&stop_flag) {return None;}
                                    let path=current_folder.join(&native.name);
                                    if native.is_dir {
                                        if recursive_search && !directories.is_excluded_dir(&path) && !excluded_items.is_excluded(&path) {
                                            dir_result.push(path);
                                        }
                                    } else {
                                        native_files+=1;
                                        if extensions.check_if_entry_have_valid_extension(&native.name)
                                            && !excluded_items.is_excluded(&path) && !directories.is_excluded_file(&path)
                                            && (minimal_file_size..=maximal_file_size).contains(&native.size) {
                                            fe_result.push(FileEntry{size:native.size,modified_date:native.modified,path});
                                        }
                                    }
                                }
                                let filter_ns=v26o_time_ns(filter_start);
                                plan.finish_native(count,native_files,fe_result.len(),dir_result.len(),filter_ns);
                                if let Some(profile)=r27_profile.as_ref() {
                                    profile.listing.record(listing_ns);
                                    profile.entries.fetch_add(count as u64,V26OOrdering::Relaxed);
                                }
                                if let Some(stats)=v26o_stats.as_ref() {
                                    stats.read_dir_calls.fetch_add(1,V26OOrdering::Relaxed);
                                    stats.read_dir_ns.fetch_add(listing_ns,V26OOrdering::Relaxed);
                                    stats.entries_examined.fetch_add(count as u64,V26OOrdering::Relaxed);
                                }
                                dirs_read.fetch_add(1,Ordering::Relaxed);
                                entries_seen.fetch_add(count as u64,Ordering::Relaxed);
                                dir_read_ns.fetch_add(listing_ns,Ordering::Relaxed);
                                file_processing_ns.fetch_add(filter_ns,Ordering::Relaxed);
                                file_processing_count.fetch_add(native_files as u64,Ordering::Relaxed);
                                if native_files>0 {progress_handler.increase_items(native_files as _);}
                                return Some((dir_result,warnings,fe_result));
                            }
                        }
                        // V26Q2_NATIVE_FAST: opt-in only; the original Rust scan below remains intact.''')
edit(trav,'''                        let v26o_read_result = v26r_profiled(v26r_stats.as_ref(), false, || v26q_read_dir_probe(&current_folder, &mut warnings));''',
'''                        let v26o_read_result = v26r_profiled(v26r_stats.as_ref(), false, || v26q_read_dir_probe(&current_folder, &mut warnings));
                        #[cfg(windows)]
                        if let Some(plan)=r31_plan.as_ref() {
                            plan.finish_standard(v26o_read_result.as_ref().map_or(0,Vec::len));
                        }''')
edit(trav,'''        if let Some(shadow)=r30_shadow.as_ref() {shadow.report_traversal();}''',
'''        if let Some(shadow)=r30_shadow.as_ref() {shadow.report_traversal();}
        #[cfg(windows)]
        if let Some(plan)=r31_plan.as_ref() {plan.report();}''')
# Keep the native candidate separate from the legacy identity and shadow paths.
p=root/mod
files[p]+="\n"+(here/"r31-native-traversal.rs").read_text(encoding="utf-8")
for p,s in files.items():p.write_text(s,encoding="utf-8")
print("R31 applied: native traversal opt-in; fail-closed directory/subtree fallback; independent hardlink lookup")
