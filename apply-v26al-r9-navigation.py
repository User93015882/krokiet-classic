#!/usr/bin/env python3
"""R9: restore navigation from Settings/Help; compact About layout.
Only UI, no scan backend changes.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r9-navigation.py czkawka")
base=Path(sys.argv[1])
main=base/"krokiet/ui/main_window.slint"
actions=base/"krokiet/ui/screens/action_buttons.slint"
state=base/"krokiet/ui/globals/gui_state.slint"
about=base/"krokiet/ui/screens/about.slint"
popup=base/"krokiet/ui/popups/popup_search_method_r2.slint"
paths=(main,actions,state,about,popup)
if any(not p.is_file() for p in paths):sys.exit("R9_ABORT missing source")
data={p:p.read_text(encoding="utf-8") for p in paths}
if any("V26AL_R9_NAVIGATION" in s for s in data.values()):sys.exit("R9_ABORT already applied")
def change(p,old,new,label):
    count=data[p].count(old)
    if count!=1:sys.exit(f"R9_ABORT {label}: expected exactly once, got {count}; nothing written")
    data[p]=data[p].replace(old,new,1)
change(state,'    in-out property <ActiveTab> active_tab: ActiveTab.DuplicateFiles;',
'''    // V26AL_R9_NAVIGATION: keep the last scan tool when opening Help or Settings.
    in-out property <ActiveTab> last_scan_tab: ActiveTab.DuplicateFiles;
    in-out property <ActiveTab> active_tab: ActiveTab.DuplicateFiles;''',"remember scan tool")
change(actions,'    callback show_application_about();',
'''    callback show_application_about();
    callback return_to_scan(); // V26AL_R9_NAVIGATION''',"new home callback")
change(actions,'''    // V26AL_R4_ACTIVE_METHOD: clearly identify what Scan will run.''',
'''    // Always provide a route back from utility screens.
    if !lists_enabled: Button {
        height: parent.height;
        text: "Back to Results";
        clicked => { root.return_to_scan(); }
    }

    // V26AL_R4_ACTIVE_METHOD: clearly identify what Scan will run.''',"back button")
change(actions,'''            "No scan selected"
''',
'''            GuiState.active_tab == ActiveTab.Settings ? "Settings" :
            GuiState.active_tab == ActiveTab.About ? "Help" :
            "No scan selected"
''',"avoid misleading status")
change(main,'''            show_application_settings => {
                GuiState.active_tab = ActiveTab.Settings;''',
'''            return_to_scan => {
                GuiState.active_tab = GuiState.last_scan_tab;
                GuiState.preview_visible = false;
                GuiState.visible_tool_settings = false;
                Callabler.tab_changed();
                main_list.changed_active_tab();
            }
            show_application_settings => {
                if (GuiState.is_tool_tab_active) {
                    GuiState.last_scan_tab = GuiState.active_tab;
                }
                GuiState.active_tab = ActiveTab.Settings;''',"wire return and settings")
change(main,'''            show_application_about => {
                GuiState.active_tab = ActiveTab.About;''',
'''            show_application_about => {
                if (GuiState.is_tool_tab_active) {
                    GuiState.last_scan_tab = GuiState.active_tab;
                }
                GuiState.active_tab = ActiveTab.About;''',"remember previous tool for Help")
# Keep remembered choice updated if Search Method is used from Help or Settings.
change(main,'''        changed_method => {
            GuiState.visible_tool_settings = false;''',
'''        changed_method => {
            GuiState.last_scan_tab = GuiState.active_tab;
            GuiState.visible_tool_settings = false;''',"selected scan mode")
# Compact About: keep license, attribution and existing links intact.
change(about,'''    preferred-width: 400px;

    // Diagnostic popup''',
'''    preferred-width: 400px;
    spacing: 8px;
    // V26AL_R9_NAVIGATION: compact top-aligned Help content.

    // Diagnostic popup''',"about spacing")
change(about,'''        text: "Krokiet 12.0.2  |  Build v2.6AL-R8";
        horizontal-alignment: center;''',
'''        text: "Krokiet 12.0.2  |  Build v2.6AL-R9";
        height: 34px;
        vertical-alignment: center;
        horizontal-alignment: center;''',"compact title and version")
change(about,'''    VerticalLayout {
        spacing: 10px;
        padding-bottom: 10px;
        Text {
            text: "2020 - 2026  Rafał Mikrut(qarmin)";''',
'''    VerticalLayout {
        spacing: 8px;
        height: 110px;
        vertical-stretch: 0;
        padding-bottom: 4px;
        Text {
            text: "2020 - 2026  Rafał Mikrut(qarmin)";''',"compact attribution")
change(about,'''    callback other_apps_clicked();

    VerticalLayout {
        spacing: 5px;''',
'''    callback other_apps_clicked();

    VerticalLayout {
        spacing: 5px;
        vertical-stretch: 0;
        height: 72px;''',"compact links")
# Put residual extra height *after* the informative content.
tail='''        }
    }

}
'''
if not data[about].endswith(tail):sys.exit("R9_ABORT unexpected About footer")
data[about]=data[about][:-len(tail)]+'''        }
    }
    Rectangle { vertical-stretch: 1; }
}
'''
change(main,'title: "Krokiet 12.0.2  |  Build v2.6AL-R8";',
' title: "Krokiet 12.0.2  |  Build v2.6AL-R9";'.lstrip(),"window title")
change(popup,'Krokiet 12.0.2   •   Build v2.6AL-R8   •   Scan engine unchanged',
'Krokiet 12.0.2   •   Build v2.6AL-R9   •   Scan engine unchanged',"popup build")
for p,s in data.items():p.write_text(s,encoding="utf-8")
print("R9_OK Back to Results restores scan tool, Help compact, no engine changes")
