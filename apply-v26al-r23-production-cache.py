#!/usr/bin/env python3
"""R23 opt-in scoped duplicate cache maintenance, with post-save full-clean markers."""
from pathlib import Path
import sys
if len(sys.argv) != 2:
    sys.exit("Usage: python apply-v26al-r23-production-cache.py czkawka")
root=Path(sys.argv[1])
cache=root/"czkawka_core/src/common/cache.rs"
common=root/"czkawka_core/src/common/tool_data.rs"
core=root/"czkawka_core/src/tools/duplicate/core.rs"
module=root/"czkawka_core/src/common/cache/r23.rs"
c=cache.read_text(encoding="utf-8")
t=common.read_text(encoding="utf-8")
d=core.read_text(encoding="utf-8")
if module.exists() or "NAS_DIAG_R21A cache_scope" not in c or "V26AL_R22_CACHE_SAFETY" not in d:
    sys.exit("R23_ABORT missing R21A/R22 prerequisite or already applied")
def replace(s,a,b,expected=1):
    if s.count(a)!=expected:
        sys.exit(f"R23_ABORT expected {expected} anchor(s), got {s.count(a)}: {a[:100]!r}")
    return s.replace(a,b)
# Only the duplicate size-based loader gets actual scan context. The public
# generic loader and by-path loader retain their original behaviour.
c=replace(c,"mod cleaning;","mod cleaning;\npub(crate) mod r23;")
call="load_cache_from_file_generalized(cache_file_name, delete_outdated_cache, check_file)"
c=replace(c,call,call[:-1]+", &mut r23::Plan::default())",2)
signature='''pub fn load_cache_from_file_generalized_by_size<T>(
    cache_file_name: &str,
    delete_outdated_cache: bool,
    cache_not_converted: &BTreeMap<u64, Vec<T>>,
) -> (Messages, Option<BTreeMap<u64, Vec<T>>>)
where
    for<'a> T: Deserialize<'a> + ResultEntry + Sized + Send + Sync + Clone,
{'''
new=signature+'''
    load_cache_by_size_r23(cache_file_name, delete_outdated_cache, cache_not_converted, &mut r23::Plan::default())
}

fn load_cache_by_size_r23<T>(
    cache_file_name: &str,
    delete_outdated_cache: bool,
    cache_not_converted: &BTreeMap<u64, Vec<T>>,
    r23_plan: &mut r23::Plan,
) -> (Messages, Option<BTreeMap<u64, Vec<T>>>)
where
    for<'a> T: Deserialize<'a> + ResultEntry + Sized + Send + Sync + Clone,
{'''
c=replace(c,signature,new)
# Replace the second (by-size) inner call, not the by-path wrapper.
anchor="    let (text_messages, vec_loaded_cache) = "+call[:-1]+", &mut r23::Plan::default());"
if c.count(anchor)!=2: sys.exit("R23_ABORT unexpected generic cache calls")
pos=c.index(anchor,c.index("fn load_cache_by_size_r23"))
c=c[:pos]+c[pos:].replace(anchor,"    let (text_messages, vec_loaded_cache) = "+call[:-1]+", r23_plan);",1)
c=replace(c,"fn load_cache_from_file_generalized<T, F>(cache_file_name: &str, delete_outdated_cache: bool, check_func: F) -> (Messages, Option<Vec<T>>)","fn load_cache_from_file_generalized<T, F>(cache_file_name: &str, delete_outdated_cache: bool, check_func: F, r23_plan: &mut r23::Plan) -> (Messages, Option<Vec<T>>)")
# R23 never mixes the legacy experimental V26X/R21 controls with production.
c=replace(c,'let v26x_remote_root = if cache_file_name.starts_with("cache_duplicates_Blake3_") {','let v26x_remote_root = if !r23_plan.requested && cache_file_name.starts_with("cache_duplicates_Blake3_") {')
c=replace(c,"let r21_profile_enabled = r21_cache_profile_allowed(","let r21_profile_enabled = !r23_plan.requested && r21_cache_profile_allowed(")
c=replace(c,"        let effective_delete_outdated = effective_delete_outdated || r21_force_cleanup;","""        let effective_delete_outdated = effective_delete_outdated || r21_force_cleanup;
        r23_plan.select(cache_file_name, delete_outdated_cache, should_clean);
        let effective_delete_outdated = match r23_plan.action {
            r23::Action::Fast | r23::Action::Full => true,
            r23::Action::Idle => false,
            r23::Action::Standard => effective_delete_outdated,
        };
        let r23_skipped = std::sync::atomic::AtomicUsize::new(0);""")
