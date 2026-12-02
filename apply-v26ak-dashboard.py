#!/usr/bin/env python3
"""v2.6AK comprehensive live dashboard extension.

Apply after v2.6AF. UI/progress receiver only; does not change scan workers,
identity handling, hashes, checkpoints, file modifications or cancellation.
Fail closed on unexpected source before touching either target file.
"""
from pathlib import Path
import sys
if len(sys.argv) != 2:
    sys.exit("Usage: python apply-v26ak-dashboard.py czkawka")
root = Path(sys.argv[1])
receiver = root / "krokiet/src/connect_progress_receiver.rs"
ui = root / "krokiet/ui/main_window.slint"
if not receiver.is_file() or not ui.is_file():
    sys.exit("V26AK_ABORT: UI source files missing")
r = receiver.read_text(encoding="utf-8")
s = ui.read_text(encoding="utf-8")
if "V26AK_LIVE_DASHBOARD" in r or "diagnostic_live_overview" in s:
    sys.exit("V26AK_ABORT: already applied")
def replace(source, anchor, new, label):
    count = source.count(anchor)
    if count != 1:
        sys.exit(f"V26AK_ABORT: {label} anchor count={count}; no files changed")
    return source.replace(anchor,new,1)

# Atomics count backend progress notifications, not disk I/O completions.
# The UI's 1s timer reads a snapshot and cannot block a scanner worker.
r=replace(r,
    '    let rate_for_receiver = rate_state.clone();',
    '''    let rate_for_receiver = rate_state.clone();
    // V26AK_LIVE_DASHBOARD: event counter is reset at scan start and read by UI.
    let backend_events = Arc::new(std::sync::atomic::AtomicU64::new(0));
    let events_for_timer = backend_events.clone();
    let events_for_receiver = backend_events.clone();''',
    "event state")
r=replace(r,
    '            let rate_for_event = rate_for_receiver.clone();',
    '''            events_for_receiver.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
            let rate_for_event = rate_for_receiver.clone();''',
    "receiver event counter")
r=replace(r,
    '            app.set_diagnostic_processing_speed("Stage processing: awaiting samples".into());',
    '''            app.set_diagnostic_processing_speed("Stage processing: awaiting samples".into());
            app.set_diagnostic_stage_items("Stage items checked: awaiting backend progress".into());
            app.set_diagnostic_live_overview("Progress: waiting for stage updates".into());
            app.set_diagnostic_event_count("Backend events: 0 (progress notifications, not disk operations)".into());
            events_for_timer.store(0, std::sync::atomic::Ordering::Relaxed);''',
    "new-scan reset")
r=replace(r,
    '        app.set_diagnostic_worker_activity(activity.into());',
    '''        app.set_diagnostic_worker_activity(activity.into());
        // Read the GUI's existing backend progress snapshot. Percentages are
        // approximate backend-reported progress, never a prediction/ETA.
        let snapshot = app.get_progress_datas();
        let stage_pct = snapshot.current_progress;
        let overall_pct = snapshot.all_progress;
        let stage_label = if stage_pct >= 0.0 {
            format!("{stage_pct:.0}%")
        } else { "not available".to_string() };
        let overall_label = if overall_pct >= 0.0 {
            format!("{overall_pct:.0}%")
        } else { "not available".to_string() };
        app.set_diagnostic_live_overview(
            format!("Stage progress: {stage_label} | Overall: {overall_label} | ETA: not available").into());
        let count = events_for_timer.load(std::sync::atomic::Ordering::Relaxed);
        app.set_diagnostic_event_count(
            format!("Backend events: {count} (notifications; not file I/O operations)").into());''',
    "independent UI timer")
r=replace(r,
    '''                // CollectingFiles reports discovered entries; other stages report
                // stage work, not additional discovered files.''',
    '''                // Current stage counter comes directly from backend progress,
                // and must not be labelled as files discovered or bytes transferred.
                app.set_diagnostic_stage_items(
                    format!("Stage items checked: {}", progress_data.entries_checked).into());
                // CollectingFiles reports discovered entries; other stages report
                // stage work, not additional discovered files.''',
    "backend stage item count")
s=replace(s,
    '    in-out property <string> diagnostic_processing_speed: "Stage processing: awaiting samples";',
    '''    in-out property <string> diagnostic_processing_speed: "Stage processing: awaiting samples";
    in-out property <string> diagnostic_live_overview: "Progress: waiting for stage updates";
    in-out property <string> diagnostic_stage_items: "Stage items checked: awaiting backend progress";
    in-out property <string> diagnostic_event_count: "Backend events: 0";''',
    "dashboard properties")
s=replace(s,
    '                                        if root.scanning: Text { text: root.diagnostic_processing_speed; color: #e2e6ec; font-size: FontSizes.normal; }',
    '''                                        if root.scanning: Text { text: root.diagnostic_processing_speed; color: #e2e6ec; font-size: FontSizes.normal; wrap: word-wrap; }
                                        if root.scanning: Text { text: root.diagnostic_stage_items; color: #e2e6ec; font-size: FontSizes.normal; }
                                        if root.scanning: Text { text: root.diagnostic_live_overview; color: #e2e6ec; font-size: FontSizes.normal; wrap: word-wrap; }
                                        if root.scanning: Text { text: root.diagnostic_event_count; color: #b6c1ce; font-size: FontSizes.normal; wrap: word-wrap; }
                                        if root.scanning: Text { text: "Rate measures reported stage items/s, not network MB/s"; color: #b6c1ce; font-size: FontSizes.normal; wrap: word-wrap; }''',
    "dashboard live indicators")
s=replace(s,
    '''                                height: 192px;
                                Rectangle {''',
    '''                                height: 272px;
                                Rectangle {''',
    "monitor section sizing")
# After all anchors are checked, commit both modified source files.
receiver.write_text(r, encoding="utf-8")
ui.write_text(s, encoding="utf-8")
print("V26AK_OK: live progress, stage items, event counts and activity integrated; no scanner changes")
