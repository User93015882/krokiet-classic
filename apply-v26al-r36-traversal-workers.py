#!/usr/bin/env python3
"""Extend the already scoped R28 worker selector; no directory or identity changes."""
from pathlib import Path
import sys
if len(sys.argv)!=2:
    sys.exit("Usage: apply-v26al-r36-traversal-workers.py czkawka")
p=Path(sys.argv[1])/'czkawka_core/src/common/dir_traversal.rs'
s=p.read_text(encoding='utf-8')
def edit(old,new):
    global s
    if s.count(old)!=1:
        sys.exit(f"R36_ABORT anchor {old[:100]!r}: {s.count(old)}")
    s=s.replace(old,new)
edit('        "4x4" => Some((4,4)),','        "4x4" => Some((4,4)),\n        // R36: isolate traversal concurrency; hardlink concurrency stays at two.\n        "5x2" => Some((5,2)),\n        "6x2" => Some((6,2)),')
edit('        Some("4x3") => "4x3", Some("4x4") => "4x4", Some(_) => "invalid" };',
     '        Some("4x3") => "4x3", Some("4x4") => "4x4",\n        Some("5x2") => "5x2", Some("6x2") => "6x2", Some(_) => "invalid" };')
edit('    let r28_conflict = requested || r27_schedule_requested()\n        || std::env::var_os("KROKIET_R26_IDENTITY_PROFILE").is_some();',
     '''    // R36 candidate cannot combine with independent experimental modes.
    let r36_conflict = matches!(r28_profile, Some("5x2" | "6x2"))
        && ["KROKIET_R29_IDENTITY_SHADOW", "KROKIET_R30_TRAVERSAL_SHADOW",
            "KROKIET_R31_NATIVE_TRAVERSAL", "KROKIET_R32_FRESHNESS_SHADOW",
            "KROKIET_R33_HARDLINK_SCHEDULE", "KROKIET_R34_QUERY_PROFILE",
            "KROKIET_R35_SINGLETON_PROFILE", "KROKIET_V26Q_FAST_ROOT",
            "KROKIET_V26U_LARGE_DIR_LIST", "KROKIET_V26Q_VALIDATE_ROOT"]
            .iter().any(|name| std::env::var_os(name).is_some());
    let r28_conflict = requested || r27_schedule_requested() || r36_conflict
        || std::env::var_os("KROKIET_R26_IDENTITY_PROFILE").is_some();''')
edit('    #[test]\n    fn r25_worker_selection_is_bounded_and_scoped() {',
     '''    #[test]
    fn r36_traversal_profiles_keep_hardlinks_fixed_and_fail_closed() {
        for (profile,t) in [("5x2",5),("6x2",6)] {
            assert_eq!(r28_worker_choice(MetadataStage::Traversal,Some(profile),true,false),(Some(t),"verified"));
            assert_eq!(r28_worker_choice(MetadataStage::Hardlinks,Some(profile),true,false),(Some(2),"verified"));
            for (stage,default) in [(MetadataStage::Traversal,4),(MetadataStage::Hardlinks,2)] {
                assert_eq!(r28_worker_choice(stage,Some(profile),false,false),(Some(default),"scope"));
                assert_eq!(r28_worker_choice(stage,Some(profile),true,true),(Some(default),"conflict"));
                for invalid in ["7x2","8x2","5x3","6x4","6x2 ","5X2"] {
                    assert_eq!(r28_worker_choice(stage,Some(invalid),true,false),(Some(default),"invalid"));
                }
            }
        }
    }
    #[test]
    fn r25_worker_selection_is_bounded_and_scoped() {''')
p.write_text(s,encoding='utf-8')
print("R36 applied: scoped 5x2 / 6x2 worker profiles; defaults and traversal logic unchanged")
