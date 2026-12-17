#!/usr/bin/env python3
"""R16 test-only rendezvous immediately after an actual directory-query batch."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r16-enumeration-races.py czkawka")
root=Path(sys.argv[1])
m=root/"czkawka_core/src/tools/duplicate/mod.rs"
t=root/"czkawka_core/src/tools/duplicate/tests.rs"
a=m.read_text(encoding="utf-8");b=t.read_text(encoding="utf-8")
if "V26AL_R16_ENUMERATION_GATE" in a or "v26al_r16_mid_enumeration_fault" in b:
    sys.exit("R16_ABORT already applied")
needle='''            seen_any = true;
            let bytes = unsafe { std::slice::from_raw_parts(storage.as_ptr().cast::<u8>(), BUFFER_BYTES) };'''
if a.count(needle)!=1:sys.exit("R16_ABORT unknown v26L identity source; no changes")
hook=r'''            seen_any = true;
            // V26AL_R16_ENUMERATION_GATE: test binaries ONLY. The shipped
            // GUI does not contain this hook or environment access.
            #[cfg(test)]
            if let Some(gate)=std::env::var_os("KROKIET_R16_GATE_DIR") {
                use std::time::{Duration,Instant};
                let folder=std::path::PathBuf::from(gate);
                if std::env::var("KROKIET_R16_GATE_ACK").as_deref()
                    != Ok("isolated-localhost-only") {
                    panic!("R16 missing explicit test-only gate acknowledgement");
                }
                let ready=folder.join("ready");
                let resume=folder.join("resume");
                if !ready.exists() {
                    std::fs::write(&ready, b"after_first_GetFileInformationByHandleEx").expect("R16 write gate marker");
                    println!("R16_GATE_AFTER_FIRST_BATCH");
                    let start=Instant::now();
                    while !resume.is_file() {
                        if start.elapsed()>Duration::from_secs(45) {
                            panic!("R16 gate timeout: host failed to apply an isolated SMB fault");
                        }
                        std::thread::sleep(Duration::from_millis(20));
                    }
                    println!("R16_GATE_RESUMED");
                }
            }
            let bytes = unsafe { std::slice::from_raw_parts(storage.as_ptr().cast::<u8>(), BUFFER_BYTES) };'''
a=a.replace(needle,hook,1)
b+=r'''

// Real Windows kernel directory enumeration has already returned its first
// batch when the host receives the test-only ready marker. The host then
// removes or denies ONLY its unique localhost SMB test share, before this
// worker continues the next GetFileInformationByHandleEx call.
#[cfg(target_family = "windows")]
#[test]
fn v26al_r16_mid_enumeration_fault() {
    use crate::common::model::FileEntry;
    use crate::tools::duplicate::{filter_hard_links_profiled, V26MDirectoryCache};
    let Some(unc)=std::env::var_os("KROKIET_R16_UNC_ROOT") else {
        println!("R16_SKIPPED no isolated UNC test share");return;
    };
    let root=std::path::PathBuf::from(unc);
    assert!(root.to_string_lossy().starts_with(r"\\localhost\KrokietR16_"),
        "R16 refuses anything other than its localhost disposable share");
    assert_eq!(std::env::var("KROKIET_R16_GATE_ACK").as_deref(),Ok("isolated-localhost-only"));
    assert!(std::env::var_os("KROKIET_R16_GATE_DIR").is_some());
    let files=vec!["fixture_0000.dat","fixture_0001.dat"];
    let entries=files.into_iter().map(|name|FileEntry {
        path:root.join(name),size:64,modified_date:1
    }).collect();
    let (retained,probe)=filter_hard_links_profiled(entries,&V26MDirectoryCache::default());
    assert_eq!(retained.len(),2,"unknown identity must not discard candidates");
    assert!(probe.v26l_directory_queries>0,"optimized enumeration not exercised");
    if std::env::var("KROKIET_R16_EXPECT").as_deref()==Ok("mutate") {
        println!("R16_PASS MID_ENUMERATION_CHURN_SMOKE queries={} errors={} hits={} retained=2 no_consistency_claim=true",
            probe.v26l_directory_queries,probe.v26l_directory_errors,probe.v26l_directory_hits);
    } else if probe.v26l_directory_errors>0 {
        assert_eq!(probe.v26l_directory_hits,0,"partial enumeration must not be accepted");
        println!("R16_PASS MID_ENUMERATION_FAILSAFE queries={} errors={} hits=0 retained=2",
            probe.v26l_directory_queries,probe.v26l_directory_errors);
    } else {
        println!("R16_FAULT_NOT_REPRODUCED directory enumeration completed despite test-share fault");
        panic!("R16 fault did not interrupt directory query; cannot mark passed");
    }
}
'''
ui=[]
for rel in ["krokiet/ui/main_window.slint","krokiet/ui/screens/about.slint","krokiet/ui/popups/popup_search_method_r2.slint"]:
    p=root/rel;c=p.read_text(encoding="utf-8")
    if c.count("Build v2.6AL-R15-NAS")!=1:sys.exit("R16_ABORT UI label mismatch "+rel)
    ui.append((p,c.replace("Build v2.6AL-R15-NAS","Build v2.6AL-R16-NAS",1)))
m.write_text(a,encoding="utf-8");t.write_text(b,encoding="utf-8")
for p,c in ui:p.write_text(c,encoding="utf-8")
print("R16_ENUM_GATE_INSTALLED cfg_test_only=1 immediately_after_first_kernel_directory_query=1")
