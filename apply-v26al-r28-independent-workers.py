#!/usr/bin/env python3
"""R28 isolates bounded traversal and hardlink pool sizes; existing safety/scope and defaults retained."""
from pathlib import Path
import sys
if len(sys.argv)!=2: sys.exit("Usage: apply-v26al-r28-independent-workers.py czkawka")
root=Path(sys.argv[1]); files={}
def edit(rel,old,new):
    p=root/rel
    if p not in files: files[p]=p.read_text(encoding="utf-8")
    s=files[p]
    if s.count(old)!=1: sys.exit(f"R28_ABORT {rel}: expected one anchor, found {s.count(old)}: {old[:150]!r}")
    files[p]=s.replace(old,new,1)
traversal="czkawka_core/src/common/dir_traversal.rs"
core="czkawka_core/src/tools/duplicate/core.rs"
edit(traversal,'''pub(crate) fn metadata_thread_pool(stage: MetadataStage, verified_scope:bool) -> rayon::ThreadPool {''','''// R28 profiles are fixed and opt-in. Unknown values or conflict with another
// worker profile select the original stage defaults, never arbitrary counts.
pub(crate) fn r28_requested() -> bool {
    std::env::var_os("KROKIET_R28_WORKER_PROFILE").is_some()
}
pub(crate) fn scoped_workers_requested() -> bool {
    r25_requested() || r28_requested()
}
fn r28_counts(profile: &str) -> Option<(usize,usize)> {
    match profile {
        "3x2" => Some((3,2)),
        "4x3" => Some((4,3)),
        "4x4" => Some((4,4)),
        _ => None,
    }
}
fn r28_worker_choice(stage: MetadataStage, profile: Option<&str>, scope: bool, conflict: bool)
    -> (Option<usize>, &'static str) {
    let Some(profile) = profile else { return (None,"not-requested"); };
    let default = stage.configuration().1;
    if !scope { return (Some(default),"scope"); }
    if conflict { return (Some(default),"conflict"); }
    let Some((traversal,hardlinks)) = r28_counts(profile) else {
        return (Some(default),"invalid");
    };
    (Some(match stage { MetadataStage::Traversal => traversal, MetadataStage::Hardlinks => hardlinks }),"verified")
}
pub(crate) fn metadata_thread_pool(stage: MetadataStage, verified_scope:bool) -> rayon::ThreadPool {''')
edit(traversal,'''    let requested=r25_requested();
    let (count, source) = if let Some(count)=r25_worker_count(stage,requested,verified_scope) {
        (count,"r25-verified-6x4")''','''    let requested=r25_requested();
    let r28_env = std::env::var_os("KROKIET_R28_WORKER_PROFILE");
    let r28_profile = r28_env.as_ref().map(|value| value.to_str().unwrap_or(""));
    let r28_conflict = requested || r27_schedule_requested()
        || std::env::var_os("KROKIET_R26_IDENTITY_PROFILE").is_some();
    let (r28_count,r28_reason)=r28_worker_choice(stage,r28_profile,verified_scope,r28_conflict);
    let r25_active = requested && r28_profile.is_none() && verified_scope;
    let (count, source) = if let Some(count)=r28_count {
        (count,if r28_reason=="verified" {"r28-verified"} else {"r28-default-fallback"})
    } else if let Some(count)=r25_worker_count(stage,requested,r25_active) {
        (count,"r25-verified-6x4")''')
edit(traversal,'''        if requested {if verified_scope {"verified"} else {"fallback"}} else {"not-requested"},count);
    info!("NAS_DIAG_V26C''','''        if requested {if r25_active {"verified"} else {"fallback"}} else {"not-requested"},count);
    let r28_label = match r28_profile { None => "default", Some("3x2") => "3x2",
        Some("4x3") => "4x3", Some("4x4") => "4x4", Some(_) => "invalid" };
    info!("NAS_DIAG_R28 profile stage={} request={} scope={} count={} reason={}",label,r28_label,
        if r28_profile.is_none() {"not-requested"} else if r28_reason=="verified" {"verified"} else {"fallback"},
        count,r28_reason);
    info!("NAS_DIAG_V26C''')
edit(traversal,'''        let r25_scope = r25_requested()''','''        let r25_scope = scoped_workers_requested()''')
edit(core,'''                    crate::common::dir_traversal::r25_requested()
                    && crate::common::cache::r23::scan_scope(&self.common_data).is_some())''','''                    crate::common::dir_traversal::scoped_workers_requested()
                    && crate::common::cache::r23::scan_scope(&self.common_data).is_some())''')
edit(traversal,'''    fn r25_worker_selection_is_bounded_and_scoped() {''','''    fn r28_independent_profiles_are_bounded_and_fail_closed() {
        for (profile,t,h) in [("3x2",3,2),("4x3",4,3),("4x4",4,4)] {
            assert_eq!(r28_worker_choice(MetadataStage::Traversal,Some(profile),true,false),(Some(t),"verified"));
            assert_eq!(r28_worker_choice(MetadataStage::Hardlinks,Some(profile),true,false),(Some(h),"verified"));
            for (stage,default) in [(MetadataStage::Traversal,4),(MetadataStage::Hardlinks,2)] {
                assert_eq!(r28_worker_choice(stage,Some(profile),false,false),(Some(default),"scope"));
                assert_eq!(r28_worker_choice(stage,Some(profile),true,true),(Some(default),"conflict"));
                assert_eq!(r28_worker_choice(stage,None,true,false),(None,"not-requested"));
                for invalid in ["","6x4","0x2","4x32","4x3 ","4X3"] {
                    assert_eq!(r28_worker_choice(stage,Some(invalid),true,false),(Some(default),"invalid"));
                }
            }
        }
    }
    #[test]
    fn r25_worker_selection_is_bounded_and_scoped() {''')
for p,s in files.items(): p.write_text(s,encoding="utf-8")
print("R28 scoped independent worker profiles applied (production defaults unchanged)")
