#!/usr/bin/env python3
"""v2.6AF live monitor. Apply after all v2.6AE patches and the classic layout.

UI only: no changes to traversal, BLAKE3, SQLite or file operations.
Fail closed before writing if upstream source differs.
"""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    sys.exit("Usage: python apply-v26af-dashboard.py czkawka")
root = Path(sys.argv[1])
receiver = root / "krokiet/src/connect_progress_receiver.rs"
slint = root / "krokiet/ui/main_window.slint"
if not receiver.is_file() or not slint.is_file():
    sys.exit("V26AF_ABORT: missing expected UI sources")
r = receiver.read_text(encoding="utf-8")
s = slint.read_text(encoding="utf-8")
if "V26AF_LIVE_DASHBOARD" in r or "diagnostic_discovered_files" in s:
    sys.exit("V26AF_ABORT: patch already present")
def replace_once(src, old, new, label):
    count = src.count(old)
    if count != 1:
        sys.exit(f"V26AF_ABORT: {label}: expected one anchor, found {count}. No files changed.")
    return src.replace(old, new, 1)

# Read backend progress snapshots only. Never infer that network I/O is hung
# just because the scan stage has not emitted a progress event recently.
r = replace_once(r,
    "    let progress_for_receiver = last_progress.clone();",
    """    let progress_for_receiver = last_progress.clone();
    // V26AF_LIVE_DASHBOARD: stage-local rate snapshots, separate from I/O workers.
    let rate_state = Arc::new(Mutex::new(None::<(String, Instant, usize)>));
    let rate_for_receiver = rate_state.clone();""",
    "rate state")

r = replace_once(r,
    '            *progress_for_receiver.lock().expect("backend activity lock poisoned") = Some(Instant::now());',
    '''            *progress_for_receiver.lock().expect("backend activity lock poisoned") = Some(Instant::now());
            let rate_for_event = rate_for_receiver.clone();''',
    "progress callback state")

r = replace_once(r,
    '                let display = progress_data.to_display();',
    '''                // CollectingFiles reports discovered entries; other stages report
                // stage work, not additional discovered files.
                if matches!(progress_data.stage, czkawka_core::common::progress_data::ToolStage::CollectingFiles(_)) {
                    app.set_diagnostic_discovered_files(
                        format!("Files discovered: {}", progress_data.entries_checked).into());
                }

                // Rate is measured between backend progress snapshots, not fabricated
                // from the animation timer. It can remain unchanged while I/O blocks.
                let measured_at = Instant::now();
                let mut rate = rate_for_event.lock().expect("rate monitor lock poisoned");
                let key = format!("{:?}", progress_data.stage);
                let current = progress_data.entries_checked;
                if let Some((previous_stage, previous_at, previous_count)) = rate.as_ref() {
                    if previous_stage == &key {
                        let secs = measured_at.saturating_duration_since(*previous_at).as_secs_f64();
                        if secs >= 1.0 {
                            let per_second = current.saturating_sub(*previous_count) as f64 / secs;
                            app.set_diagnostic_processing_speed(format!("Stage processing: {per_second:.1} items/s (last interval)").into());
                            *rate = Some((key, measured_at, current));
                        }
                    } else {
                        app.set_diagnostic_processing_speed("Stage processing: collecting rate samples".into());
                        *rate = Some((key, measured_at, current));
                    }
                } else {
                    *rate = Some((key, measured_at, current));
                }
                drop(rate);
                let display = progress_data.to_display();''',
    "progress UI update")

r = replace_once(r,
    '''            Some(when) => format!("Last backend progress update: {}s ago", now.saturating_duration_since(when).as_secs()),
            None => "Worker activity: waiting for progress events".to_string(),''',
    '''            Some(when) => {
                let age = now.saturating_duration_since(when).as_secs();
                if age >= 15 {
                    format!("Monitor active | Backend update {age}s ago | I/O may be slow; scan state unknown")
                } else {
                    format!("Monitor active | Backend update {age}s ago")
                }
            }
            None => "Monitor active | Waiting for first backend progress event".to_string(),''',
    "independent heartbeat")

r = replace_once(r,
    '''            app.set_diagnostic_stage_history("Waiting for processing stages…".into());''',
    '''            app.set_diagnostic_stage_history("Waiting for processing stages…".into());
            app.set_diagnostic_discovered_files("Files discovered: awaiting enumeration".into());
            app.set_diagnostic_processing_speed("Stage processing: awaiting samples".into());''',
    "reset new scan counters")

s = replace_once(s,
    '    in-out property <string> diagnostic_worker_activity: "Worker activity: waiting for progress events";',
    '''    in-out property <string> diagnostic_worker_activity: "Worker activity: waiting for progress events";
    in-out property <string> diagnostic_discovered_files: "Files discovered: awaiting enumeration";
    in-out property <string> diagnostic_processing_speed: "Stage processing: awaiting samples";''',
    "dashboard properties")
s = replace_once(s,
    '                                        if root.scanning: Text { text: root.diagnostic_worker_activity; color: #e2e6ec; font-size: FontSizes.normal; }',
    '''                                        if root.scanning: Text { text: root.diagnostic_worker_activity; color: #e2e6ec; font-size: FontSizes.normal; wrap: word-wrap; }
                                        if root.scanning: Text { text: root.diagnostic_discovered_files; color: #e2e6ec; font-size: FontSizes.normal; }
                                        if root.scanning: Text { text: root.diagnostic_processing_speed; color: #e2e6ec; font-size: FontSizes.normal; }''',
    "dashboard labels")
# Increase row height to fit the added metrics without clipping.
s = replace_once(s,
    '''                                height: 155px;
                                Rectangle {''',
    '''                                height: 192px;
                                Rectangle {''',
    "monitor row sizing")
# All validations completed; now write.
receiver.write_text(r, encoding="utf-8")
slint.write_text(s, encoding="utf-8")
print("V26AF_OK: live stage rate, discovered-file count and independent monitor heartbeat enabled")
