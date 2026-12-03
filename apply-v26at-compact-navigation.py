#!/usr/bin/env python3
"""v2.6AT — remove left sidebar mascot and reclaim navigation space.

Only edits the left-side Slint panel and exact dev version label. Keeps
every tool tab, settings button and callback unchanged. No scanner changes.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26at-compact-navigation.py czkawka")
base=Path(sys.argv[1])
side=base/"krokiet/ui/screens/left_side_panel.slint"
main=base/"krokiet/ui/main_window.slint"
if not side.is_file() or not main.is_file():sys.exit("V26AT_ABORT: expected Slint sources missing")
s=side.read_text(encoding="utf-8");m=main.read_text(encoding="utf-8")
if "V26AT_COMPACT_NAV" in s:sys.exit("V26AT_ABORT: patch already applied")
old='''        Rectangle {
            visible: GuiState.active_tab != ActiveTab.About;
            height: 80px;
            Image {
                width: parent.height;
                source: @image-url("../../icons/krokiet_logo_flag.svg");
                image-fit: ImageFit.contain;
            }

            touch_area := TouchArea {
                clicked => {
                    GuiState.active_tab = ActiveTab.About;
                    Callabler.tab_changed();
                    root.changed_active_tab();
                    GuiState.bottom_panel_visibility = BottomPanelVisibility.NotVisible;
                }
            }
        }

'''
if s.count(old)!=1:sys.exit(f"V26AT_ABORT: logo block expected once, found {s.count(old)}")
old_version='''                text: "26AS\\nKrokiet\\n12.0.2";'''
if m.count(old_version)!=1:sys.exit("V26AT_ABORT: expected 26AS version label missing")
s=s.replace(old,'''        // V26AT_COMPACT_NAV: mascot and its 80px tall clickable block removed.
        // About remains available through the conventional Help menu.

''',1)
m=m.replace(old_version,'''                text: "26AT\\nKrokiet\\n12.0.2";''',1)
if "krokiet_logo_flag.svg" in s:sys.exit("V26AT_ABORT: logo image reference remains")
if 'for r[idx] in tools_model: TabItem' not in s:sys.exit("V26AT_ABORT: navigation unexpectedly absent")
side.write_text(s,encoding="utf-8")
main.write_text(m,encoding="utf-8")
print("V26AT_OK: mascot and 80px container removed; navigation intact; version 26AT")
