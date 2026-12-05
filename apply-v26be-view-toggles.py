#!/usr/bin/env python3
"""v2.6BE: visible persistent view toggles in the canonical top menu bar.
No scanner, selection-result model, or filesystem actions are modified.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26be-view-toggles.py czkawka")
p=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
if not p.is_file():sys.exit("V26BE_ABORT source absent")
s=p.read_text(encoding="utf-8")
if "V26BE_PERSISTENT_VIEW_TOGGLES" in s:sys.exit("V26BE_ABORT patch already applied")
def once(old,new,label):
 global s
 n=s.count(old)
 if n!=1:sys.exit(f"V26BE_ABORT {label} expected 1 source anchor, found {n}; unchanged")
 s=s.replace(old,new,1)
# Existing result UI always retains the same backing model. These switches
# only change visibility of view/configuration surfaces.
brands=['KROKIET CLASSIC','DUPLICATE FINDER']
found=[b for b in brands if s.count('text: "'+b+'";')==1]
if len(found)!=1:sys.exit("V26BE_ABORT brand/menu bar anchor ambiguous")
brand=found[0]
anchor='''                Rectangle { horizontal-stretch: 1; background: transparent; }
                Text {
                    text: "'''+brand+'''";'''
# Use one permanent File Preview control, not an additional toolbar.
controls='''                // V26BE_PERSISTENT_VIEW_TOGGLES: AllDup-style one-click
                // source/options/preview controls within the canonical menu row.
                Rectangle { horizontal-stretch: 1; background: transparent; }
                Rectangle {
                    width: 108px;
                    background: root.classic_source_visible ? #b6d9f1 : (be_folders.has-hover ? #cfdeec : #e7eaf0);
                    be_folders := TouchArea {
                        enabled: !root.scanning && !root.processing;
                        mouse-cursor: pointer;
                        clicked => {
                            root.classic_source_visible = !root.classic_source_visible;
                            root.classic_menu = 0;
                            if (root.classic_source_visible) {
                                GuiState.visible_tool_settings = false;
                            }
                        }
                    }
                    Text {
                        text: root.classic_source_visible ? "Folders ON" : "Folders";
                        color: #182b3c;
                        font-size: 12px;
                        font-weight: 700;
                        horizontal-alignment: center;
                        vertical-alignment: center;
                    }
                }
                Rectangle {
                    width: 110px;
                    background: GuiState.visible_tool_settings ? #b6d9f1 : (be_options.has-hover ? #cfdeec : #e7eaf0);
                    be_options := TouchArea {
                        enabled: !root.scanning && !root.processing && GuiState.available_subsettings;
                        mouse-cursor: pointer;
                        clicked => {
                            GuiState.visible_tool_settings = !GuiState.visible_tool_settings;
                            if (GuiState.visible_tool_settings) {
                                root.classic_source_visible = false;
                                root.diagnostic_show_report = false;
                                GuiState.preview_visible = false;
                            }
                            root.classic_menu = 0;
                        }
                    }
                    Text {
                        text: GuiState.visible_tool_settings ? "Options ON" : "Options";
                        color: #182b3c;
                        font-size: 12px;
                        font-weight: 700;
                        horizontal-alignment: center;
                        vertical-alignment: center;
                    }
                }
                Rectangle {
                    width: 128px;
                    background: GuiState.preview_visible ? #b6d9f1 : (be_preview.has-hover ? #cfdeec : #e7eaf0);
                    be_preview := TouchArea {
                        enabled: !root.scanning && !root.processing;
                        mouse-cursor: pointer;
                        clicked => {
                            GuiState.preview_visible = !GuiState.preview_visible;
                            if (GuiState.preview_visible) {
                                GuiState.visible_tool_settings = false;
                                root.classic_source_visible = false;
                                root.diagnostic_show_report = false;
                            }
                            root.classic_menu = 0;
                        }
                    }
                    Text {
                        text: GuiState.preview_visible ? "Preview ON" : "File Preview";
                        color: #182b3c;
                        font-size: 12px;
                        font-weight: 700;
                        horizontal-alignment: center;
                        vertical-alignment: center;
                    }
                }
                Text {
                    text: "'''+('RESULTS WORKSPACE' if brand=='KROKIET CLASSIC' else brand)+'''";'''
once(anchor,controls,"single top menu header")
# Toggle on repeated activation from the menu, rather than one-way open.
once('''clicked => { root.classic_source_visible = true; root.classic_menu = 0; }''',
     '''clicked => { root.classic_source_visible = !root.classic_source_visible; root.classic_menu = 0; }''',
     "Search > Source Folders toggle")
once('''clicked => { GuiState.visible_tool_settings = true; GuiState.preview_visible = false; root.classic_menu = 0; }''',
     '''clicked => { GuiState.visible_tool_settings = !GuiState.visible_tool_settings; if (GuiState.visible_tool_settings) { GuiState.preview_visible = false; root.classic_source_visible = false; } root.classic_menu = 0; }''',
     "Search > method/options toggle")
once('''text: "26BD\\nKrokiet\\n12.0.2";''','''text: "26BE\\nKrokiet\\n12.0.2";''',"candidate build label")
for marker in ["be_folders := TouchArea","be_options := TouchArea","be_preview := TouchArea",
               "GuiState.preview_visible = !GuiState.preview_visible",
               "root.classic_source_visible = !root.classic_source_visible"]:
 if marker not in s:sys.exit("V26BE_ABORT missing toggle "+marker)
p.write_text(s,encoding="utf-8")
print("V26BE_OK: visible File Preview, Folders, Options with ON/OFF state and matching menu commands")