c=replace(c,"                    if skip_remote_probe {\n                        v26x_skipped.fetch_add(1, std::sync::atomic::Ordering::Relaxed);","""                    let r23_skip = r23_plan.action == r23::Action::Fast
                        && r23_plan.matches(file_entry.get_path());
                    if r23_skip {
                        r23_skipped.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                    } else if skip_remote_probe {
                        v26x_skipped.fetch_add(1, std::sync::atomic::Ordering::Relaxed);""")
c=replace(c,"        if effective_delete_outdated && !r21_force_cleanup {\n            update_cleaning_timestamp(cache_file_name);\n        }","""        if r23_plan.requested {
            debug!("NAS_DIAG_R23 result cache={} action={} skipped_exists={} entries_before={} entries_after={}",
                cache_file_name, r23_plan.action.label(), r23_skipped.load(std::sync::atomic::Ordering::Relaxed),
                initial_number_of_entries, vec_loaded_entries.len());
        }
        // R23 commits timestamps only after a successful corresponding cache save.
        if effective_delete_outdated && !r21_force_cleanup && !r23_plan.action.managed() {
            update_cleaning_timestamp(cache_file_name);
        }
        r23_plan.loaded = true;""")
anchor="    let (messages, loaded_items) = load_cache_from_file_generalized_by_size::<K>(cache_file_name, common_data.get_delete_outdated_cache(), &items_to_check);"
c=replace(c,anchor,"""    common_data.get_cd_mut().r23_pending_maintenance.remove(cache_file_name);
    let mut r23_plan = r23::Plan::from_scan(cache_file_name, common_data.get_cd());
    let (messages, loaded_items) = load_cache_by_size_r23::<K>(cache_file_name, common_data.get_delete_outdated_cache(), &items_to_check, &mut r23_plan);
    if r23_plan.loaded && r23_plan.action.managed() {
        common_data.get_cd_mut().r23_pending_maintenance.insert(cache_file_name.to_string(), r23_plan.action);
    }""")
# Clear stale per-finder state even if cache use was disabled on a later run.
a = "    if !use_cache {\n        return (Default::default(), Default::default(), items_to_check);\n    }\n\n    common_data.get_cd_mut().r23_pending_maintenance.remove(cache_file_name);"
c=replace(c,a,"    common_data.get_cd_mut().r23_pending_maintenance.remove(cache_file_name);\n    if !use_cache {\n        return (Default::default(), Default::default(), items_to_check);\n    }")
# Never advance a pending cleanup on a failed write. Explicitly check binary/
# JSON writer flush rather than relying on BufWriter's silent Drop.
c=replace(c,"use std::io::{BufReader, BufWriter};","use std::io::{BufReader, BufWriter, Write};")
c=replace(c,'let writer = BufWriter::new(file_handler.expect("Cannot fail, because for saving, this always exists"));','let mut writer = BufWriter::new(file_handler.expect("Cannot fail, because for saving, this always exists"));')
c=replace(c,"if let Err(e) = options.serialize_into(writer, &hashmap_to_save) {","if let Err(e) = options.serialize_into(&mut writer, &hashmap_to_save).and_then(|()| writer.flush().map_err(|e| Box::new(bincode::ErrorKind::Io(e)))) {")
c=replace(c,"let writer = BufWriter::new(file_handler_json);","let mut writer = BufWriter::new(file_handler_json);")
c=replace(c,"if let Err(e) = serde_json::to_writer(writer, &hashmap_to_save) {","if let Err(e) = serde_json::to_writer(&mut writer, &hashmap_to_save).and_then(|()| writer.flush().map_err(serde_json::Error::io)) {")
t=replace(t,"    pub(crate) hide_hard_links: bool,","    pub(crate) hide_hard_links: bool,\n    pub(crate) r23_pending_maintenance: std::collections::BTreeMap<String, crate::common::cache::r23::Action>,")
t=replace(t,"            hide_hard_links: false,","            hide_hard_links: false,\n            r23_pending_maintenance: Default::default(),")
# The two actual duplicate writers consume their own per-finder pending action.
for pre,indent in [(True,"            "),(False,"        ")]:
    flag=str(pre).lower()
    key=f"{indent}let messages = save_cache_to_file_generalized(\n{indent}    &get_duplicate_cache_file(self.get_params().hash_type, {flag}),"
    start=d.find(key)
    if start<0 or d.count(key)!=1: sys.exit("R23_ABORT duplicate save anchor")
    end=d.index(indent+"self.get_text_messages_mut().extend_with_another_messages(messages);", start)
    d=d[:end]+f"{indent}crate::common::cache::r23::finish(self.get_cd_mut(), &get_duplicate_cache_file(self.get_params().hash_type, {flag}), &messages);\n"+d[end:]
