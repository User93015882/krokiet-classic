#!/usr/bin/env python3
"""v2.6AY: one-click essential controls; does not touch row models or scanner."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: apply-v26ay-direct-actions.py <czkawka-root>")
path=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
if not path.is_file():sys.exit("V26AY_ABORT missing main_window.slint")
s=path.read_text(encoding="utf-8")
if "V26AY_ONE_CLICK_ACTIONS" in s:sys.exit("V26AY_ABORT already applied")
anchor="        // Classic Krokiet toolbar: keeps all existing actions and popup callbacks."
if s.count(anchor)!=1:sys.exit(f"V26AY_ABORT expected one action bar, found {s.count(anchor)}")
strip='''        // V26AY_ONE_CLICK_ACTIONS: frequent operations remain permanently visible.
        // The advanced Selection and View menus continue to expose less common actions.
        // No shadow selection state or duplicate file-operation callbacks are introduced.
        if !root.classic_source_visible && GuiState.active_tab == ActiveTab.DuplicateFiles: Rectangle {
            height: 36px;
            background: #e2eaf2;
            border-color: #a2b3c4;
            border-width: 1px;
            HorizontalLayout {
                spacing: 5px;
                padding-left: 7px;
                padding-right: 7px;
                Button {
                    text: "Folders";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        root.classic_source_visible = true;
                        root.classic_menu = 0;
                    }
                }
                Button {
                    text: "Search options";
                    enabled: !root.scanning && !root.processing && GuiState.available_subsettings;
                    clicked => {
                        GuiState.visible_tool_settings = true;
                        GuiState.preview_visible = false;
                        root.classic_menu = 0;
                    }
                }
                Rectangle { width: 1px; background: #b8c5d2; }
                Button {
                    text: "Except first";
                    enabled: !root.scanning && !root.processing && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_all_except_first_in_group(); }
                }
                Button {
                    text: "Deselect all";
                    enabled: !root.scanning && !root.processing && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_items(SelectMode.UnselectAll); }
                }
                Button {
                    text: "More selection...";
                    enabled: !root.scanning && !root.processing && root.duplicate_files_model.length > 0;
                    clicked => {
                        select_popup_window.x_offset = 160px;
                        select_popup_window.y_offset = 120px;
                        select_popup_window.show_popup();
                    }
                }
                Button {
                    text: "Sort...";
                    enabled: !root.scanning && !root.processing && root.duplicate_files_model.length > 0;
                    clicked => {
                        sort_popup_window.x_offset = 300px;
                        sort_popup_window.y_offset = 120px;
                        sort_popup_window.show_popup();
                    }
                }
                Rectangle { width: 1px; background: #b8c5d2; }
                Button {
                    text: GuiState.preview_visible ? "Hide preview" : "Preview";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        GuiState.visible_tool_settings = false;
                        GuiState.preview_visible = !GuiState.preview_visible;
                    }
                }
                Rectangle { horizontal-stretch: 1; background: transparent; }
                Text {
                    text: "One-click results controls";
                    font-size: 11px;
                    color: #485f75;
                    vertical-alignment: center;
                }
            }
        }
'''
s=s.replace(anchor,strip+anchor,1)
old='text: "26AX\\nKrokiet\\n12.0.2";'
new='text: "26AY\\nKrokiet\\n12.0.2";'
if s.count(old)!=1:sys.exit("V26AY_ABORT version stamp missing; unchanged")
s=s.replace(old,new,1)
for target in [
'Callabler.select_all_except_first_in_group();',
'Callabler.select_items(SelectMode.UnselectAll);',
'root.classic_source_visible = true;',
'GuiState.preview_visible = !GuiState.preview_visible;',
'sort_popup_window.show_popup();',
'select_popup_window.show_popup();',
]:
 if target not in strip:sys.exit("V26AY_ABORT missing essential action "+target)
path.write_text(s,encoding="utf-8")
print("V26AY_OK: one-click Folders, Search options, Except first, Deselect, Selection, Sort and Preview; scanner untouched")
