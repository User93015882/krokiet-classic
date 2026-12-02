#!/usr/bin/env python3
"""v2.6AM: functional AllDup-inspired desktop menu bar/navigation.

UI only. Each entry uses existing Krokiet/Slint handlers and state. No
filesystem action, duplicate matching, hashing or checkpoint code changed.
Apply after v2.6AL. Fail closed on unrecognised source.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:
    sys.exit("Usage: python apply-v26am-classic-menus.py czkawka")
p=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
if not p.is_file():sys.exit("V26AM_ABORT: main window source missing")
s=p.read_text(encoding="utf-8")
if "V26AM_CLASSIC_MENUS" in s:sys.exit("V26AM_ABORT: patch already applied")
def once(old,new,name):
    global s
    count=s.count(old)
    if count != 1:sys.exit(f"V26AM_ABORT: {name} expected 1 anchor, got {count}; no modifications written")
    s=s.replace(old,new,1)

once('    in-out property <string> text_summary_text: "";',
     '''    // V26AM_CLASSIC_MENUS: 0=closed; 1=Search; 2=View; 3=Tools; 4=Help.
    in-out property <int> classic_menu: 0;
    in-out property <string> text_summary_text: "";''',"menu state")

# Import the existing bottom-panel enum into the main component. The panels
# themselves and their file-dialog callbacks remain unchanged.
once('import { ActiveTab, PopupRequest, ProgressToSend, SingleMainListModel } from "globals/common.slint";',
     'import { ActiveTab, BottomPanelVisibility, PopupRequest, ProgressToSend, SingleMainListModel } from "globals/common.slint";',
     "bottom panel enum import")

# Insert before the existing classic toolbar so existing buttons and callbacks
# continue to operate. Always call tab_changed when switching search tools.
banner='''        // Classic Krokiet toolbar: keeps all existing actions and popup callbacks.'''
menu=r'''        // Conventional desktop menu layout. Buttons are working controls,
        // not static placeholders, and are disabled during scan where needed.
        Rectangle {
            height: 30px;
            background: #e7eaf0;
            HorizontalLayout {
                spacing: 3px;
                padding-left: 4px;
                padding-right: 4px;
                Button { text: "Search"; clicked => { root.classic_menu = root.classic_menu == 1 ? 0 : 1; } }
                Button { text: "View"; clicked => { root.classic_menu = root.classic_menu == 2 ? 0 : 2; } }
                Button { text: "Tools"; clicked => { root.classic_menu = root.classic_menu == 3 ? 0 : 3; } }
                Button { text: "Help"; clicked => { root.classic_menu = root.classic_menu == 4 ? 0 : 4; } }
                Rectangle { horizontal-stretch: 1; }
                Text {
                    text: "Krokiet Classic  |  AllDup-style workspace";
                    font-size: 11px;
                    color: #526477;
                    vertical-alignment: center;
                }
            }
        }
        if root.classic_menu != 0: Rectangle {
            height: 34px;
            background: #303b46;
            HorizontalLayout {
                spacing: 4px;
                padding-left: 8px;
                padding-right: 8px;
                if root.classic_menu == 1: Button {
                    text: "Source Folders";
                    clicked => {
                        GuiState.bottom_panel_visibility = BottomPanelVisibility.Directories;
                        root.classic_menu = 0;
                    }
                }
                if root.classic_menu == 1: Button {
                    text: "Duplicate Files";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        GuiState.active_tab = ActiveTab.DuplicateFiles;
                        Callabler.tab_changed();
                        GuiState.preview_visible = false;
                        main_list.changed_active_tab();
                        root.classic_menu = 0;
                    }
                }
                if root.classic_menu == 1: Button {
                    text: "Similar Images";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        GuiState.active_tab = ActiveTab.SimilarImages;
                        Callabler.tab_changed();
                        GuiState.preview_visible = false;
                        main_list.changed_active_tab();
                        root.classic_menu = 0;
                    }
                }
                if root.classic_menu == 1: Button {
                    text: "Search Options";
                    enabled: !root.scanning && !root.processing && GuiState.available_subsettings;
                    clicked => {
                        GuiState.visible_tool_settings = true;
                        root.classic_menu = 0;
                    }
                }
                if root.classic_menu == 2: Button {
                    text: "Duplicate Results";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        GuiState.active_tab = ActiveTab.DuplicateFiles;
                        Callabler.tab_changed();
                        GuiState.preview_visible = false;
                        main_list.changed_active_tab();
                        root.diagnostic_show_report = false;
                        root.classic_menu = 0;
                    }
                }
                if root.classic_menu == 2: Button {
                    text: "Scan Report";
                    enabled: !root.scanning && root.diagnostic_report_available;
                    clicked => {
                        root.diagnostic_show_report = true;
                        root.classic_menu = 0;
                    }
                }
                if root.classic_menu == 2: Button {
                    text: "Messages";
                    clicked => {
                        GuiState.bottom_panel_visibility = BottomPanelVisibility.TextErrors;
                        root.classic_menu = 0;
                    }
                }
                if root.classic_menu == 3: Button {
                    text: "Options";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        GuiState.active_tab = ActiveTab.Settings;
                        Callabler.tab_changed();
                        GuiState.preview_visible = false;
                        main_list.changed_active_tab();
                        root.classic_menu = 0;
                    }
                }
                if root.classic_menu == 3: Button {
                    text: "Show Source Folders";
                    clicked => {
                        GuiState.bottom_panel_visibility = BottomPanelVisibility.Directories;
                        root.classic_menu = 0;
                    }
                }
                if root.classic_menu == 4: Button {
                    text: "About Krokiet";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        GuiState.active_tab = ActiveTab.About;
                        Callabler.tab_changed();
                        GuiState.preview_visible = false;
                        main_list.changed_active_tab();
                        root.classic_menu = 0;
                    }
                }
                Rectangle { horizontal-stretch: 1; }
                Button { text: "Close"; clicked => { root.classic_menu = 0; } }
            }
        }
'''
once(banner,menu+banner,"menu insertion")
# Keep all menu command paths visible above the existing toolbar, with clear
# labels on the old action row. No fake Start button or direct file actions.
p.write_text(s,encoding="utf-8")
print("V26AM_OK: functional Search/View/Tools/Help menu navigation integrated; core scanner unchanged")