# Avoid simultaneous mutable/immutable self borrows at finish.
for flag in ["true","false"]:
    a=f"crate::common::cache::r23::finish(self.get_cd_mut(), &get_duplicate_cache_file(self.get_params().hash_type, {flag}), &messages);"
    indent="            " if flag=="true" else "        "
    d=replace(d,a,f"let r23_cache_name = get_duplicate_cache_file(self.get_params().hash_type, {flag});\n{indent}crate::common::cache::r23::finish(self.get_cd_mut(), &r23_cache_name, &messages);")
# Extend the existing test-only fixture oracle; ordinary R22 invocations still
# use their legacy profile. R23 cases invoke the production code, never a mock.
r22_at=d.index("// V26AL_R22_CACHE_SAFETY")
r22_prefix,d=d[:r22_at],d[r22_at:]
d=replace(d,'        let mode = env("KROKIET_R21_CACHE_PROFILE");',"""        let r23_case = std::env::var_os("KROKIET_R23_TEST_ACTION").is_some();
        let mode = if r23_case { env("KROKIET_R23_TEST_LABEL") } else { env("KROKIET_R21_CACHE_PROFILE") };
        let expected_action = if r23_case { env("KROKIET_R23_TEST_ACTION") } else { mode.clone() };""")
d=replace(d,'        if mode == "fast" {\n            assert_eq!(env("KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT"), IN_BASE);','''        if r23_case {
            assert!(std::env::var_os("KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT").is_none());
            assert!(std::env::var_os("KROKIET_R21_CACHE_PROFILE").is_none());
            assert_eq!(env("KROKIET_R23_VERIFIED"), "verified-synology-data-share");
        } else if mode == "fast" {
            assert_eq!(env("KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT"), IN_BASE);''')
d=replace(d,'"added" | "outside" | "reconnected" =>','"added" | "outside" | "reconnected" | "idle" | "missing-marker" | "expired-marker" | "future-marker" | "malformed-marker" | "manual-full" | "scope-fallback" | "cleanup-disabled" =>')
d=replace(d,'let roots = if case == "seed" {','let roots = if matches!(case.as_str(), "seed" | "scope-fallback") {')
d=replace(d,'        finder.set_delete_outdated_cache(true);','        finder.set_delete_outdated_cache(case != "cleanup-disabled");')
d=replace(d,'            if matches!(case.as_str(), "outside" | "reconnected") {\n                assert!(!names.contains("out/o1.dat"), "R22 stale outside-scope entry was not pruned");','''            if matches!(case.as_str(), "outside" | "reconnected" | "idle" | "missing-marker" | "expired-marker" | "future-marker" | "malformed-marker" | "manual-full" | "scope-fallback" | "cleanup-disabled") {
                assert_eq!(names.contains("out/o1.dat"), matches!(case.as_str(), "idle" | "cleanup-disabled"), "R23 outside-scope entry policy mismatch");''')
d=replace(d,'assert_eq!(names.contains("in/a3.dat"), mode == "fast",','assert_eq!(names.contains("in/a3.dat"), if r23_case { matches!(expected_action.as_str(), "fast" | "idle") || case == "cleanup-disabled" } else { mode == "fast" },')
d=r22_prefix+d
# New implementation stored beside the wrapper patch; no raw upstream source is vendored.
module_src=Path(__file__).with_name("r23-production-cache.rs").read_text(encoding="utf-8")
changes=[(cache,c),(common,t),(core,d),(module,module_src)]
for rel in ("krokiet/ui/main_window.slint","krokiet/ui/screens/about.slint","krokiet/ui/popups/popup_search_method_r2.slint"):
    p=root/rel
    changes.append((p,replace(p.read_text(encoding="utf-8"),"Build v2.6AL-R22-NAS","Build v2.6AL-R23-NAS")))
for p,s in changes:p.write_text(s,encoding="utf-8")
print("R23_PRODUCTION_CACHE applied: opt-in verified scan scope; full clean marker only on successful save")
