#!/usr/bin/env python3
"""R25: bounded, explicit, verified-scope metadata concurrency candidate."""
from pathlib import Path
import sys
if len(sys.argv)!=2: sys.exit("Usage: apply-v26al-r25-worker-profile.py czkawka")
root=Path(sys.argv[1])
files={}
def edit(rel,old,new,n=1):
    p=root/rel
    if p not in files: files[p]=p.read_text(encoding="utf-8")
    s=files[p]
    if s.count(old)!=n: sys.exit(f"R25_ABORT {rel}: {s.count(old)} != {n} for {old[:120]!r}")
    files[p]=s.replace(old,new)
policy="czkawka_core/src/common/cache/r23.rs"
traversal="czkawka_core/src/common/dir_traversal.rs"
core="czkawka_core/src/tools/duplicate/core.rs"
# Share exactly the existing R24 verified directory predicate; no cache policy changes.
edit(policy,'''fn scan_scope(cd: &CommonToolData) -> Option<Vec<String>> {
    if cd.tool_type!=ToolType::Duplicate || !cd.recursive_search || cd.use_reference_folders {return None;}
    let d=&cd.directories;''','''pub(crate) fn scan_scope(cd: &CommonToolData) -> Option<Vec<String>> {
    if cd.use_reference_folders {return None;}
    directory_scope(&cd.directories,cd.recursive_search,cd.tool_type)
}
pub(crate) fn directory_scope(d:&crate::common::directories::Directories, recursive:bool, tool:ToolType) -> Option<Vec<String>> {
    if tool!=ToolType::Duplicate || !recursive {return None;}''')
# Existing worker configuration and fallback remain intact. Candidate counts are fixed.
edit(traversal,'''pub(crate) fn metadata_thread_pool(stage: MetadataStage) -> rayon::ThreadPool {
    let (stage_key, default_workers, label) = stage.configuration();''','''pub(crate) fn r25_requested() -> bool {
    std::env::var("KROKIET_R25_WORKER_PROFILE").ok().as_deref()==Some("6x4")
}
fn r25_worker_count(stage:MetadataStage, requested:bool, scope:bool) -> Option<usize> {
    if !requested || !scope {return None;}
    Some(match stage {MetadataStage::Traversal=>6, MetadataStage::Hardlinks=>4})
}
pub(crate) fn metadata_thread_pool(stage: MetadataStage, verified_scope:bool) -> rayon::ThreadPool {
    let (stage_key, default_workers, label) = stage.configuration();''')
edit(traversal,'''    let (count, source) = if let Some(count) = stage_override {''','''    let requested=r25_requested();
    let (count, source) = if let Some(count)=r25_worker_count(stage,requested,verified_scope) {
        (count,"r25-verified-6x4")
    } else if let Some(count) = stage_override {''')
edit(traversal,'''    info!("NAS_DIAG_V26C {}_config requested_workers={} source={} default={}", label, count, source, default_workers);''','''    info!("NAS_DIAG_R25 profile stage={} requested={} scope={} workers={}",label,
        if requested {"6x4"} else {"default"},
        if requested {if verified_scope {"verified"} else {"fallback"}} else {"not-requested"},count);
    info!("NAS_DIAG_V26C {}_config requested_workers={} source={} default={}", label, count, source, default_workers);''')
# Calculate scope prior to destructuring self; no verification probes in default runs.
edit(traversal,'''        let DirTraversal {
            collect,
            directories,''','''        let r25_scope = r25_requested()
            && self.root_dirs == self.directories.included_directories
            && self.root_files.is_empty()
            && crate::common::cache::r23::directory_scope(&self.directories,self.recursive_search,self.tool_type).is_some();
        let DirTraversal {
            collect,
            directories,''')
edit(traversal,'''metadata_thread_pool(MetadataStage::Traversal)''','''metadata_thread_pool(MetadataStage::Traversal,r25_scope)''')
edit(core,'''metadata_thread_pool(MetadataStage::Hardlinks)''','''metadata_thread_pool(MetadataStage::Hardlinks,
                    crate::common::dir_traversal::r25_requested()
                    && crate::common::cache::r23::scan_scope(&self.common_data).is_some())''')
edit(traversal,'''    #[test]
    fn stage_defaults_are_distinct()''','''    #[test]
    fn r25_worker_selection_is_bounded_and_scoped() {
        for stage in [MetadataStage::Traversal,MetadataStage::Hardlinks] {
            assert_eq!(r25_worker_count(stage,false,false),None);
            assert_eq!(r25_worker_count(stage,false,true),None);
            assert_eq!(r25_worker_count(stage,true,false),None);
        }
        assert_eq!(r25_worker_count(MetadataStage::Traversal,true,true),Some(6));
        assert_eq!(r25_worker_count(MetadataStage::Hardlinks,true,true),Some(4));
    }
    #[test]
    fn stage_defaults_are_distinct()''')
for p,s in files.items(): p.write_text(s,encoding="utf-8")
print("R25 verified-scope worker selection applied")
