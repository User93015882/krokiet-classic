#!/usr/bin/env python3
"""v2.6BJ: phase-one native main-window shell replacement.
Keep the old results menu and action bar exclusively in results mode.
Show AllDup-aligned two-row configuration toolbar above Source Folders.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26bj-native-shell.py czkawka")
base=Path(sys.argv[1]);main=base/"krokiet/ui/main_window.slint";bar=base/"krokiet/ui/components/classic_main_toolbar.slint"
if not main.is_file() or bar.exists():sys.exit("V26BJ_ABORT missing main or existing toolbar")
s=main.read_text(encoding="utf-8")
if "V26BJ_NATIVE_MAIN_SHELL" in s:sys.exit("V26BJ_ABORT already applied")
def once(a,b,label):
 global s
 n=s.count(a)
 if n!=1:sys.exit(f"V26BJ_ABORT {label} anchor count {n}")
 s=s.replace(a,b,1)
once('''import { ActionButtons } from "screens/action_buttons.slint";''',
     '''import { ActionButtons } from "screens/action_buttons.slint";
import { ClassicMainToolbar } from "components/classic_main_toolbar.slint";''',"module import")
once('''in-out property <bool> classic_source_visible: false;''',
     '''// V26BJ_NATIVE_MAIN_SHELL: configuration window is the default workspace.
    in-out property <bool> classic_source_visible: true;''',"source default")
# The previous top horizontal menu is retained only for the Results workspace.
menu='''        // V26AN_SOURCE_WORKSPACE: high-contrast, classic Windows-style menus.
        Rectangle {
            height: 30px;
            background: #e7eaf0;'''
replacement='''        // V26BJ_NATIVE_MAIN_SHELL: source configuration gets the native two-row
        // AllDup-style toolbar, not the old Krokiet results menu.
        if root.classic_source_visible: ClassicMainToolbar {
            scanning: root.scanning || root.processing;
            start_scan => {
                if (!root.scanning && !root.processing) {
                    root.scanning = true;
                    root.classic_source_visible = false;
                    root.classic_menu = 0;
                    text_summary_text = Translations.searching_text;
                    root.scan_starting(GuiState.active_tab);
                    main_list.scan_started();
                }
            }
            show_results => {
                root.classic_source_visible = false;
                root.classic_menu = 0;
                GuiState.visible_tool_settings = false;
                root.diagnostic_show_report = false;
            }
            show_profiles => {
                // Profiles need their own backed settings model; disabled in
                // the component until actual persistence exists.
            }
            show_options => {
                root.classic_source_visible = false;
                GuiState.active_tab = ActiveTab.Settings;
                Callabler.tab_changed();
                GuiState.preview_visible = false;
                GuiState.visible_tool_settings = false;
                root.classic_menu = 0;
                main_list.changed_active_tab();
            }
            show_log => {
                root.classic_source_visible = false;
                GuiState.bottom_panel_visibility = BottomPanelVisibility.TextErrors;
                root.classic_menu = 0;
            }
            show_help => {
                root.classic_source_visible = false;
                GuiState.active_tab = ActiveTab.About;
                Callabler.tab_changed();
                root.classic_menu = 0;
                main_list.changed_active_tab();
            }
            show_source => { root.classic_source_visible = true; }
            show_method => { search_method_popup_window.show_popup(); }
            show_search_options => {
                root.classic_source_visible = false;
                GuiState.active_tab = ActiveTab.DuplicateFiles;
                Callabler.tab_changed();
                GuiState.visible_tool_settings = true;
                GuiState.preview_visible = false;
                main_list.changed_active_tab();
            }
            toggle_preview => {
                root.classic_source_visible = false;
                GuiState.preview_visible = !GuiState.preview_visible;
                GuiState.visible_tool_settings = false;
            }
        }

        // V26AN_SOURCE_WORKSPACE: high-contrast, classic Windows-style menus.
        Rectangle {
            visible: !root.classic_source_visible;
            height: 30px;
            background: #e7eaf0;'''
once(menu,replacement,"top menu workspace")
# Do not surface the results submenu or results-only banner inside source view.
once('''        if root.classic_menu != 0: Rectangle {''',
     '''        if root.classic_menu != 0 && !root.classic_source_visible: Rectangle {''',"results menu strip")
once('''        // Classic Krokiet toolbar: keeps all existing actions and popup callbacks.
        Rectangle {
            height: 26px;''',
     '''        // Results-only header; the native configuration toolbar replaces it
        // in the main search-configuration workspace.
        // Classic Krokiet toolbar: keeps all existing actions and popup callbacks.
        Rectangle {
            visible: !root.classic_source_visible;
            height: 26px;''',"old results header")
once('''        action_buttons := ActionButtons {''',
     '''        action_buttons := ActionButtons {
            visible: !root.classic_source_visible;''',"old results actions")
# Retain a compact messages/scan status row but avoid a second "Show Results"
# bar and dark source panel at the bottom of the main config screen.
once('''        HorizontalLayout {
            spacing: 5px;
            text_summary := LineEdit {''',
     '''        HorizontalLayout {
            visible: !root.classic_source_visible || root.scanning || root.processing;
            spacing: 5px;
            text_summary := LineEdit {''',"status visibility")
# Source view must be light edge-to-edge, not framed in the dark results shell.
# Keep the main list mounted so scan callbacks and previous results aren't lost.
stamp='text: "26BI\\nKrokiet\\n12.0.2";'
once(stamp,'text: "26BJ\\nKrokiet\\n12.0.2";',"stamp")
for required in ["main_list.scan_started();","root.scan_starting(GuiState.active_tab);",
                 "GuiState.active_tab = ActiveTab.Settings;","search_method_popup_window.show_popup();"]:
 if required not in s:sys.exit("V26BJ_ABORT lost callback "+required)
component=r'''// V26BJ_NATIVE_MAIN_SHELL: original Krokiet app identity with traditional
// Windows-style two-row search-configuration navigation. One action per
// command, explicit hover/selected contrast; no fictional backend operations.
component ClassicToolbarTile inherits Rectangle {
    in property <string> label;
    in property <string> glyph;
    in property <bool> active: false;
    in property <bool> available: true;
    callback activated();
    height: 48px;
    width: 91px;
    background: !root.available ? #e2e5eb :
                (root.active ? #fff0bc : (hit.has-hover ? #f2f6fc : #dce3ef));
    border-color: root.active ? #d2b36b : #c4cddc;
    border-width: 1px;
    hit := TouchArea {
        enabled: root.available;
        mouse-cursor: pointer;
        clicked => { root.activated(); }
    }
    VerticalLayout {
        alignment: center;
        spacing: 1px;
        Text {
            text: root.glyph;
            color: root.available ? #25567d : #969da8;
            font-size: 21px;
            font-weight: 700;
            horizontal-alignment: center;
            height: 27px;
        }
        Text {
            text: root.label;
            color: root.available ? #1d2b39 : #8a9099;
            font-size: 11px;
            horizontal-alignment: center;
            vertical-alignment: center;
            overflow: elide;
            height: 18px;
        }
    }
}

export component ClassicMainToolbar inherits Rectangle {
    in property <bool> scanning: false;
    callback start_scan();
    callback show_results();
    callback show_profiles();
    callback show_options();
    callback show_log();
    callback show_help();
    callback show_source();
    callback show_method();
    callback show_search_options();
    callback toggle_preview();

    height: 100px;
    background: #dce3ef;
    VerticalLayout {
        spacing: 2px;
        Rectangle {
            height: 49px;
            background: #dce3ef;
            HorizontalLayout {
                spacing: 1px;
                ClassicToolbarTile {
                    label: "Start Search";
                    glyph: "⌕";
                    available: !root.scanning;
                    activated => { root.start_scan(); }
                }
                ClassicToolbarTile {
                    label: "Search Results";
                    glyph: "▤";
                    activated => { root.show_results(); }
                }
                ClassicToolbarTile {
                    label: "Profiles";
                    glyph: "☷";
                    available: false; // no persisted profile backend
                    activated => { root.show_profiles(); }
                }
                ClassicToolbarTile {
                    label: "Options";
                    glyph: "⚙";
                    activated => { root.show_options(); }
                }
                ClassicToolbarTile {
                    label: "Log";
                    glyph: "▧";
                    activated => { root.show_log(); }
                }
                ClassicToolbarTile {
                    label: "Help";
                    glyph: "?";
                    activated => { root.show_help(); }
                }
                ClassicToolbarTile {
                    label: "Exit";
                    glyph: "×";
                    available: false; // no native close handler wired yet
                }
                Rectangle { horizontal-stretch: 1; }
            }
        }
        Rectangle {
            height: 49px;
            background: #dce3ef;
            HorizontalLayout {
                spacing: 1px;
                ClassicToolbarTile {
                    label: "Source Folders";
                    glyph: "▣";
                    active: true;
                    activated => { root.show_source(); }
                }
                ClassicToolbarTile {
                    label: "Search Method";
                    glyph: "⌕";
                    activated => { root.show_method(); }
                }
                ClassicToolbarTile {
                    label: "Search Options";
                    glyph: "⚙";
                    activated => { root.show_search_options(); }
                }
                ClassicToolbarTile {
                    label: "Archive Files";
                    glyph: "▥";
                    available: false; // requires implemented archive settings
                }
                ClassicToolbarTile {
                    label: "Database";
                    glyph: "▤";
                    available: false; // no native AllDup database settings
                }
                ClassicToolbarTile {
                    label: "File Filter";
                    glyph: "▽";
                    available: false; // not yet a standalone filter tab
                }
                ClassicToolbarTile {
                    label: "Folder Filter";
                    glyph: "▱";
                    available: false; // not yet a standalone filter tab
                }
                ClassicToolbarTile {
                    label: "File Preview";
                    glyph: "▧";
                    activated => { root.toggle_preview(); }
                }
                Rectangle { horizontal-stretch: 1; }
            }
        }
    }
}
'''
if "export component ClassicMainToolbar" not in component:sys.exit("V26BJ_ABORT no module")
main.write_text(s,encoding="utf-8");bar.write_text(component,encoding="utf-8")
print("V26BJ_OK: two-row source toolbar, default configuration workspace, results-only old shell, preserved scan callbacks")
