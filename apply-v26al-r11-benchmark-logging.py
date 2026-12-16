#!/usr/bin/env python3
"""R11 diagnostic-only benchmark identification for NAS comparisons.
No scanner logic, cache selection or Windows identity methods are modified.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r11-benchmark-logging.py czkawka")
base=Path(sys.argv[1])
core=base/"czkawka_core/src/tools/duplicate/core.rs"
progress=base/"krokiet/src/connect_progress_receiver.rs"
main=base/"krokiet/ui/main_window.slint"
about=base/"krokiet/ui/screens/about.slint"
popup=base/"krokiet/ui/popups/popup_search_method_r2.slint"
paths=(core,progress,main,about,popup)
if any(not p.is_file() for p in paths):sys.exit("R11_ABORT required source missing")
d={p:p.read_text(encoding="utf-8") for p in paths}
if any("V26AL_R11_BENCHMARK_LOGGING" in s for s in d.values()):sys.exit("R11_ABORT already applied")
def one(p,old,new,label):
    n=d[p].count(old)
    if n!=1:sys.exit(f"R11_ABORT {label}: expected one anchor, found {n}; no changes")
    d[p]=d[p].replace(old,new,1)

# Backend entry is adjacent to the established, actual scan-scoped identity
# counts. This distinguishes a requested mode from effective configured roots.
needle='''                info!("NAS_DIAG_V26AH identity_scope configured_direct={} configured_directory={} candidate_files={} direct_matches={} directory_matches={} (process_environment; no_paths)",
                    configured_direct.is_some(), configured_directory.is_some(), candidate_files,
                    direct_matches, directory_matches);'''
addon=r'''
                // V26AL_R11_BENCHMARK_LOGGING: do not trust launcher labels.
                // Emit requested name and independently determined effective mode.
                let requested_mode = std::env::var("KROKIET_BENCHMARK_MODE").unwrap_or_default();
                let requested_mode = match requested_mode.as_str() {
                    "baseline" | "direct" | "directory" => requested_mode.as_str(),
                    _ => "unlabelled",
                };
                let effective_mode = if directory_matches > 0 {
                    "directory"
                } else if direct_matches > 0 {
                    "direct"
                } else {
                    "baseline"
                };
                let single_candidate_opt_in = std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT")
                    .as_deref() == Some(std::ffi::OsStr::new("1"));
                let directory_timing_opt_in = std::env::var_os("KROKIET_V26V_ID_TIMING")
                    .as_deref() == Some(std::ffi::OsStr::new("1"));
                let raw_run_id = std::env::var("KROKIET_BENCHMARK_RUN_ID").unwrap_or_default();
                let safe_run_id: String = raw_run_id.chars().take(64)
                    .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
                    .collect();
                let safe_run_id = if safe_run_id.is_empty() { "unlabelled" } else { &safe_run_id };
                info!("NAS_BENCHMARK_CONFIG run_id={} requested={} effective={} label_matches={} pid={} candidate_files={} direct_matches={} directory_matches={} single_candidate_direct={} directory_call_timing={} (no_paths; actual_process_environment)",
                    safe_run_id, requested_mode, effective_mode,
                    requested_mode == effective_mode,
                    std::process::id(), candidate_files, direct_matches, directory_matches,
                    single_candidate_opt_in, directory_timing_opt_in);
                if requested_mode != effective_mode {
                    log::warn!("NAS_BENCHMARK_CONFIG_MISMATCH run_id={} requested={} effective={} (configuration_warning)", safe_run_id, requested_mode, effective_mode);
                }
'''
one(core,needle,needle+"\n"+addon,"backend identity config context")

# The stage log and last scan report share one run_id and mode settings.
# Do not log user paths, and never let a diagnostic failure abort a scan.
helper=r'''
// V26AL_R11_BENCHMARK_LOGGING: shared descriptor for stage log and final report.
fn benchmark_descriptor() -> String {
    let declared = std::env::var("KROKIET_BENCHMARK_MODE").unwrap_or_default();
    let declared = match declared.as_str() {
        "baseline" | "direct" | "directory" => declared.as_str(),
        _ => "unlabelled",
    };
    let direct = std::env::var_os("KROKIET_V26K_DIRECT_FALLBACK_ROOT")
        .is_some_and(|v| !v.is_empty());
    let directory = direct && std::env::var_os("KROKIET_V26L_DIRECTORY_ID_ROOT")
        .is_some_and(|v| !v.is_empty());
    let effective = if directory { "directory" } else if direct { "direct" } else { "baseline" };
    let raw = std::env::var("KROKIET_BENCHMARK_RUN_ID").unwrap_or_default();
    let id: String = raw.chars().take(64)
        .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
        .collect();
    let id = if id.is_empty() { "unlabelled" } else { &id };
    let single = std::env::var_os("KROKIET_V26W_SINGLE_CANDIDATE_DIRECT")
        .as_deref() == Some(std::ffi::OsStr::new("1"));
    let timings = std::env::var_os("KROKIET_V26V_ID_TIMING")
        .as_deref() == Some(std::ffi::OsStr::new("1"));
    format!("run_id={id} requested={declared} configured={effective} label_matches={} pid={} single_candidate_direct={single} directory_timing={timings}",
        declared == effective, std::process::id())
}

fn write_benchmark_stage_start() {
    let Some(root) = std::env::var_os("LOCALAPPDATA") else { return; };
    let folder = PathBuf::from(root).join("KrokietClassic").join("logs");
    if fs::create_dir_all(&folder).is_err() { return; }
    let Ok(mut file) = OpenOptions::new().create(true).append(true)
        .open(folder.join("scan_stages.log")) else { return; };
    let now = Local::now().format("%Y-%m-%d %H:%M:%S%.3f");
    let _ = writeln!(file, "{now}\tBENCHMARK_START\t{}", benchmark_descriptor());
}

'''
anchor='''fn write_stage_event(event: &str, stage: &str, duration: Option<Duration>) {'''
one(progress,anchor,helper+anchor,"stage-log helper")
# Initiates a new benchmark record once per scan, not on every timer tick.
one(progress,'''            app.set_diagnostic_report_available(false);''',
'''            write_benchmark_stage_start();
            app.set_diagnostic_report_available(false);''',"start event")

# Insert descriptor after report's first line; keep the existing report
# formatter, stage history, cache metrics and durations untouched.
report_anchor='''    let _ = fs::write(folder.join("last_scan_report.txt"), report);'''
one(progress,report_anchor,'''    let report = report.replacen("Krokiet Classic scan report\\n",
        &format!("Krokiet Classic scan report\\nBenchmark configuration: {}\\n", benchmark_descriptor()), 1);
'''+report_anchor,"scan report header")

one(main,'title: "Krokiet 12.0.2  |  Build v2.6AL-R10-NAS";',
' title: "Krokiet 12.0.2  |  Build v2.6AL-R11-NAS";'.lstrip(),"window title")
one(about,'text: "Krokiet 12.0.2  |  Build v2.6AL-R10-NAS";',
'text: "Krokiet 12.0.2  |  Build v2.6AL-R11-NAS";',"About version")
one(popup,'Krokiet 12.0.2   •   Build v2.6AL-R10-NAS   •   Scan engine unchanged',
'Krokiet 12.0.2   •   Build v2.6AL-R11-NAS   •   Scan engine unchanged',"popup version")
for p,s in d.items():p.write_text(s,encoding="utf-8")
print("R11_OK benchmark config in core log, stage event and final report; scanning unaffected")
