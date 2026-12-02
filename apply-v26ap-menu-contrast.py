#!/usr/bin/env python3
"""v2.6AP: high contrast in-app Add/Exclude menu + accurate build label.

Replace the v2.6AO source choice bar's pale Slint buttons with clearly
visible, fully clickable dark controls. Keep their callbacks and safety
guards unchanged. Display 26AP above Krokiet 12.0.2 at bottom right.
UI-only patch; preflight all unique anchors before writing.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26ap-menu-contrast.py czkawka")
p=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
if not p.is_file():sys.exit("V26AP_ABORT: UI file not found")
s=p.read_text(encoding="utf-8")
if "V26AP_ACCESSIBLE_SOURCE_MENU" in s:sys.exit("V26AP_ABORT: already applied")
old=r'''        // V26AO_SOURCE_MENU: explicit in-app folder options.
        // No native Explorer dialog is opened until Browse is chosen.
        if root.source_add_menu != 0: Rectangle {
            height: 39px;
            background: #eef2f6;
            border-width: 1px;
            border-color: #a4b4c4;
            HorizontalLayout {
                spacing: 5px;
                padding-left: 9px;
                padding-right: 9px;
                Text {
                    text: root.source_add_menu == 1 ? "ADD SOURCE FOLDER" : "EXCLUDE FOLDER";
                    color: #24384d;
                    font-size: 12px;
                    vertical-alignment: center;
                }
                Button {
                    text: "Enter folder path...";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        GuiState.choosing_include_directories = root.source_add_menu == 1;
                        new_directory_popup_window.show_popup();
                        root.source_add_menu = 0;
                    }
                }
                Button {
                    text: "Browse Windows folders...";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        root.folder_choose_requested(root.source_add_menu == 1);
                        root.source_add_menu = 0;
                    }
                }
                Rectangle { horizontal-stretch: 1; }
                Button { text: "Close"; clicked => { root.source_add_menu = 0; } }
            }
        }
'''
new=r'''        // V26AP_ACCESSIBLE_SOURCE_MENU: explicit high-contrast controls,
        // with unchanged in-app folder-entry and opt-in Browse behaviour.
        if root.source_add_menu != 0: Rectangle {
            height: 44px;
            background: #263849;
            border-width: 1px;
            border-color: #90a5b9;
            HorizontalLayout {
                spacing: 8px;
                padding-left: 10px;
                padding-right: 10px;
                Text {
                    text: root.source_add_menu == 1 ? "ADD SOURCE FOLDER" : "EXCLUDE FOLDER";
                    color: #ffffff;
                    font-size: 13px;
                    font-weight: 700;
                    vertical-alignment: center;
                }
                Rectangle {
                    width: 166px;
                    background: v26ap_enter.has-hover ? #d9e8f7 : #f2f5f8;
                    v26ap_enter := TouchArea {
                        clicked => {
                            if (!root.scanning && !root.processing) {
                                GuiState.choosing_include_directories = root.source_add_menu == 1;
                                new_directory_popup_window.show_popup();
                                root.source_add_menu = 0;
                            }
                        }
                    }
                    Text {
                        text: "Enter folder path...";
                        color: #172a3c;
                        font-size: 13px;
                        vertical-alignment: center;
                        horizontal-alignment: center;
                    }
                }
                Rectangle {
                    width: 204px;
                    background: v26ap_browse.has-hover ? #d9e8f7 : #f2f5f8;
                    v26ap_browse := TouchArea {
                        clicked => {
                            if (!root.scanning && !root.processing) {
                                root.folder_choose_requested(root.source_add_menu == 1);
                                root.source_add_menu = 0;
                            }
                        }
                    }
                    Text {
                        text: "Browse Windows folders...";
                        color: #172a3c;
                        font-size: 13px;
                        vertical-alignment: center;
                        horizontal-alignment: center;
                    }
                }
                Rectangle { horizontal-stretch: 1; background: transparent; }
                Rectangle {
                    width: 78px;
                    background: v26ap_close.has-hover ? #d9e8f7 : #f2f5f8;
                    v26ap_close := TouchArea {
                        clicked => { root.source_add_menu = 0; }
                    }
                    Text {
                        text: "Close";
                        color: #172a3c;
                        font-size: 13px;
                        vertical-alignment: center;
                        horizontal-alignment: center;
                    }
                }
            }
        }
'''
# Status label follows the original Krokiet source and all previous UI patches.
old_version='''                text: "Krokiet\\n12.0.2";'''
new_version='''                text: "26AP\\nKrokiet\\n12.0.2";'''
checks=[("source menu block",old),("existing version",old_version)]
for label,needle in checks:
    count=s.count(needle)
    if count!=1:sys.exit(f"V26AP_ABORT {label}: expected 1 anchor, found {count}; unchanged")
s=s.replace(old,new,1).replace(old_version,new_version,1)
p.write_text(s,encoding="utf-8")
print("V26AP_OK: readable in-app source menu + bottom-right 26AP version identifier")
