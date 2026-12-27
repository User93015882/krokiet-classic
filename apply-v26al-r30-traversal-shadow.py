#!/usr/bin/env python3
"""R30 diagnostic-only standard/native traversal and later identity equivalence."""
from pathlib import Path
import sys
if len(sys.argv)!=2: sys.exit("Usage: apply-v26al-r30-traversal-shadow.py czkawka")
root=Path(sys.argv[1]); here=Path(__file__).resolve().parent
files={}
def edit(rel,old,new,n=1):
    p=root/rel
    if p not in files: files[p]=p.read_text(encoding="utf-8")
    s=files[p]
    if s.count(old)!=n: sys.exit(f"R30_ABORT {rel}: wanted {n} anchor(s), got {s.count(old)}: {old[:150]!r}")
    files[p]=s.replace(old,new,n)
mod="czkawka_core/src/tools/duplicate/mod.rs"
core="czkawka_core/src/tools/duplicate/core.rs"
trav="czkawka_core/src/common/dir_traversal.rs"
edit(mod,"    r29_expected: std::collections::HashMap<std::path::PathBuf, v26l_directory_ids::R29Expected>,",
'''    r29_expected: std::collections::HashMap<std::path::PathBuf, v26l_directory_ids::R29Expected>,
    r30_shadow: Option<std::sync::Arc<r30::Shadow>>,''')
edit(mod,"        enumerate_impl(folder, None)","        enumerate_impl(folder, None, None)")
edit(mod,"        let result = enumerate_impl(folder, Some((expected, &mut observation)));","        let result = enumerate_impl(folder, Some((expected, &mut observation)), None);")
edit(mod,'''    fn enumerate_impl(folder: &Path, mut shadow: Option<(&R29Expected,&mut R29Observation)>)
        -> Result<(u32, HashMap<OsString,u64>), ()> {''',
'''    pub(super) fn enumerate_snapshot(folder:&Path)
        -> (Result<(u32,HashMap<OsString,u64>),()>,Option<super::r30::Snapshot>) {
        let mut capture=super::r30::Snapshot::default();
        let result=enumerate_impl(folder,None,Some(&mut capture));
        // A partial or malformed capture is never eligible, but cannot change
        // the result of the established native identity API.
        let complete=result.as_ref().is_ok_and(|(_,ids)| ids.len()==capture.entries.len());
        (result,complete.then_some(capture))
    }
    fn enumerate_impl(folder: &Path, mut shadow: Option<(&R29Expected,&mut R29Observation)>,
        mut capture:Option<&mut super::r30::Snapshot>)
        -> Result<(u32, HashMap<OsString,u64>), ()> {''')
edit(mod,"        // u64 storage guarantees suitable alignment for the Windows API buffer.",
'''        if let Some(s)=capture.as_deref_mut() {
            s.volume=info.volume;
            s.parent_id=(u64::from(info.index_high)<<32)|u64::from(info.index_low);
        }
        // u64 storage guarantees suitable alignment for the Windows API buffer.''')
edit(mod,"                    if id == 0 || entries.insert(name, id).is_some() { return Err(()); }",
'''                    if let Some(s)=capture.as_deref_mut() {
                        if name_bytes>0 && (next==0 || offset.checked_add(next).is_some_and(|boundary|end<=boundary)) && !units.contains(&0) {
                            if let (Some(ticks),Some(size),Some(attrs))=(u64_at(bytes,offset+24),u64_at(bytes,offset+40),u32_at(bytes,offset+56)) {
                                s.entries.insert(name.clone(),super::r30::NativeEntry{id,size,ticks,attrs});
                            }
                        }
                    }
                    if id == 0 || entries.insert(name, id).is_some() { return Err(()); }''')
edit(mod,"                            } else { v26l_directory_ids::enumerate(parent) };",
'''                            } else if let Some(shadow)=shared_directory_cache.r30_shadow.as_ref() {
                                shadow.identity(parent)
                            } else { v26l_directory_ids::enumerate(parent) };''')
