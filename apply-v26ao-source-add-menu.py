#!/usr/bin/env python3
"""v2.6AO: AllDup-style in-app folder-add menu instead of forced Explorer.

Post v2.6AN patch. Both included and excluded folders now open an in-app
choice, with direct path entry as the default and Windows Browse optional.
No scanning, cache, identity, file action or persistent settings changes.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26ao-source-add-menu.py czkawka")
p=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
if not p.is_file():sys.exit("V26AO_ABORT missing source")
s=p.read_text(encoding="utf-8")
if "V26AO_SOURCE_MENU" in s:sys.exit("V26AO_ABORT already applied")
def replace_one(old,new,label):
    global s
    c=s.count(old)
    if c!=1:sys.exit(f"V26AO_ABORT {label}: expected 1, found {c}; source unchanged")
    s=s.replace(old,new,1)
replace_one('    in-out property <int> classic_menu: 0;',
            '    in-out property <int> classic_menu: 0;\n    in-out property <int> source_add_menu: 0; // 0 none, 1 included, 2 excluded',
            "menu state")
# The existing top toolbar buttons must never launch Explorer directly.
replace_one('root.folder_choose_requested(true); root.classic_menu = 0;',
            'GuiState.bottom_panel_visibility = BottomPanelVisibility.Directories; root.source_add_menu = root.source_add_menu == 1 ? 0 : 1; root.classic_menu = 0;',
            "Add Folder entry")
replace_one('root.folder_choose_requested(false); root.classic_menu = 0;',
            'GuiState.bottom_panel_visibility = BottomPanelVisibility.Directories; root.source_add_menu = root.source_add_menu == 2 ? 0 : 2; root.classic_menu = 0;',
            "Exclude Folder entry")
# Search configuration bar is inserted by v26AN. Show a conventional,
# contextual menu immediately below it, with explicit actions.
anchor='''        // Classic Krokiet toolbar: keeps all existing actions and popup callbacks.'''
submenu='''        // V26AO_SOURCE_MENU: explicit in-app folder options.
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
replace_one(anchor,submenu+anchor,"submenu insertion")
# Clicking the separate Enter Path shortcut should behave exactly as before.
# Both routes use the existing PopupNewDirectories and Callabler.added_manual_paths.
for check in ("new_directory_popup_window.show_popup();","GuiState.choosing_include_directories",
              "root.folder_choose_requested(root.source_add_menu == 1)"):
    if check not in s:sys.exit("V26AO_ABORT missing path-entry handler: "+check)
p.write_text(s,encoding="utf-8")
print("V26AO_OK: Add/Exclude open in-app source menu; native picker only via explicit Browse")
