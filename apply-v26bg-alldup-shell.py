#!/usr/bin/env python3
"""v2.6BG: remove persistent Krokiet tool sidebar; expose all search methods on top."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26bg-alldup-shell.py czkawka")
base=Path(sys.argv[1]);main=base/"krokiet/ui/main_window.slint"
popup=base/"krokiet/ui/popups/popup_search_methods_classic.slint"
if not main.is_file() or popup.exists():sys.exit("V26BG_ABORT: missing main or popup already exists")
s=main.read_text(encoding="utf-8")
if "V26BG_ALLDUP_SHELL" in s:sys.exit("V26BG_ABORT: already applied")
def once(old,new,label):
 global s
 if s.count(old)!=1:sys.exit(f"V26BG_ABORT {label} anchor count {s.count(old)}; unchanged")
 s=s.replace(old,new,1)
old='''            LeftSidePanel {
                horizontal-stretch: 0.0;
                changed_active_tab() => {
                    GuiState.preview_visible = false;
                    main_list.changed_active_tab();
                }
            }

'''
once(old,'''            // V26BG_ALLDUP_SHELL: the former Krokiet left navigation is
            // replaced by the complete Search Method drop-down in the top
            // desktop toolbar. All search modes remain accessible.
''',"sidebar removal")
once('''import { LeftSidePanel } from "screens/left_side_panel.slint";''',
'''import { PopupSearchMethodsClassic } from "popups/popup_search_methods_classic.slint";''',"import replacement")
old='''    select_popup_window := PopupSelectResults {'''
popup_instance='''    // Every search mode in GuiState.tools_model is available via the
    // single AllDup-style Search Method chooser, with original tab callbacks.
    search_method_popup_window := PopupSearchMethodsClassic {
        x: 0; y: 0;
        width: root.width;
        height: root.height;
        changed_active_tab => {
            GuiState.preview_visible = false;
            GuiState.visible_tool_settings = false;
            root.classic_source_visible = false;
            root.diagnostic_show_report = false;
            root.classic_menu = 0;
            main_list.changed_active_tab();
        }
    }

'''
once(old,popup_instance+old,"popup instance")
# Button sits in the same permanently visible menu bar as Preview and Folders.
old='''                // V26BE_PERSISTENT_VIEW_TOGGLES: AllDup-style one-click'''
method='''                // V26BG_ALLDUP_SHELL: top-level Search Method chooser
                // replaces the old fixed Krokiet navigation sidebar.
                Rectangle {
                    width: 145px;
                    background: bg_method_hover.has-hover ? #cfdeec : #e7eaf0;
                    bg_method_hover := TouchArea {
                        enabled: !root.scanning && !root.processing;
                        mouse-cursor: pointer;
                        clicked => {
                            root.classic_menu = 0;
                            search_method_popup_window.show_popup();
                        }
                    }
                    Text {
                        text: "Search Method ▾";
                        color: #182b3c;
                        font-weight: 700;
                        font-size: 12px;
                        vertical-alignment: center;
                        horizontal-alignment: center;
                    }
                }
'''
once(old,method+old,"top search button")
# Place Search Method in existing Search menu too, for keyboard/menu discovery.
old='''                if root.classic_menu == 1: ClassicAccessibleMenuButton {
                    text: "Source folders...";'''
method_menu='''                if root.classic_menu == 1: ClassicAccessibleMenuButton {
                    text: "Search Method...";
                    available: !root.scanning && !root.processing;
                    clicked => {
                        root.classic_menu = 0;
                        search_method_popup_window.show_popup();
                    }
                }
'''
once(old,method_menu+old,"Search menu method")
once('''text: "26BF\\nKrokiet\\n12.0.2";''','''text: "26BG\\nKrokiet\\n12.0.2";''',"build label")
popup_src='''// V26BG_ALLDUP_SHELL: show all native search modes, no fabricated features.
// This is a temporary desktop-style search-mode popup, not an AllDup-branded product.
import { GuiState } from "../globals/gui_state.slint";
import { Callabler } from "../globals/callabler.slint";

export component PopupSearchMethodsClassic inherits Rectangle {
    callback show_popup();
    callback changed_active_tab();
    popup_window := PopupWindow {
        width: 290px;
        height: GuiState.tools_model.length * 31px + 43px;
        close-policy: PopupClosePolicy.close-on-click-outside;
        Rectangle {
            background: #f0f4f8;
            border-width: 1px;
            border-color: #859cad;
            VerticalLayout {
                padding: 7px;
                spacing: 1px;
                Rectangle {
                    height: 28px;
                    background: #2d577b;
                    Text {
                        text: "SEARCH METHODS";
                        font-size: 13px;
                        color: #ffffff;
                        font-weight: 700;
                        vertical-alignment: center;
                    }
                }
                for method in GuiState.tools_model: Rectangle {
                    height: 30px;
                    background: GuiState.active_tab == method.tab ? #bbd9ee : (hit.has-hover ? #d9e8f5 : #f0f4f8);
                    hit := TouchArea {
                        mouse-cursor: pointer;
                        clicked => {
                            if (GuiState.active_tab != method.tab) {
                                GuiState.active_tab = method.tab;
                                Callabler.tab_changed();
                                root.changed_active_tab();
                            }
                            popup_window.close();
                        }
                    }
                    Text {
                        x: 9px;
                        width: parent.width - 18px;
                        text: method.name;
                        color: #152c40;
                        font-size: 12px;
                        font-weight: 600;
                        vertical-alignment: center;
                    }
                }
            }
        }
    }
    show_popup() => { popup_window.show(); }
}
'''
if "GuiState.tools_model" not in popup_src:sys.exit("V26BG_ABORT tools model not bound")
main.write_text(s,encoding="utf-8")
popup.write_text(popup_src,encoding="utf-8")
print("V26BG_OK sidebar removed, all search methods accessible in top menu and chooser, no scan engine changes")
