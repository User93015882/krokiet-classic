#!/usr/bin/env python3
"""v2.6BD: AllDup-aligned selection rules organised by category."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("usage: apply-v26bd-selection-menu.py czkawka")
base=Path(sys.argv[1]);main=base/"krokiet/ui/main_window.slint";popup=base/"krokiet/ui/popups/popup_select_results.slint"
if not main.is_file() or not popup.is_file():sys.exit("V26BD_ABORT files missing")
m=main.read_text(encoding="utf-8");old=popup.read_text(encoding="utf-8")
if "V26BD_CRITERIA_CATEGORIES" in m:sys.exit("V26BD_ABORT already patched")
a=m.find("        // V26AZ_HIGH_CONTRAST:");b=m.find("        // Classic Krokiet toolbar:",a)
if a<0 or b<a or b-a>13000:sys.exit("V26BD_ABORT duplicate ribbon anchors")
m=m[:a]+'''        // V26BD_CRITERIA_CATEGORIES: only one selection command surface.
'''+m[b:]
loc='''        y: max(8px, min(parent.y + y_offset, root.height - self.all_items_height - 12px));'''
if m.count(loc)!=1:sys.exit("V26BD_ABORT popup location")
m=m.replace(loc,'''        y: max(8px, min(parent.y + 60px, root.height - 490px));''',1)
stamp='text: "26BC\\nKrokiet\\n12.0.2";'
if m.count(stamp)!=1:sys.exit("V26BD_ABORT version")
m=m.replace(stamp,'text: "26BD\\nKrokiet\\n12.0.2";',1)
categories=[
("GENERAL",["SelectAll","UnselectAll","InvertSelection","InvertSelectionInGroup"]),
("SIZE",["SelectTheBiggestSize","SelectTheSmallestSize","SelectAllExceptBiggestSize","SelectAllExceptSmallestSize"]),
("DATE",["SelectNewest","SelectOldest","SelectAllExceptNewest","SelectAllExceptOldest"]),
("PATH",["SelectShortestPath","SelectLongestPath","SelectAllExceptShortestPath","SelectAllExceptLongestPath"]),
("IMAGE RESOLUTION",["SelectTheBiggestResolution","SelectTheSmallestResolution","SelectAllExceptBiggestResolution","SelectAllExceptSmallestResolution"]),
("ADVANCED",["SelectCustom"])]
if sum(len(z) for _,z in categories)!=21:sys.exit("V26BD_ABORT missed enum")
def category(name,modes):
 expr=" || ".join("i.data == SelectMode."+z for z in modes)
 return '''                    Text { text: "'''+name+'''"; color: #ffffff; font-size: 13px; font-weight: 700; height: 23px; }
                    for i in root.model: Button {
                        visible: '''+expr+''';
                        height: self.visible ? 32px : 0px;
                        text: i.name;
                        clicked => {
                            if (i.data == SelectMode.SelectCustom) {
                                root.open_custom_select_popup();
                            } else {
                                Callabler.select_items(i.data);
                            }
                            popup_window.close();
                        }
                    }
'''
columns=""
for subset in (categories[:2],categories[2:4],categories[4:]):
 columns+='''                    Rectangle {
                        horizontal-stretch: 1;
                        background: #253d53;
                        VerticalLayout {
                            padding: 8px;
                            spacing: 3px;
'''
 for name,modes in subset:columns+=category(name,modes)
 columns+='''                            Rectangle { vertical-stretch: 1; background: transparent; }
                        }
                    }
'''
new='''// V26BD_CRITERIA_CATEGORIES: three-column grouped selection rules
import { Button } from "std-widgets.slint";
import { SelectMode, SelectModel } from "../globals/common.slint";
import { Callabler } from "../globals/callabler.slint";
import { GuiState } from "../globals/gui_state.slint";

export component PopupSelectResults inherits Rectangle {
    callback show_popup();
    callback close_popup();
    callback open_custom_select_popup();
    property <[SelectModel]> model: GuiState.select_results_list;
    property <length> item_height: 32px;
    out property <length> all_items_height: 460px;
    out property <length> item_width: 860px;
    popup_window := PopupWindow {
        width: 860px;
        height: 460px;
        close-policy: PopupClosePolicy.close-on-click-outside;
        Rectangle {
            background: #172c40;
            border-color: #85a8c2;
            border-width: 1px;
            VerticalLayout {
                padding: 8px;
                spacing: 8px;
                Rectangle {
                    background: #254f74;
                    height: 32px;
                    Text {
                        text: "SELECTION CRITERIA";
                        color: #ffffff;
                        font-size: 15px;
                        font-weight: 700;
                        vertical-alignment: center;
                    }
                }
                HorizontalLayout {
                    spacing: 8px;
'''+columns+'''                }
            }
        }
    }
    show_popup() => { popup_window.show(); }
    close_popup() => { popup_window.close(); }
}
'''
if "export component PopupSelectResults" not in old:sys.exit("V26BD_ABORT unexpected popup")
main.write_text(m,encoding="utf-8");popup.write_text(new,encoding="utf-8")
print("V26BD_OK 21 native criteria grouped, extra results ribbon removed")
