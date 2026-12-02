#!/usr/bin/env python3
"""v2.6AL classic Windows scan monitor layout.

AllDup-inspired compact layout: move scan-wide facts into the Statistics
column and keep stage-local measurements in Current Operation. No new
buttons or fake menus. All scan, caching, identity and file-action code
remains unchanged. Apply after v2.6AK; abort on unexpected source shape.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-classic-monitor.py czkawka")
ui=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
if not ui.is_file():sys.exit("V26AL_ABORT: missing UI file")
s=ui.read_text(encoding="utf-8")
if "V26AL_COMPACT_MONITOR" in s:sys.exit("V26AL_ABORT: already applied")
def swap(old,new,name):
    global s
    n=s.count(old)
    if n!=1:sys.exit(f"V26AL_ABORT: {name}: expected 1 anchor, got {n}; source not modified")
    s=s.replace(old,new,1)

swap('text: root.scanning ? "KROKIET CLASSIC  |  SCAN MONITOR" : "KROKIET CLASSIC  |  LAST SCAN REPORT  -  SCAN ENDED";',
     'text: root.scanning ? "KROKIET  |  SEARCH PROGRESS" : "KROKIET  |  LAST SEARCH REPORT  -  SCAN ENDED";',
     "screen title")
swap('Text { text: root.scanning ? "STATISTICS  |  Stage timing" : "FINAL STATISTICS  |  BLAKE3 and SQLite"; color: #d8e6f3; font-size: FontSizes.normal; }',
     'Text { text: root.scanning ? "SEARCH STATISTICS  |  Live scan totals" : "FINAL STATISTICS  |  BLAKE3 and SQLite"; color: #d8e6f3; font-size: FontSizes.normal; }',
     "statistics title")
swap('Text { text: root.scanning ? "CURRENT OPERATION" : "FINAL PROCESSING STAGE"; color: #d8e6f3; font-size: FontSizes.normal; }',
     'Text { text: root.scanning ? "CURRENT OPERATION  |  Stage activity" : "FINAL PROCESSING STAGE"; color: #d8e6f3; font-size: FontSizes.normal; }',
     "operation title")
# Keep the existing activity-log title. Its wording can vary between
# completed-report layouts and is not needed for the functional changes.
# Avoid stopping a build for a cosmetic, nonessential heading.
# Capture stage progress in a separate visual area alongside the overall
# scan figures rather than repeating total work in the operation column.
# Remove the original operation-column entries before adding copies to
# statistics; otherwise the unique-anchor safety check would see two.
swap('                                        if root.scanning: Text { text: root.diagnostic_discovered_files; color: #e2e6ec; font-size: FontSizes.normal; }\n','', "original discovery metric")
swap('                                        if root.scanning: Text { text: root.diagnostic_live_overview; color: #e2e6ec; font-size: FontSizes.normal; wrap: word-wrap; }\n','', "original progress metric")
stats_line='Text { text: "Total scan: " + root.diagnostic_elapsed; color: #e2e6ec; font-size: FontSizes.normal; }'
swap(stats_line,stats_line+'''
                                        // V26AL_COMPACT_MONITOR: scan-wide facts grouped together.
                                        if root.scanning: Text { text: root.diagnostic_discovered_files; color: #e2e6ec; font-size: FontSizes.normal; }
                                        if root.scanning: Text { text: root.diagnostic_live_overview; color: #e2e6ec; font-size: FontSizes.normal; wrap: word-wrap; }''',
     "scan-wide metrics")
swap('if root.scanning: Text { text: "Per-file I/O throughput: not yet exposed"; color: #b6c1ce; font-size: FontSizes.normal; }',
     'if root.scanning: Text { text: "Network throughput: not available from scanner"; color: #b6c1ce; font-size: FontSizes.normal; }',
     "throughput disclaimer")
swap('Text { text: "Rate measures reported stage items/s, not network MB/s"; color: #b6c1ce; font-size: FontSizes.normal; wrap: word-wrap; }',
     'Text { text: "Rate: reported stage items/s"; color: #b6c1ce; font-size: FontSizes.normal; }',
     "rate explanation")
# Original 272px dual-column row was sized for all metrics on the right.
# Keep enough space to avoid clipping at common Windows font scaling.
swap('''                                height: 272px;
                                Rectangle {''',
     '''                                height: 240px;
                                Rectangle {''',
     "compact panel height")
ui.write_text(s,encoding="utf-8")
print("V26AL_OK: compact live monitor with balanced scan totals and stage activity; backend unchanged")
