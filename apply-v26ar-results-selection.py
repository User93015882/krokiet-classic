#!/usr/bin/env python3
"""V26AR: AllDup-style results toolbar with existing Krokiet selection API.

Adds non-destructive results selection and preview controls, not a new scan
or selection engine. All selection rules are delegated to the existing
Callabler handler; no filesystem mutation or protected-file logic changed.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26ar-results-selection.py czkawka")
p=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
if not p.is_file():sys.exit("V26AR_ABORT: missing main window source")
s=p.read_text(encoding="utf-8")
if "V26AR_RESULTS_TOOLBAR" in s:sys.exit("V26AR_ABORT: already applied")
def once(old,new,label):
    global s
    n=s.count(old)
    if n!=1:sys.exit(f"V26AR_ABORT: {label}: expected 1 anchor, got {n}; unchanged")
    s=s.replace(old,new,1)
once('import { ActiveTab, BottomPanelVisibility, PopupRequest, ProgressToSend, SingleMainListModel } from "globals/common.slint";',
     'import { ActiveTab, BottomPanelVisibility, PopupRequest, ProgressToSend, SelectMode, SingleMainListModel } from "globals/common.slint";',
     "SelectMode import")
once('                text: "26AQ\\nKrokiet\\n12.0.2";',
     '                text: "26AR\\nKrokiet\\n12.0.2";',
     "version identification")
marker='''        // Classic Krokiet toolbar: keeps all existing actions and popup callbacks.'''
toolbar=r'''        // V26AR_RESULTS_TOOLBAR: results operations are non-destructive.
        // Existing Krokiet selection rules remain the single source of truth;
        // there is no independent copy of checkbox states in this frontend.
        if !root.scanning && !root.processing
           && !root.classic_source_visible
           && GuiState.active_tab == ActiveTab.DuplicateFiles
           && root.duplicate_files_model.length > 0: Rectangle {
            height: 37px;
            background: #314254;
            border-color: #7d92a6;
            border-width: 1px;
            HorizontalLayout {
                spacing: 6px;
                padding-left: 9px;
                padding-right: 9px;
                Text {
                    text: "SEARCH RESULTS";
                    color: #ffffff;
                    font-size: 13px;
                    font-weight: 700;
                    vertical-alignment: center;
                }
                Button {
                    text: "Selection rules...";
                    clicked => {
                        select_popup_window.x_offset = 160px;
                        select_popup_window.y_offset = 120px;
                        select_popup_window.show_popup();
                    }
                }
                Button {
                    text: "Deselect all";
                    clicked => { Callabler.select_items(SelectMode.UnselectAll); }
                }
                Button {
                    text: "Sort...";
                    clicked => {
                        sort_popup_window.x_offset = 300px;
                        sort_popup_window.y_offset = 120px;
                        sort_popup_window.show_popup();
                    }
                }
                Button {
                    text: GuiState.preview_visible ? "Hide preview" : "Show preview";
                    clicked => {
                        GuiState.visible_tool_settings = false;
                        GuiState.preview_visible = !GuiState.preview_visible;
                    }
                }
                Rectangle { horizontal-stretch: 1; background: transparent; }
                Text {
                    text: "Checking files does not delete them";
                    font-size: 11px;
                    color: #dfebf8;
                    vertical-alignment: center;
                }
            }
        }
'''
once(marker,toolbar+marker,"results toolbar insertion")
# Preserve all scan, file action and popup wiring in existing code.
for q in ("Callabler.select_items(SelectMode.UnselectAll)",
          "select_popup_window.show_popup();",
          "sort_popup_window.show_popup();",
          "main_list := MainList {"):
    if q not in s:sys.exit("V26AR_ABORT: missing required selection integration")
p.write_text(s,encoding="utf-8")
print("V26AR_OK: results selection/sort/preview toolbar wired to existing handlers; engine unchanged")