# Attach snapshot explicitly to this traversal invocation and this hardlink cache.
edit(core,'''        let result = DirTraversalBuilder::new()
            .common_data(&self.common_data)
            .group_by(|fe| fe.size)
            .checking_method(CheckingMethod::Size)
            .stop_flag(stop_flag)
            .progress_sender(progress_sender)
            .build()
            .run();''',
'''        #[cfg(windows)]
        let r30_shadow=crate::tools::duplicate::r30::Shadow::select(
            std::env::var_os("KROKIET_R30_TRAVERSAL_SHADOW").is_some()
            && self.get_hide_hard_links()
            && crate::common::cache::r23::scan_scope(&self.common_data).is_some());
        let builder = DirTraversalBuilder::new()
            .common_data(&self.common_data)
            .group_by(|fe| fe.size)
            .checking_method(CheckingMethod::Size)
            .stop_flag(stop_flag)
            .progress_sender(progress_sender);
        #[cfg(windows)]
        let builder=builder.r30_shadow(r30_shadow.clone());
        let result=builder.build().run();''')
edit(core,"                let v26m_directory_cache = V26MDirectoryCache::v26w_from_groups(&grouped_file_entries,",
          "                let mut v26m_directory_cache = V26MDirectoryCache::v26w_from_groups(&grouped_file_entries,")
edit(core,'''                    && crate::common::cache::r23::scan_scope(&self.common_data).is_some());

                // V26AH:''',
'''                    && crate::common::cache::r23::scan_scope(&self.common_data).is_some());
                #[cfg(windows)]
                { v26m_directory_cache.r30_shadow=r30_shadow; }

                // V26AH:''')
edit(core,'''                info!("NAS_DIAG_V26L directory_identity queries={}''',
'''                #[cfg(windows)]
                if let Some(shadow)=v26m_directory_cache.r30_shadow.as_ref() { shadow.report_identity(); }
                info!("NAS_DIAG_V26L directory_identity queries={}''')
# Builder fields must survive group_by and build.
edit(trav,"    checking_method: CheckingMethod,\n}",'''    checking_method: CheckingMethod,
    #[cfg(windows)]
    r30_shadow: Option<Arc<crate::tools::duplicate::r30::Shadow>>,
}''')
edit(trav,"    collect: Collect,\n}",'''    collect: Collect,
    #[cfg(windows)]
    r30_shadow: Option<Arc<crate::tools::duplicate::r30::Shadow>>,
}''')
edit(trav,"            checking_method: CheckingMethod::None,","""            checking_method: CheckingMethod::None,
            #[cfg(windows)]
            r30_shadow: None,""")
edit(trav,"            checking_method: self.checking_method,",'''            checking_method: self.checking_method,
            #[cfg(windows)]
            r30_shadow: self.r30_shadow,''',2)
edit(trav,"    pub(crate) fn common_data(mut self, common_tool_data: &CommonToolData) -> Self {",
'''    #[cfg(windows)]
    pub(crate) fn r30_shadow(mut self, shadow:Option<Arc<crate::tools::duplicate::r30::Shadow>>) -> Self {
        self.r30_shadow=shadow;
        self
    }
    pub(crate) fn common_data(mut self, common_tool_data: &CommonToolData) -> Self {''')
edit(trav,"        let DirTraversal {\n            collect,",'''        #[cfg(windows)]
        let r30_shadow=self.r30_shadow.clone();
        let DirTraversal {
            collect,''')
edit(trav,'''                        dirs_failed.fetch_add(1, Ordering::Relaxed);
                        return Some((dir_result, warnings, fe_result));''',
'''                        dirs_failed.fetch_add(1, Ordering::Relaxed);
                        #[cfg(windows)]
                        if let Some(shadow)=r30_shadow.as_ref() { shadow.standard_failure(); }
                        return Some((dir_result, warnings, fe_result));''')
edit(trav,"                    // Check every sub folder/file/link etc.",
'''                    #[cfg(windows)]
                    let mut r30_standard=r30_shadow.as_ref().map(|_|crate::tools::duplicate::r30::StandardListing::default());
                    // Check every sub folder/file/link etc.''')
