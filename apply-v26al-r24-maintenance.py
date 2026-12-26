#!/usr/bin/env python3
"""R24 persistent NAS maintenance control and deferred post-scan commit."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r24-maintenance.py czkawka")
root=Path(sys.argv[1]); here=Path(__file__).parent
files={}
def get(rel):
    p=root/rel
    if p not in files:files[p]=p.read_text(encoding="utf-8")
    return files[p]
def put(rel,s):files[root/rel]=s
def rep(s,a,b,n=1):
    if s.count(a)!=n:sys.exit(f"R24_ABORT expected {n} anchor(s), got {s.count(a)}: {a[:135]!r}")
    return s.replace(a,b)
def edit(rel,a,b,n=1):put(rel,rep(get(rel),a,b,n))
cache="czkawka_core/src/common/cache.rs"
common="czkawka_core/src/common/tool_data.rs"
policy="czkawka_core/src/common/cache/r23.rs"
core="czkawka_core/src/tools/duplicate/core.rs"
traits="czkawka_core/src/tools/duplicate/traits.rs"
if "NAS_DIAG_R23 committed" not in get(policy):sys.exit("R24_ABORT R23 required")
edit(cache,"pub(crate) mod r23;","pub(crate) mod r23;\npub mod r24;")
edit(cache,"r23_pending_maintenance.insert(cache_file_name.to_string(), r23_plan.action);","r23_pending_maintenance.insert(cache_file_name.to_string(), r23_plan.pending());")
edit(common,"pub(crate) r23_pending_maintenance: std::collections::BTreeMap<String, crate::common::cache::r23::Action>,",
'''pub(crate) r23_pending_maintenance: std::collections::BTreeMap<String, crate::common::cache::r23::Pending>,
    pub(crate) r24_saved_maintenance: std::collections::BTreeMap<String, crate::common::cache::r23::Pending>,''')
edit(common,"r23_pending_maintenance: Default::default(),","r23_pending_maintenance: Default::default(),\n            r24_saved_maintenance: Default::default(),")
put(policy,(here/"r24-cache-policy.rs").read_text(encoding="utf-8"))
put("czkawka_core/src/common/cache/r24.rs",(here/"r24-maintenance.rs").read_text(encoding="utf-8"))
edit(traits,"        let start_time = Instant::now();\n\n        let () = (|| {",
'''        let start_time = Instant::now();
        crate::common::cache::r23::begin_scan(self.get_cd_mut());
        let mut r24_completed = false;

        let () = (|| {''')
edit(traits,'''            if self.delete_files(stop_flag, progress_sender) == WorkContinueStatus::Stop {
                self.common_data.stopped_search = true;
            }
        })();''','''            if self.delete_files(stop_flag, progress_sender) == WorkContinueStatus::Stop {
                self.common_data.stopped_search = true;
            } else {
                r24_completed = true;
            }
        })();
        crate::common::cache::r23::commit_scan(self.get_cd_mut(),
            stop_flag.load(std::sync::atomic::Ordering::Relaxed), r24_completed);''')
# Test-only interruption after a real prehash cache write. No production hook.
edit(core,"        self.prehash_save_cache_at_exit(loaded_hash_map, &combined);",
'''        self.prehash_save_cache_at_exit(loaded_hash_map, &combined);
        #[cfg(all(test, target_family = "windows"))]
        if std::env::var_os("KROKIET_R24_TEST_INTERRUPT").is_some()
            && std::env::var_os("KROKIET_R22_NONCE").is_some()
            && std::env::var("KROKIET_R22_ACK").ok().as_deref()==Some("verified-synology-owned-fixtures-only")
        {
            stop_flag.store(true,std::sync::atomic::Ordering::Relaxed);
            log::debug!("NAS_DIAG_R24 test_interrupt_after_prehash_save");
            return WorkContinueStatus::Stop;
        }''')
# Extend R22/R23 exact-membership oracle for persistent-state tests, preserving
# all ordinary R22/R23 test modes. Each R24 invocation is a new process.
d=get(core); at=d.index("// V26AL_R22_CACHE_SAFETY"); prefix,d=d[:at],d[at:]
d=rep(d,'        let r23_case = std::env::var_os("KROKIET_R23_TEST_ACTION").is_some();',
'''        let r24_case = std::env::var_os("KROKIET_R24_TEST_STAGE").is_some();
        let r23_case = std::env::var_os("KROKIET_R23_TEST_ACTION").is_some();''')
d=rep(d,'''        if r23_case {
            assert!(std::env::var_os("KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT").is_none());''',
'''        if r24_case {
            assert!(std::env::var_os("KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT").is_none());
            assert!(std::env::var_os("KROKIET_R21_CACHE_PROFILE").is_none());
            assert!(std::env::var_os("KROKIET_R23_VERIFIED").is_none());
        } else if r23_case {
            assert!(std::env::var_os("KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT").is_none());''')
d=rep(d,'''        setup_logger(true, "r22-engine", filtering_messages);''',
'''        setup_logger(true, "r22-engine", filtering_messages);
        if r24_case {
            use crate::common::cache::r24;
            let op=env("KROKIET_R24_TEST_OP");
            match op.as_str() {
                "enable" => r24::set_fast_enabled(true).unwrap(),
                "disable" => r24::set_fast_enabled(false).unwrap(),
                "request" => r24::request_full().unwrap(),
                "cancel" => r24::cancel_full().unwrap(),
                "none" => {},
                _ => panic!("Unknown R24 operation"),
            }
            let state=r24::status();
            println!("R24_STATE before enabled={} pending={} override={}",state.fast_enabled,state.pending_count,state.override_active);
        }''')
d=rep(d,'''        finder.search(&Arc::new(AtomicBool::new(false)), None);

        if case == "unavailable" {''',
'''        finder.search(&Arc::new(AtomicBool::new(false)), None);
        if r24_case {
            let state=crate::common::cache::r24::status();
            println!("R24_STATE after enabled={} pending={} override={}",state.fast_enabled,state.pending_count,state.override_active);
            if std::env::var_os("KROKIET_R24_TEST_INTERRUPT").is_some() {
                assert!(finder.get_stopped_search(),"R24 interruption not reported");
                assert!(finder.get_text_messages().critical.is_none(),"Unexpected critical error");
                println!("R24_INTERRUPTED verified=true");
                return;
            }
        }

        if case == "unavailable" {''')
d=rep(d,'''        for prehash in [true, false] {
            let names = cache_names(&cache, prehash, &inside_name, &outside_name);''',
'''        for prehash in [true, false] {
            let names = cache_names(&cache, prehash, &inside_name, &outside_name);
            if r24_case {
                // Fixture cache is reused across separate launches. After its
                // initial full cleanup neither deleted path may reappear.
                assert!(!names.contains("in/a3.dat"), "R24 stale inside row reappeared");
                assert!(!names.contains("out/o1.dat"), "R24 stale outside row reappeared");
                assert!(names.contains("out/o2.dat"), "R24 live outside row lost");
                continue;
            }''')
put(core,prefix+d)
# UI uses an explicit global preference rather than adding per-preset settings.
state="krokiet/ui/globals/gui_state.slint"
edit(state,"export global GuiState {",'''export global GuiState {
    // R24 persistent maintenance settings, populated by Rust.
    in-out property <bool> r24_fast_enabled: false;
    in-out property <bool> r24_pending: false;
    in-out property <bool> r24_override_active: false;
    in-out property <bool> r24_busy: false;
    in-out property <string> r24_last_full: "";
    in-out property <string> r24_next_full: "";
    in-out property <string> r24_status: "";
    in-out property <string> r24_notice: "";
    callback r24_set_fast(bool);
    callback r24_request_full();
    callback r24_cancel_full();''')
settings="krokiet/ui/screens/settings_list.slint"
edit(settings,'''            HeaderText {
                text <=> Translations.settings_cache_header_text;
            }

            Button {
                text <=> Translations.settings_clean_cache_button_text;''','''            HeaderText {
                text: "NAS cache maintenance";
            }
            CheckBox {
                height: SettingsSize.item_height;
                text: "Enable Fast NAS cache maintenance (verified W: share)";
                checked <=> GuiState.r24_fast_enabled;
                enabled: !GuiState.r24_busy && !GuiState.r24_override_active;
                toggled => { GuiState.r24_set_fast(self.checked); }
            }
            Text {
                text: GuiState.r24_status;
                wrap: word-wrap;
                font-size: FontSizes.normal;
            }
            Text {
                text: GuiState.r24_last_full;
                wrap: word-wrap;
                font-size: FontSizes.normal;
            }
            Text {
                text: GuiState.r24_next_full;
                wrap: word-wrap;
                font-size: FontSizes.normal;
            }
            HorizontalLayout {
                spacing: 8px;
                Button {
                    text: "Full cleanup on next scan";
                    enabled: !GuiState.r24_busy && !GuiState.r24_override_active;
                    clicked => { GuiState.r24_request_full(); }
                }
                Button {
                    text: "Cancel queued cleanup";
                    enabled: GuiState.r24_pending && !GuiState.r24_busy && !GuiState.r24_override_active;
                    clicked => { GuiState.r24_cancel_full(); }
                }
            }
            Text {
                text: "Applies only to eligible recursive BLAKE3 duplicate scans. No source files are deleted. Automatic cache cleanup must be enabled.";
                font-size: FontSizes.normal;
                wrap: word-wrap;
            }
            if GuiState.r24_notice != "": Text {
                text: GuiState.r24_notice;
                font-size: FontSizes.normal;
                wrap: word-wrap;
            }
            HeaderText {
                text <=> Translations.settings_cache_header_text;
            }

            Button {
                text <=> Translations.settings_clean_cache_button_text;''')
main="krokiet/src/main.rs"
edit(main,"mod connect_clean_cache;","mod connect_clean_cache;\nmod r24_gui_maintenance;")
edit(main,"    connect_clean_cache(&app, task_sender);","    connect_clean_cache(&app, task_sender);\n    let _r24_maintenance_timer = r24_gui_maintenance::connect(&app);")
put("krokiet/src/r24_gui_maintenance.rs",(here/"r24-gui-maintenance.rs").read_text(encoding="utf-8"))
for rel in ("krokiet/ui/main_window.slint","krokiet/ui/screens/about.slint","krokiet/ui/popups/popup_search_method_r2.slint"):
    edit(rel,"Build v2.6AL-R23-NAS","Build v2.6AL-R24-NAS")
for p,s in files.items():p.write_text(s,encoding="utf-8")
print("R24_OK persistent opt-in, queued full requests, post-scan maintenance commit and Settings panel")
