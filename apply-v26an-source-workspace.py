#!/usr/bin/env python3
"""v2.6AN: AllDup-style source/search setup navigation, preserving engine.

Add explicit, functional folder selection and search-workspace navigation
above the legacy action toolbar, improve top-menu contrast. Existing
folder dialogs, GUI state and scan controls are reused; no new or
misrepresented file-protection functionality.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26an-source-workspace.py czkawka")
ui=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
if not ui.is_file():sys.exit("V26AN_ABORT: main_window.slint not found")
s=ui.read_text(encoding="utf-8")
if "V26AN_SOURCE_WORKSPACE" in s:sys.exit("V26AN_ABORT: already applied")
start='''        Rectangle {
            height: 30px;
            background: #e7eaf0;
            HorizontalLayout {
                spacing: 3px;
                padding-left: 4px;
                padding-right: 4px;
                Button { text: "Search"; clicked => { root.classic_menu = root.classic_menu == 1 ? 0 : 1; } }
'''
end='''        if root.classic_menu != 0: Rectangle {'''
if s.count(start)!=1 or s.count(end)!=1:sys.exit("V26AN_ABORT: unique menu section anchors missing")
a=s.index(start)
b=s.index(end,a)
if b-a>1600 or b<=a:sys.exit("V26AN_ABORT: unexpected menu block size")
def tab(text,width,action,active="false",enabled="true"):
    # Label contrast is independent of OS/theme control palette. The label
    # and touch area form an actual keyboard-independent mouse control.
    element_id = "v26an_touch_" + text.lower().replace(" ", "_")
    return f'''                Rectangle {{
                    width: {width}px;
                    background: ({active}) ? #b8cee3 : ({element_id}.has-hover ? #cfdeec : #e7eaf0);
                    {element_id} := TouchArea {{
                        clicked => {{
                            if ({enabled}) {{ {action} }}
                        }}
                    }}
                    Text {{
                        text: "{text}";
                        color: ({enabled}) ? #233448 : #87939e;
                        font-size: 12px;
                        vertical-alignment: center;
                        horizontal-alignment: center;
                    }}
                }}
'''
menu='''        // V26AN_SOURCE_WORKSPACE: high-contrast, classic Windows-style menus.
        Rectangle {
            height: 30px;
            background: #e7eaf0;
            HorizontalLayout {
                spacing: 2px;
                padding-left: 5px;
                padding-right: 6px;
'''
for label,w,idx in [("Search",68,1),("View",62,2),("Tools",62,3),("Help",62,4)]:
    menu+=tab(label,w,f"root.classic_menu = root.classic_menu == {idx} ? 0 : {idx};",f"root.classic_menu == {idx}")
menu+='''                Rectangle { horizontal-stretch: 1; background: transparent; }
                Text {
                    text: "KROKIET CLASSIC";
                    color: #526477;
                    font-size: 11px;
                    vertical-alignment: center;
                }
            }
        }
'''
s=s[:a]+menu+s[b:]
# Add a dedicated AllDup-like configuration toolbar, immediately before
# the ORIGINAL existing action toolbar. No extra Scan or Delete shortcuts.
toolbar_marker='''        // Classic Krokiet toolbar: keeps all existing actions and popup callbacks.'''
if s.count(toolbar_marker)!=1:sys.exit("V26AN_ABORT: toolbar insertion anchor missing")
toolbar='''        // Source and scan setup navigation. All commands reuse existing
        // folder-dialog, tool-tab and results callbacks.
        Rectangle {
            height: 36px;
            background: #dce4ed;
            border-width: 1px;
            border-color: #a8b7c8;
            HorizontalLayout {
                spacing: 3px;
                padding-left: 5px;
                padding-right: 5px;
'''
toolbar+=tab("Source Folders",123,
    "GuiState.bottom_panel_visibility = BottomPanelVisibility.Directories; root.classic_menu = 0;",
    "GuiState.bottom_panel_visibility == BottomPanelVisibility.Directories")
toolbar+=tab("Add Folder",105,
    "root.folder_choose_requested(true); root.classic_menu = 0;",
    "false","!root.scanning && !root.processing")
toolbar+=tab("Exclude Folder",116,
    "root.folder_choose_requested(false); root.classic_menu = 0;",
    "false","!root.scanning && !root.processing")
toolbar+=tab("Enter Path",95,
    "GuiState.choosing_include_directories = true; new_directory_popup_window.show_popup(); root.classic_menu = 0;",
    "false","!root.scanning && !root.processing")
toolbar+=tab("Search Method",126,
    "GuiState.active_tab = ActiveTab.DuplicateFiles; Callabler.tab_changed(); GuiState.visible_tool_settings = true; GuiState.preview_visible = false; main_list.changed_active_tab(); root.classic_menu = 0;",
    "GuiState.visible_tool_settings && GuiState.active_tab == ActiveTab.DuplicateFiles",
    "!root.scanning && !root.processing")
toolbar+=tab("Options",87,
    "GuiState.active_tab = ActiveTab.Settings; Callabler.tab_changed(); GuiState.preview_visible = false; main_list.changed_active_tab(); root.classic_menu = 0;",
    "GuiState.active_tab == ActiveTab.Settings","!root.scanning && !root.processing")
toolbar+=tab("Results",83,
    "GuiState.active_tab = ActiveTab.DuplicateFiles; Callabler.tab_changed(); GuiState.visible_tool_settings = false; GuiState.preview_visible = false; main_list.changed_active_tab(); root.diagnostic_show_report = false; root.classic_menu = 0;",
    "!root.diagnostic_show_report && GuiState.active_tab == ActiveTab.DuplicateFiles",
    "!root.scanning && !root.processing")
toolbar+='''                Rectangle { horizontal-stretch: 1; background: transparent; }
            }
        }
'''
s=s.replace(toolbar_marker,toolbar+toolbar_marker,1)
# Fail before any write if required existing routes have changed.
requirements=["bottom_panel := BottomPanel {","root.folder_choose_requested(included_paths)","new_directory_popup_window := PopupNewDirectories {","main_list := MainList {","root.diagnostic_show_report"]
for fragment in requirements:
    if fragment not in s:sys.exit(f"V26AN_ABORT: missing existing handler {fragment}; source unchanged")
ui.write_text(s,encoding="utf-8")
print("V26AN_OK: readable classic menu and working source/setup toolbar; scan backend unchanged")