edit(trav,'''                            if let Some(profile)=r27_profile.as_ref() {
                                profile.entry_failures.fetch_add(1,V26OOrdering::Relaxed);
                            }
                            continue;''',
'''                            if let Some(profile)=r27_profile.as_ref() {
                                profile.entry_failures.fetch_add(1,V26OOrdering::Relaxed);
                            }
                            #[cfg(windows)]
                            if let Some(raw)=r30_standard.as_mut() {raw.failed();}
                            continue;''')
edit(trav,"                        let Ok(file_type) = type_result else { continue };",
'''                        let Ok(file_type) = type_result else {
                            #[cfg(windows)]
                            if let Some(raw)=r30_standard.as_mut() {raw.failed();}
                            continue;
                        };
                        #[cfg(windows)]
                        if let Some(raw)=r30_standard.as_mut() {raw.add(entry_data.file_name(),file_type);}''')
edit(trav,'''                    if counter > 0 {
                        // Increase counter in batch''',
'''                    #[cfg(windows)]
                    if let (Some(shadow),Some(raw))=(r30_shadow.as_ref(),r30_standard) {
                        shadow.observe(&current_folder,raw,!warnings.is_empty(),|native|
                            r30_filtered_equivalent(&current_folder,native,&dir_result,&fe_result,
                                recursive_search,&directories,&excluded_items,&extensions,minimal_file_size,maximal_file_size));
                    }
                    if counter > 0 {
                        // Increase counter in batch''')
edit(trav,"        if let Some(profile)=r27_profile.as_ref() { profile.report(metadata_workers); }",
'''        #[cfg(windows)]
        if let Some(shadow)=r30_shadow.as_ref() {shadow.report_traversal();}
        if let Some(profile)=r27_profile.as_ref() { profile.report(metadata_workers); }''')
edit(trav,"fn process_file_in_file_mode(\n",'''// R30 independently applies the same Windows traversal filters to a full,
// ordinary-entry native listing. Never return this proposed selection to scanning.
#[cfg(windows)]
fn r30_filtered_equivalent(folder:&Path,native:&crate::tools::duplicate::r30::Snapshot,
    standard_dirs:&[PathBuf],standard_files:&[FileEntry],recursive:bool,
    directories:&Directories,excluded:&ExcludedItems,extensions:&Extensions,min:u64,max:u64)->bool {
    use std::collections::{BTreeMap,BTreeSet};
    let mut dirs=BTreeSet::new();
    let mut files=BTreeMap::new();
    for (name,entry) in &native.entries {
        // Prevent malformed names from escaping their parent.
        let mut components=Path::new(name).components();
        if !matches!(components.next(),Some(std::path::Component::Normal(_))) || components.next().is_some() {return false;}
        let path=folder.join(name);
        if entry.is_dir() {
            if recursive && !directories.is_excluded_dir(&path) && !excluded.is_excluded(&path) {dirs.insert(path);}
        } else if extensions.check_if_entry_have_valid_extension(name) && !excluded.is_excluded(&path)
            && !directories.is_excluded_file(&path) && (min..=max).contains(&entry.size) {
            let Some(time)=entry.modified() else {return false;};
            files.insert(path,(entry.size,time));
        }
    }
    let expected_dirs:BTreeSet<_>=standard_dirs.iter().cloned().collect();
    let expected_files:BTreeMap<_,_>=standard_files.iter().map(|f|(f.path.clone(),(f.size,f.modified_date))).collect();
    dirs.len()==standard_dirs.len() && files.len()==standard_files.len()
        && dirs==expected_dirs && files==expected_files
}
fn process_file_in_file_mode(
''')
p=root/mod
files[p]+="\n"+(here/"r30-traversal-shadow.rs").read_text(encoding="utf-8")
for p,s in files.items():p.write_text(s,encoding="utf-8")
print("R30 applied: scan-local read-only traversal+identity shadow; legacy decisions unchanged")
