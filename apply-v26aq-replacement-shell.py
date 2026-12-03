#!/usr/bin/env python3
"""v2.6AQ: standalone AllDup-style source-folder workspace.

Separate new UI module; old UI and scanner stay untouched. Use existing
persistent path model, folder path-entry callbacks and recursive-search flag.
No file protection or per-folder recursion functionality is misrepresented.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26aq-replacement-shell.py czkawka")
root=Path(sys.argv[1]); ui=root/"krokiet/ui/main_window.slint"; module=root/"krokiet/ui/screens/classic_source_workspace.slint"
if not ui.exists():sys.exit("V26AQ_ABORT: main UI source missing")
if module.exists():sys.exit("V26AQ_ABORT: new module already exists")
s=ui.read_text(encoding="utf-8")
if "V26AQ_REPLACEMENT_SHELL" in s:sys.exit("V26AQ_ABORT: already applied")
def change(old,new,label,n=1):
    global s
    count=s.count(old)
    if count!=n:sys.exit(f"V26AQ_ABORT: {label}: expected {n}, found {count}; no changes written")
    s=s.replace(old,new,n)
change('import { BottomPanel } from "screens/bottom_panel.slint";',
       'import { BottomPanel } from "screens/bottom_panel.slint";\nimport { ClassicSourceWorkspace } from "screens/classic_source_workspace.slint";',
       "module import")
change('                text: "26AP\\nKrokiet\\n12.0.2";',
       '                text: "26AQ\\nKrokiet\\n12.0.2";',
       "build version label")
change('    in-out property <int> source_add_menu: 0;',
       '    in-out property <int> source_add_menu: 0;\n    // V26AQ_REPLACEMENT_SHELL: source screen lives inside the main workspace.\n    in-out property <bool> classic_source_visible: false;',
       "visibility state")
# The earlier v26AO patch already rewrote the two toolbar Add/Exclude
# commands. Only the remaining Source Folders command uses this exact form.
old='GuiState.bottom_panel_visibility = BottomPanelVisibility.Directories; root.classic_menu = 0;'
change(old,'root.classic_source_visible = true; root.source_add_menu = 0; root.classic_menu = 0;', "source navigation",1)
# Add Folder and Exclude Folder currently open a mini choice menu, which can
# still be used from the top toolbar. Opening it also activates the workspace.
change('GuiState.bottom_panel_visibility = BottomPanelVisibility.Directories; root.source_add_menu = root.source_add_menu == 1 ? 0 : 1;',
       'root.classic_source_visible = true; root.source_add_menu = root.source_add_menu == 1 ? 0 : 1;',
       "included folder navigation")
change('GuiState.bottom_panel_visibility = BottomPanelVisibility.Directories; root.source_add_menu = root.source_add_menu == 2 ? 0 : 2;',
       'root.classic_source_visible = true; root.source_add_menu = root.source_add_menu == 2 ? 0 : 2;',
       "excluded folder navigation")
# Results commands should close source screen. Patch both instances.
old='root.diagnostic_show_report = false;\n                        root.classic_menu = 0;'
change(old,'root.diagnostic_show_report = false;\n                        root.classic_source_visible = false;\n                        root.classic_menu = 0;', "View > Results route")
old='root.diagnostic_show_report = false; root.classic_menu = 0;'
change(old,'root.diagnostic_show_report = false; root.classic_source_visible = false; root.classic_menu = 0;', "toolbar Results route")
# Insert independent module over the existing list; no result data is cleared.
main_anchor='''                    main_list := MainList {'''
component='''                    // Dedicated replacement frontend surface. Underlying
                    // results model remains mounted, retaining unsaved results.
                    classic_source_workspace := ClassicSourceWorkspace {
                        x: 0;
                        y: 0;
                        width: parent.width;
                        height: parent.height;
                        z: 80;
                        visible: root.classic_source_visible && !root.scanning && !root.processing;
                        add_path(included) => {
                            GuiState.choosing_include_directories = included;
                            new_directory_popup_window.show_popup();
                        }
                        browse_path(included) => {
                            root.folder_choose_requested(included);
                        }
                        show_results => {
                            root.classic_source_visible = false;
                        }
                    }
'''
change(main_anchor,component+main_anchor,"workspace component insertion")
# Do not duplicate a tiny source panel below the full source workspace.
change('''        bottom_panel := BottomPanel {
            bottom_panel_visibility''',
       '''        bottom_panel := BottomPanel {
            visible: !root.classic_source_visible;
            bottom_panel_visibility''',"hide redundant bottom folder panel")
# Distinct from protection: recursive search is currently global in Krokiet.
module_src=r'''import { Button, CheckBox } from "std-widgets.slint";
import { IncludedPaths, ExcludedPaths } from "included_paths.slint";
import { Settings } from "../globals/settings.slint";

export component ClassicSourceWorkspace inherits Rectangle {
    callback add_path(bool);
    callback browse_path(bool);
    callback show_results();

    background: #242d37;
    border-color: #53677a;
    border-width: 1px;

    VerticalLayout {
        padding: 12px;
        spacing: 9px;
        Rectangle {
            height: 38px;
            background: #dfe6ed;
            HorizontalLayout {
                padding-left: 12px;
                padding-right: 12px;
                Text {
                    text: "SOURCE FOLDERS";
                    color: #22364b;
                    font-size: 16px;
                    font-weight: 700;
                    vertical-alignment: center;
                }
                Rectangle { horizontal-stretch: 1; background: transparent; }
                Button { text: "Back to Results"; clicked => { root.show_results(); } }
            }
        }
        Rectangle {
            height: 34px;
            background: #344556;
            HorizontalLayout {
                padding-left: 8px;
                spacing: 7px;
                Text {
                    text: "Manage the folders included in and excluded from the next search";
                    color: #f1f5fa;
                    font-size: 13px;
                    vertical-alignment: center;
                }
                Rectangle { horizontal-stretch: 1; background: transparent; }
            }
        }
        HorizontalLayout {
            spacing: 10px;
            Rectangle {
                horizontal-stretch: 1;
                background: #2e3b49;
                VerticalLayout {
                    padding: 9px;
                    spacing: 7px;
                    Text { text: "Included source folders"; color: #ffffff; font-size: 14px; font-weight: 700; }
                    HorizontalLayout {
                        spacing: 6px;
                        Button { text: "Add path"; clicked => { root.add_path(true); } }
                        Button { text: "Browse..."; clicked => { root.browse_path(true); } }
                        Rectangle { horizontal-stretch: 1; }
                    }
                    Rectangle {
                        vertical-stretch: 1;
                        background: #202933;
                        included := IncludedPaths { width: parent.width; height: parent.height; }
                    }
                    Text {
                        text: "Ref = Krokiet reference folder (NOT AllDup file protection).";
                        color: #d4e0ec;
                        font-size: 11px;
                    }
                }
            }
            Rectangle {
                horizontal-stretch: 1;
                background: #2e3b49;
                VerticalLayout {
                    padding: 9px;
                    spacing: 7px;
                    Text { text: "Excluded folders"; color: #ffffff; font-size: 14px; font-weight: 700; }
                    HorizontalLayout {
                        spacing: 6px;
                        Button { text: "Add exclusion"; clicked => { root.add_path(false); } }
                        Button { text: "Browse..."; clicked => { root.browse_path(false); } }
                        Rectangle { horizontal-stretch: 1; }
                    }
                    Rectangle {
                        vertical-stretch: 1;
                        background: #202933;
                        excluded := ExcludedPaths { width: parent.width; height: parent.height; }
                    }
                    Text {
                        text: "Excluded paths are omitted from the search.";
                        color: #d4e0ec;
                        font-size: 11px;
                    }
                }
            }
        }
        Rectangle {
            height: 64px;
            background: #344556;
            VerticalLayout {
                padding-left: 12px;
                padding-right: 12px;
                padding-top: 7px;
                spacing: 3px;
                CheckBox {
                    text: "Search subfolders (all source folders)";
                    checked <=> Settings.recursive_search;
                }
                Text {
                    text: "Per-folder subfolder controls and file protection will be added after backend support and safety validation.";
                    font-size: 11px;
                    color: #dce8f2;
                }
            }
        }
    }
}
'''
checks=["import { ClassicSourceWorkspace }", "classic_source_workspace := ClassicSourceWorkspace", "root.classic_source_visible = false;", "checked <=> Settings.recursive_search"]
if not all(q in s+"\n"+module_src for q in checks):sys.exit("V26AQ_ABORT sanity checks failed")
# Only write after all preflight checks pass.
module.write_text(module_src,encoding="utf-8")
ui.write_text(s,encoding="utf-8")
print("V26AQ_OK: separate Source Folders workspace integrated; no backend modifications")
