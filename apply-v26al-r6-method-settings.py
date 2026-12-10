#!/usr/bin/env python3
"""R6: show real method-specific settings in the right-hand chooser pane.

Keep engine and existing Settings bindings. All configurable modes reuse their
native ToolSettings UI; the left selector stays open during configuration.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r6-method-settings.py czkawka")
base=Path(sys.argv[1])
popup=base/"krokiet/ui/popups/popup_search_method_r2.slint"
tool=base/"krokiet/ui/screens/tool_settings.slint"
main=base/"krokiet/ui/main_window.slint"
about=base/"krokiet/ui/screens/about.slint"
if any(not p.is_file() for p in (popup,tool,main,about)):sys.exit("R6_ABORT missing Slint UI file")
p=popup.read_text(encoding="utf-8")
t=tool.read_text(encoding="utf-8")
m=main.read_text(encoding="utf-8")
a=about.read_text(encoding="utf-8")
if "V26AL_R6_METHOD_SETTINGS" in p:sys.exit("R6_ABORT already applied")
def one(text,old,new,label):
    n=text.count(old)
    if n!=1:sys.exit(f"R6_ABORT {label}: expected one anchor, got {n}; no files changed")
    return text.replace(old,new,1)

p=one(p,'import { Callabler } from "../globals/callabler.slint";',
'''import { Callabler } from "../globals/callabler.slint";
import { ToolSettings } from "../screens/tool_settings.slint"; // V26AL_R6_METHOD_SETTINGS''',"import real settings")
p=one(p,'width: min(865px, root.width - 56px);',
        'width: min(1060px, root.width - 56px);',"wide popup")
p=one(p,'height: min(595px, root.height - 82px);',
        'height: min(690px, root.height - 82px);',"taller popup")
p=one(p,'width: 328px;','width: 280px;',"left nav width")
p=one(p,'''                                            // The selector is a command, not a navigation page.
                                            popup.close();''',
'''                                            // Stay open so the right-hand options can be configured.''',"keep selector open")
p=one(p,'''Button { text: "Close"; clicked => { popup.close(); } }''',
        '''Button { text: "Done"; clicked => { popup.close(); } }''',"finish button")
# Replace the R5 right pane content, while retaining its surrounding Rectangle.
begin='''                        VerticalLayout {
                            padding: 11px;
                            spacing: 10px;
                            Text {
                                text: "Comparison settings";'''
if p.count(begin)!=1:sys.exit("R6_ABORT right pane begin anchor")
start=p.index(begin)
end_anchor='''                        }
                    }
                }
                Rectangle {
                    height: 27px;'''
if p.count(end_anchor)!=1:sys.exit("R6_ABORT right pane end anchor")
end=p.index(end_anchor,start)
right='''                        VerticalLayout {
                            padding: 9px;
                            spacing: 6px;
                            Text {
                                text: "Search method options";
                                color: #ffffff;
                                font-size: 14px;
                                font-weight: 700;
                            }
                            Text {
                                text: "Configure the highlighted method here. Changes apply to the next scan.";
                                color: #c6d8e5;
                                font-size: 11px;
                                wrap: word-wrap;
                            }
                            Rectangle {
                                background: #262c33;
                                border-width: 1px;
                                border-color: #414c59;
                                vertical-stretch: 1;
                                // Native Krokiet widgets, bound directly to Settings.
                                if GuiState.available_subsettings: ToolSettings {
                                    x: 0px;
                                    y: 0px;
                                    width: parent.width;
                                    height: parent.height;
                                }
                                if !GuiState.available_subsettings: Text {
                                    x: 12px;
                                    y: 12px;
                                    width: parent.width - 24px;
                                    text: "This search method has no additional method-specific settings. Shared source, size and exclusion filters are available under Settings.";
                                    color: #d2dce5;
                                    wrap: word-wrap;
                                    font-size: 12px;
                                }
                            }
                            HorizontalLayout {
                                spacing: 8px;
                                Button {
                                    text: "Use selected method";
                                    clicked => { popup.close(); }
                                }
                                Rectangle { horizontal-stretch: 1; }
                                Text {
                                    text: "Scan starts from the main window";
                                    color: #aabecf;
                                    font-size: 11px;
                                    vertical-alignment: center;
                                }
                            }
'''
p=p[:start]+right+p[end:]
# ToolSettings already contains method-specific comparisons for every supported
# scan type. Duplicate Files also needs access to the real prehash control here.
dupe='''            CheckBoxWrapper {
                text: Translations.subsettings_duplicates_name_case_sensitive_text;
                checked <=> Settings.duplicates_sub_name_case_sensitive;
                height: 25px;
            }
'''
if t.count(dupe)!=1:sys.exit("R6_ABORT duplicate checkbox anchor")
t=t.replace(dupe,dupe+'''
            CheckBoxWrapper {
                text: "Use prehash for content comparisons";
                checked <=> Settings.duplicate_use_prehash;
                enabled: Settings.duplicates_sub_check_method_index == 0;
                height: 25px;
            }
            LabelText {
                label_text: Settings.duplicates_sub_check_method_index == 0
                    ? "Content hashing compares actual file data."
                    : "Name and size comparisons do not prove identical content.";
                label_height: 28px;
            }
''',1)
m=one(m,'title: "Krokiet 12.0.2  |  Build v2.6AL-R5";',
      'title: "Krokiet 12.0.2  |  Build v2.6AL-R6";',"window build")
a=one(a,'text: "Krokiet 12.0.2  |  Build v2.6AL-R5";',
      'text: "Krokiet 12.0.2  |  Build v2.6AL-R6";',"about build")
p=one(p,'Krokiet 12.0.2   •   Build v2.6AL-R5   •   Scan engine unchanged',
      'Krokiet 12.0.2   •   Build v2.6AL-R6   •   Scan engine unchanged',"popup build")
# Commit UI changes only after all checks pass.
for path,contents in ((popup,p),(tool,t),(main,m),(about,a)):
    path.write_text(contents,encoding="utf-8")
print("R6_OK configurable methods use live ToolSettings; selection remains open; scan engine untouched")
