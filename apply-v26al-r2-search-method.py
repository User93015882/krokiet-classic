#!/usr/bin/env python3
"""v2.6AL-R2: native Search Method chooser, backed by existing Krokiet settings.

Keep v2.6AL stable scanning pipeline. Remove the side tool list, expose all
Krokiet scan modes in an explicit Search Method pop-up and connect the native
Duplicate Files comparison method and BLAKE3/CRC32/XXH3 hash settings.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r2-search-method.py czkawka")
base=Path(sys.argv[1])
main=base/"krokiet/ui/main_window.slint"
actions=base/"krokiet/ui/screens/action_buttons.slint"
dialog=base/"krokiet/ui/popups/popup_search_method_r2.slint"
if any(not p.is_file() for p in (main,actions)) or dialog.exists():
    sys.exit("V26AL_R2_ABORT input file missing or popup already exists")
data={p:p.read_text(encoding="utf-8") for p in (main,actions)}
if any("V26AL_R2_SEARCH_METHOD" in v for v in data.values()):
    sys.exit("V26AL_R2_ABORT already applied")
def change(p,old,new,label):
    count=data[p].count(old)
    if count!=1:sys.exit(f"V26AL_R2_ABORT {label} expected once, found {count}; no writes")
    data[p]=data[p].replace(old,new,1)

# Keep the original ActionButtons object, results model, and scanning callbacks.
change(main,'import { LeftSidePanel } from "screens/left_side_panel.slint";',
'''// V26AL_R2_SEARCH_METHOD: the search mode list is a single toolbar control.
import { PopupSearchMethodR2 } from "popups/popup_search_method_r2.slint";''',
"replace side navigation import")
old_side='''            LeftSidePanel {
                horizontal-stretch: 0.0;
                changed_active_tab() => {
                    GuiState.preview_visible = false;
                    main_list.changed_active_tab();
                }
            }

'''
if old_side not in data[main]:sys.exit("V26AL_R2_ABORT side panel unexpected")
change(main,old_side,'''            // Search method is now in the top toolbar. Reclaim the
            // former left-side menu width for search results and preview.
''',"remove side navigation instance")

change(actions,'''    callback scan_starting(ActiveTab);''',
'''    callback scan_starting(ActiveTab);
    // V26AL_R2_SEARCH_METHOD: command routes into the native mode chooser.
    callback show_search_method_popup();
    callback show_application_settings();
    callback show_application_about();''',
"action callbacks")
old_button='''    if (scanning || processing): stop_button := Button {'''
new_button='''    // One Search Method entry replaces the Krokiet left-hand tool menu.
    // It does not change hashing or scan state until the user selects a mode.
    if (!scanning && !processing): Button {
        height: parent.height;
        text: "Search Method";
        clicked => { root.show_search_method_popup(); }
    }
    if (!scanning && !processing): Button {
        height: parent.height;
        text: "Settings";
        clicked => { root.show_application_settings(); }
    }
    if (!scanning && !processing): Button {
        height: parent.height;
        text: "Help";
        clicked => { root.show_application_about(); }
    }

'''
change(actions,old_button,new_button+old_button,"new toolbar command")
action_instance='''        action_buttons := ActionButtons {'''
change(main,action_instance,'''        action_buttons := ActionButtons {
            show_search_method_popup => {
                search_method_popup.show_popup();
            }
            show_application_settings => {
                GuiState.active_tab = ActiveTab.Settings;
                Callabler.tab_changed();
                GuiState.visible_tool_settings = false;
                GuiState.preview_visible = false;
                main_list.changed_active_tab();
            }
            show_application_about => {
                GuiState.active_tab = ActiveTab.About;
                Callabler.tab_changed();
                GuiState.visible_tool_settings = false;
                GuiState.preview_visible = false;
                main_list.changed_active_tab();
            }
''',"wire action handlers")
popup_anchor='''    new_directory_popup_window := PopupNewDirectories {'''
popup_instance='''    search_method_popup := PopupSearchMethodR2 {
        x: 0px;
        y: 0px;
        width: root.width;
        height: root.height;
        changed_method => {
            GuiState.visible_tool_settings = false;
            GuiState.preview_visible = false;
            main_list.changed_active_tab();
        }
        show_advanced_settings => {
            GuiState.visible_tool_settings = true;
            GuiState.preview_visible = false;
        }
    }

'''
change(main,popup_anchor,popup_instance+popup_anchor,"popup")
change(main,'text: "Krokiet 12.0.2  |  Build v2.6AL-R1"; // V26AL_R1_BRANDING',
    'text: "Krokiet 12.0.2  |  Build v2.6AL-R2"; // V26AL_R1_BRANDING',"toolbar version")
change(main,'title: "Krokiet 12.0.2  |  Build v2.6AL-R1";',
    'title: "Krokiet 12.0.2  |  Build v2.6AL-R2";',"window version")
about=base/"krokiet/ui/screens/about.slint"
if not about.is_file():sys.exit("V26AL_R2_ABORT about missing")
about_s=about.read_text(encoding="utf8")
if about_s.count('text: "Krokiet 12.0.2  |  Build v2.6AL-R1";')!=1:
    sys.exit("V26AL_R2_ABORT about label anchor")
about_s=about_s.replace('text: "Krokiet 12.0.2  |  Build v2.6AL-R1";',
                        'text: "Krokiet 12.0.2  |  Build v2.6AL-R2";',1)

# A deliberate Krokiet-styled presentation, not an AllDup shell copy.
dialog_text=r'''// V26AL_R2_SEARCH_METHOD
// This selector uses only real Krokiet scan modes and engine settings.
// SHA/MD5 menu entries are not available because Krokiet 12.0.2 does not
// implement them. BLAKE3 is already supported and remains the default.
import { Button, CheckBox, ComboBox, ScrollView } from "std-widgets.slint";
import { ActiveTab } from "../globals/common.slint";
import { GuiState } from "../globals/gui_state.slint";
import { Settings } from "../globals/settings.slint";
import { Callabler } from "../globals/callabler.slint";

export component PopupSearchMethodR2 inherits Rectangle {
    callback show_popup();
    callback changed_method();
    callback show_advanced_settings();

    popup := PopupWindow {
        x: 28px;
        y: 52px;
        width: min(865px, root.width - 56px);
        height: min(595px, root.height - 82px);
        close-policy: PopupClosePolicy.close-on-click-outside;

        Rectangle {
            background: #242a31;
            border-color: #627487;
            border-width: 1px;
            border-radius: 5px;

            VerticalLayout {
                padding: 13px;
                spacing: 9px;
                Rectangle {
                    height: 38px;
                    background: #29435c;
                    HorizontalLayout {
                        spacing: 10px;
                        padding-left: 12px;
                        padding-right: 9px;
                        Text {
                            text: "SEARCH METHOD";
                            color: #ffffff;
                            font-weight: 700;
                            font-size: 16px;
                            vertical-alignment: center;
                            horizontal-stretch: 1;
                        }
                        Button { text: "Close"; clicked => { popup.close(); } }
                    }
                }
                Text {
                    text: "Choose the type of scan. Your current source folders and results remain unchanged until you start a new scan.";
                    color: #d7dfe9;
                    font-size: 12px;
                }
                HorizontalLayout {
                    spacing: 10px;

                    Rectangle {
                        width: 328px;
                        background: #20252b;
                        border-color: #49586a;
                        border-width: 1px;
                        VerticalLayout {
                            padding: 8px;
                            spacing: 5px;
                            Text {
                                text: "Scan type";
                                color: #ffffff;
                                font-size: 13px;
                                font-weight: 700;
                            }
                            ScrollView {
                                vertical-stretch: 1;
                                for mode in GuiState.tools_model: Rectangle {
                                    height: 28px;
                                    background: GuiState.active_tab == mode.tab ? #285879 :
                                                (row_hit.has-hover ? #394a5a : #252c34);
                                    row_hit := TouchArea {
                                        mouse-cursor: pointer;
                                        clicked => {
                                            if (GuiState.active_tab != mode.tab) {
                                                GuiState.active_tab = mode.tab;
                                                Callabler.tab_changed();
                                                root.changed_method();
                                            }
                                        }
                                    }
                                    Text {
                                        x: 9px;
                                        width: parent.width - 18px;
                                        text: mode.name;
                                        color: #f1f5f9;
                                        font-size: 12px;
                                        vertical-alignment: center;
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        horizontal-stretch: 1;
                        background: #20252b;
                        border-color: #49586a;
                        border-width: 1px;
                        VerticalLayout {
                            padding: 11px;
                            spacing: 10px;
                            Text {
                                text: "Comparison settings";
                                color: #ffffff;
                                font-size: 13px;
                                font-weight: 700;
                            }
                            if GuiState.active_tab == ActiveTab.DuplicateFiles: VerticalLayout {
                                spacing: 9px;
                                Text {
                                    text: "Compare duplicate files by";
                                    color: #e6edf5;
                                    font-size: 12px;
                                }
                                ComboBox {
                                    model: Settings.duplicates_sub_check_method;
                                    current-index <=> Settings.duplicates_sub_check_method_index;
                                    current-value <=> Settings.duplicates_sub_check_method_value;
                                }
                                Text {
                                    text: "File content hash";
                                    color: #e6edf5;
                                    font-size: 12px;
                                }
                                ComboBox {
                                    model: Settings.duplicates_sub_available_hash_type;
                                    current-index <=> Settings.duplicates_sub_available_hash_type_index;
                                    current-value <=> Settings.duplicates_sub_available_hash_type_value;
                                    enabled: Settings.duplicates_sub_check_method_index == 0;
                                }
                                Text {
                                    text: "BLAKE3 (256-bit) is available and selected by default. CRC32 and XXH3 are also supported.";
                                    color: #b8d0e2;
                                    font-size: 11px;
                                    wrap: word-wrap;
                                }
                                Text {
                                    text: "AllDup algorithms MD5, SHA-1 and SHA-2 are not yet implemented in Krokiet.";
                                    color: #a5adb8;
                                    font-size: 11px;
                                    wrap: word-wrap;
                                }
                                CheckBox {
                                    text: "Case-sensitive file name comparison";
                                    checked <=> Settings.duplicates_sub_name_case_sensitive;
                                }
                                CheckBox {
                                    text: "Use prehash for duplicate-content scans";
                                    checked <=> Settings.duplicate_use_prehash;
                                }
                            }
                            if GuiState.active_tab != ActiveTab.DuplicateFiles: VerticalLayout {
                                spacing: 12px;
                                Text {
                                    text: "Selected: " + (
                                        GuiState.active_tab == ActiveTab.SimilarImages ? "Similar Images" :
                                        GuiState.active_tab == ActiveTab.SimilarVideos ? "Similar Videos" :
                                        GuiState.active_tab == ActiveTab.SimilarMusic ? "Music Duplicates" :
                                        "Krokiet scan mode"
                                    );
                                    color: #e6edf5;
                                    font-size: 12px;
                                }
                                Text {
                                    text: "This scan type retains its existing Krokiet engine and configuration.";
                                    color: #b8d0e2;
                                    font-size: 12px;
                                    wrap: word-wrap;
                                }
                            }
                            Rectangle { vertical-stretch: 1; }
                            Button {
                                text: "Advanced settings for selected scan";
                                enabled: GuiState.available_subsettings;
                                clicked => {
                                    root.show_advanced_settings();
                                    popup.close();
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    height: 27px;
                    background: #20252b;
                    HorizontalLayout {
                        padding-left: 10px;
                        Text {
                            text: "Krokiet 12.0.2   •   Build v2.6AL-R2   •   Scan engine unchanged";
                            color: #bcc8d3;
                            font-size: 11px;
                            vertical-alignment: center;
                        }
                    }
                }
            }
        }
    }

    show_popup() => { popup.show(); }
}
'''
for marker in ("Settings.duplicates_sub_available_hash_type","GuiState.tools_model","Callabler.tab_changed();","Settings.duplicate_use_prehash"):
    if marker not in dialog_text:sys.exit("V26AL_R2_ABORT popup missing "+marker)
# No change whatsoever to scanning/caching/file-action source files.
for p,s in data.items():p.write_text(s,encoding="utf-8")
about.write_text(about_s,encoding="utf-8")
dialog.write_text(dialog_text,encoding="utf-8")
print("V26AL_R2_OK: single Search Method top toolbar button; 14 real modes; native hash settings incl BLAKE3")
