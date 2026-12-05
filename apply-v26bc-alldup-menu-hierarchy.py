#!/usr/bin/env python3
"""v2.6BC: manual-grounded top-level Select/Deselect/Search configuration.
Existing scan engine, original row model, and selection algorithms are untouched.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26bc-alldup-menu-hierarchy.py czkawka")
p=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
if not p.is_file():sys.exit("V26BC_ABORT main_window missing")
s=p.read_text(encoding="utf-8")
if "V26BC_MANUAL_MENU" in s:sys.exit("V26BC_ABORT already applied")
def replace1(old,new,label):
 global s
 n=s.count(old)
 if n!=1:sys.exit(f"V26BC_ABORT {label} anchor count {n}; unchanged")
 s=s.replace(old,new,1)
# Match existing desktop tab shape; re-introduce the Select menu that BB removed,
# and provide a genuine separate Deselect menu (as documented by AllDup).
help_marker='''                Rectangle {
                    width: 62px;
                    background: (root.classic_menu == 4)'''
tabs='''                // V26BC_MANUAL_MENU: Select and Deselect are first-class menus.
                Rectangle {
                    width: 76px;
                    background: root.classic_menu == 5 ? #adcbe2 : (bc_select_hover.has-hover ? #cfdeec : #e7eaf0);
                    bc_select_hover := TouchArea {
                        mouse-cursor: pointer;
                        clicked => { root.classic_menu = root.classic_menu == 5 ? 0 : 5; }
                    }
                    Text {
                        text: "Select";
                        color: #182b3c;
                        font-size: 13px;
                        font-weight: 700;
                        vertical-alignment: center;
                        horizontal-alignment: center;
                    }
                }
                Rectangle {
                    width: 89px;
                    background: root.classic_menu == 6 ? #adcbe2 : (bc_deselect_hover.has-hover ? #cfdeec : #e7eaf0);
                    bc_deselect_hover := TouchArea {
                        mouse-cursor: pointer;
                        clicked => { root.classic_menu = root.classic_menu == 6 ? 0 : 6; }
                    }
                    Text {
                        text: "Deselect";
                        color: #182b3c;
                        font-size: 13px;
                        font-weight: 700;
                        vertical-alignment: center;
                        horizontal-alignment: center;
                    }
                }
'''
replace1(help_marker,tabs+help_marker,"top menu insertion")
enabled='!root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0'
def option(menu,label,body):
 return f'''                if root.classic_menu == {menu}: ClassicAccessibleMenuButton {{
                    text: "{label}";
                    available: {enabled if menu in (5,6) else "!root.scanning && !root.processing"};
                    clicked => {{ {body} root.classic_menu = 0; }}
                }}
'''
# Restrict the flat menu strips to ~6 commands; full criteria offered through
# existing PopupSelectResults (21 functional native selection modes).
items=(
 option(5,"Select all","Callabler.select_items(SelectMode.SelectAll);")
 +option(5,"Except first","Callabler.select_all_except_first_in_group();")
 +option(5,"Except newest","Callabler.select_items(SelectMode.SelectAllExceptNewest);")
 +option(5,"Except oldest","Callabler.select_items(SelectMode.SelectAllExceptOldest);")
 +option(5,"Except shortest path","Callabler.select_items(SelectMode.SelectAllExceptShortestPath);")
 +option(5,"All selection criteria...","select_popup_window.x_offset = 250px; select_popup_window.y_offset = 190px; select_popup_window.show_popup();")
 +option(6,"Deselect all","Callabler.select_items(SelectMode.UnselectAll);")
 +option(6,"Invert selection","Callabler.select_items(SelectMode.InvertSelection);")
 +option(6,"Invert within groups","Callabler.select_items(SelectMode.InvertSelectionInGroup);")
 +option(6,"Deselect by criteria...","select_popup_window.x_offset = 250px; select_popup_window.y_offset = 190px; select_popup_window.show_popup();")
 )
close='''                Rectangle { horizontal-stretch: 1; }
                ClassicAccessibleMenuButton { text: "Close"; clicked => { root.classic_menu = 0; } }'''
replace1(close,items+close,"menu command insertion")
# AllDup places source and search settings in a clearly available top menu.
# BB removed duplicated menu items, so add top-level routes back while retaining
# one source workspace as the only editing surface.
search_anchor='''                if root.classic_menu == 1: ClassicAccessibleMenuButton {
                    text: "Duplicate Files";'''
search_items='''                if root.classic_menu == 1: ClassicAccessibleMenuButton {
                    text: "Source folders...";
                    available: !root.scanning && !root.processing;
                    clicked => { root.classic_source_visible = true; root.classic_menu = 0; }
                }
                if root.classic_menu == 1: ClassicAccessibleMenuButton {
                    text: "Search method/options...";
                    available: !root.scanning && !root.processing && GuiState.available_subsettings;
                    clicked => { GuiState.visible_tool_settings = true; GuiState.preview_visible = false; root.classic_menu = 0; }
                }
'''
replace1(search_anchor,search_items+search_anchor,"search configuration")
# Top-level View must expose the preview, regardless of the quick bar.
view_anchor='''                if root.classic_menu == 2: ClassicAccessibleMenuButton {
                    text: "Scan Report";'''
view_action='''                if root.classic_menu == 2: ClassicAccessibleMenuButton {
                    text: GuiState.preview_visible ? "Hide preview" : "Show preview";
                    available: !root.scanning && !root.processing;
                    clicked => { GuiState.visible_tool_settings = false; GuiState.preview_visible = !GuiState.preview_visible; root.classic_menu = 0; }
                }
'''
replace1(view_anchor,view_action+view_anchor,"view preview")
# Keep the full native criteria list ON SCREEN. Previously a ~600px menu
# was positioned above the main window by subtracting its entire height.
replace1('''    select_popup_window := PopupSelectResults {
        property <length> x_offset: 0;
        property <length> y_offset: 0;
        x: max(parent.x, parent.x + x_offset - self.item_width / 2.0);
        y: parent.y + y_offset - self.all_items_height - 5px;''',
         '''    select_popup_window := PopupSelectResults {
        property <length> x_offset: 0;
        property <length> y_offset: 0;
        x: max(parent.x, parent.x + x_offset - self.item_width / 2.0);
        y: max(8px, min(parent.y + y_offset, root.height - self.all_items_height - 12px));''',
         "selection popup stays within visible window")
replace1('text: "26BB\\nKrokiet\\n12.0.2";','text: "26BC\\nKrokiet\\n12.0.2";',"version")
for token in ["SelectMode.SelectAllExceptNewest","SelectMode.SelectAllExceptOldest","SelectMode.SelectAllExceptShortestPath","SelectMode.InvertSelection","select_popup_window.show_popup();"]:
 if token not in s:sys.exit("V26BC_ABORT missing wired selection rule "+token)
p.write_text(s,encoding="utf-8")
print("V26BC_OK: Select/Deselect menus with 10 functional commands, direct Search configuration and View Preview, full native criteria popup retained")
