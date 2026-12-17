#!/usr/bin/env python3
"""R17: mapped Synology-share mutation tests using R16's test-only native-query gate."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r17-synology-mapped.py czkawka")
root=Path(sys.argv[1])
p=root/"czkawka_core/src/tools/duplicate/tests.rs"
s=p.read_text(encoding="utf-8")
if "V26AL_R17_MAPPED_SHARE" in s:sys.exit("R17_ABORT already applied")
if "v26al_r16_mid_enumeration_fault" not in s:sys.exit("R17_ABORT R16 prerequisite missing")
s+=r'''

// V26AL_R17_MAPPED_SHARE: runs only inside the disposable W:\ child
// verified by the Windows host as \\192.168.45.21\data.
#[cfg(target_family = "windows")]
#[test]
fn v26al_r17_mapped_synology_mid_enumeration() {
    use crate::common::model::FileEntry;
    use crate::tools::duplicate::{filter_hard_links_profiled,V26MDirectoryCache};
    use std::path::{Path,PathBuf};
    let Some(root)=std::env::var_os("KROKIET_R17_FIXTURE_DIR").map(PathBuf::from) else {
        println!("R17_SKIPPED no explicit disposable mapped-drive fixture");return;
    };
    assert_eq!(std::env::var("KROKIET_R17_ACK").as_deref(),Ok("owned-disposable-w-drive-child-only"));
    assert_eq!(std::env::var("KROKIET_R16_GATE_ACK").as_deref(),Ok("isolated-localhost-only"),
        "R16 hook must be enabled only for the controlled R17 test");
    // R16 test-only gate text is reused here; this acknowledgement is just
    // a hook activation key, NOT a claim that this test is on localhost.
    assert!(root.starts_with(Path::new("W:\\")),
        "R17 refuses non-W drive fixture");
    assert_eq!(root.parent(),Some(Path::new("W:\\")),
        "R17 permits one direct child only");
    assert!(root.file_name().unwrap().to_string_lossy().starts_with("Krokiet_R17_Test_"));
    assert!(root.is_dir());
    assert!(!fs::symlink_metadata(&root).unwrap().file_type().is_symlink());
    let mode=std::env::var("KROKIET_R17_EXPECT").expect("R17 mode must be explicit");
    assert!(mode=="delete"||mode=="mutate");
    let originals=vec!["fixture_0000.dat","fixture_0001.dat"];
    let entries=originals.into_iter().map(|name|FileEntry {
        path:root.join(name),size:64,modified_date:1
    }).collect();
    let (retained,probe)=filter_hard_links_profiled(entries,&V26MDirectoryCache::default());
    assert_eq!(retained.len(),2,"unknown/stale identities must not discard candidates");
    assert!(probe.v26l_directory_queries>0,"directory identity enumeration was not exercised");
    match mode.as_str() {
        "delete"=>{
            assert!(!root.join("fixture_0000.dat").exists(),
                "host did not remove the file while enumeration was paused");
            println!("R17_PASS SYNOLOGY_MAPPED_DELETE_DURING_ENUM retained=2 queries={} errors={} hits={} no_group_parity_claim=true",
                probe.v26l_directory_queries,probe.v26l_directory_errors,probe.v26l_directory_hits);
        },
        "mutate"=>{
            let bytes=fs::read(root.join("fixture_0000.dat")).unwrap();
            assert_eq!(bytes,vec![97u8;64],"host did not modify file during enumeration");
            println!("R17_PASS SYNOLOGY_MAPPED_MUTATE_DURING_ENUM retained=2 queries={} errors={} hits={} no_group_parity_claim=true",
                probe.v26l_directory_queries,probe.v26l_directory_errors,probe.v26l_directory_hits);
        },
        _=>unreachable!(),
    };
}
'''
# The R16 test gate does not affect the shipped production executable.
labels=[]
for relative in [
 "krokiet/ui/main_window.slint",
 "krokiet/ui/screens/about.slint",
 "krokiet/ui/popups/popup_search_method_r2.slint"]:
 f=root/relative
 t=f.read_text(encoding="utf-8")
 old="Build v2.6AL-R16-NAS"
 if t.count(old)!=1:sys.exit("R17_ABORT unexpected GUI label: "+relative)
 labels.append((f,t.replace(old,"Build v2.6AL-R17-NAS",1)))
p.write_text(s,encoding="utf-8")
for f,t in labels:f.write_text(t,encoding="utf-8")
print("R17_MAPPED_SHARE_TEST_INSTALLED conditional_only=1")
