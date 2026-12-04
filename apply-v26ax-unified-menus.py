#!/usr/bin/env python3
"""v2.6AX unified AllDup-style menu surface. No scanner/result-model changes."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26ax-unified-menus.py czkawka")
base=Path(sys.argv[1])
paths={"main":base/"krokiet/ui/main_window.slint","actions":base/"krokiet/ui/screens/action_buttons.slint","context":base/"krokiet/ui/components/popup_context_menu.slint"}
if any(not p.is_file() for p in paths.values()):sys.exit("V26AX_ABORT missing UI sources")
data={k:p.read_text(encoding="utf-8") for k,p in paths.items()}
if any("V26AX_UNIFIED_MENUS" in x for x in data.values()):sys.exit("V26AX_ABORT already applied")
def change(k,a,b,label):
 n=data[k].count(a)
 if n!=1:sys.exit(f"V26AX_ABORT {label}: anchor count {n}, expected 1; unchanged")
 data[k]=data[k].replace(a,b,1)
# Delete the redundant results toolbar; actions move into one top-level Selection menu.
a=data["main"].find("        // V26AR_RESULTS_TOOLBAR:")
b=data["main"].find("        // Classic Krokiet toolbar:",a)
if a<0 or b<=a or b-a>7200:sys.exit("V26AX_ABORT results bar boundary invalid")
data["main"]=data["main"][:a]+data["main"][b:]
# Drop redundant Source/Add/Exclude strip. Source Folders is the standalone workspace.
a=data["main"].find("        // Source and scan setup navigation.")
b=data["main"].find("        // V26AP_ACCESSIBLE_SOURCE_MENU:",a)
if a<0 or b<=a or b-a>12000:sys.exit("V26AX_ABORT duplicate source strip boundary invalid")
data["main"]=data["main"][:a]+data["main"][b:]
# Drop second-level Add/Exclude menu: the source workspace has explicit Add path/Browse controls.
a=data["main"].find("        // V26AP_ACCESSIBLE_SOURCE_MENU:")
b=data["main"].find("        // Classic Krokiet toolbar:",a)
if a<0 or b<=a or b-a>6800:sys.exit("V26AX_ABORT duplicate source choice boundary invalid")
data["main"]=data["main"][:a]+data["main"][b:]
# Native top navigation: add single Selection menu, previously buried in two toolbars.
tag='''                Rectangle {
                    width: 62px;
                    background: (root.classic_menu == 4)'''
if data["main"].count(tag)!=1:sys.exit("V26AX_ABORT Help menu anchor")
tab='''                // V26AX_UNIFIED_MENUS: one menu for all selection operations.
                Rectangle {
                    width: 87px;
                    background: root.classic_menu == 5 ? #b8cee3 : (v26ax_select_hover.has-hover ? #cfdeec : #e7eaf0);
                    v26ax_select_hover := TouchArea {
                        clicked => { root.classic_menu = root.classic_menu == 5 ? 0 : 5; }
                    }
                    Text {
                        text: "Selection";
                        color: #233448;
                        font-size: 12px;
                        vertical-alignment: center;
                        horizontal-alignment: center;
                    }
                }
'''
data["main"]=data["main"].replace(tag,tab+tag,1)
# Menu options preserve the existing tested callbacks, without shortcut duplicates.
anchor='''                Rectangle { horizontal-stretch: 1; }
                Button { text: "Close"; clicked => { root.classic_menu = 0; } }'''
selection='''                if root.classic_menu == 5: Button {
                    text: "All";
                    enabled: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_items(SelectMode.SelectAll); root.classic_menu = 0; }
                }
                if root.classic_menu == 5: Button {
                    text: "None";
                    enabled: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_items(SelectMode.UnselectAll); root.classic_menu = 0; }
                }
                if root.classic_menu == 5: Button {
                    text: "Except first";
                    enabled: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_all_except_first_in_group(); root.classic_menu = 0; }
                }
                if root.classic_menu == 5: Button {
                    text: "Except newest";
                    enabled: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_items(SelectMode.SelectAllExceptNewest); root.classic_menu = 0; }
                }
                if root.classic_menu == 5: Button {
                    text: "Except oldest";
                    enabled: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_items(SelectMode.SelectAllExceptOldest); root.classic_menu = 0; }
                }
                if root.classic_menu == 5: Button {
                    text: "More rules...";
                    enabled: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { select_popup_window.x_offset = 160px; select_popup_window.y_offset = 120px; select_popup_window.show_popup(); root.classic_menu = 0; }
                }
                if root.classic_menu == 5: Button {
                    text: "Sort results...";
                    enabled: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { sort_popup_window.x_offset = 300px; sort_popup_window.y_offset = 120px; sort_popup_window.show_popup(); root.classic_menu = 0; }
                }
'''
change("main",anchor,selection+anchor,"Selection menu commands")
# Preview in View rather than a third toolbar.
anchor='''                if root.classic_menu == 2: Button {
                    text: "Messages";'''
preview='''                if root.classic_menu == 2: Button {
                    text: GuiState.preview_visible ? "Hide preview" : "Show preview";
                    enabled: !root.scanning && !root.processing;
                    clicked => {
                        GuiState.visible_tool_settings = false;
                        GuiState.preview_visible = !GuiState.preview_visible;
                        root.classic_menu = 0;
                    }
                }
'''
change("main",anchor,preview+anchor,"View preview command")
# Consolidated ActionButtons: keep scan/stop and destructive controls; duplicate
# Select/Sort buttons hidden only for Duplicate Files, now handled in Selection menu.
change("actions",'''    select_button := Button {
        visible: lists_enabled;''','''    // V26AX_UNIFIED_MENUS: Duplicate Files select lives in the top Selection menu.
    select_button := Button {
        visible: lists_enabled && active_tab != ActiveTab.DuplicateFiles;''',"legacy Select button")
change("actions",'''    sort_button := Button {
        visible: lists_enabled;''','''    sort_button := Button {
        visible: lists_enabled && active_tab != ActiveTab.DuplicateFiles;''',"legacy Sort button")
# Context menu: existing actions and confirmation callbacks are retained, but
# use a compact, grouped Windows-style right-click surface.
change("context",'''    private property <length> menu_item_height: 28px;
    private property <length> divider_height: 5px;''','''    // V26AX_UNIFIED_MENUS: compact contextual actions in functional groups.
    private property <length> menu_item_height: 26px;
    private property <length> divider_height: 4px;''',"context density")
change("context",'''    out property <length> popup_menu_width: max(230px, m_labels.preferred-width);''','''    out property <length> popup_menu_width: max(280px, m_labels.preferred-width);''',"context menu width")
change("context",'''        height: menu_item_height * 13 + divider_height * 5;''','''        height: menu_item_height * 13 + divider_height * 5 + 18px * 5;''',"context menu height")
# Insert descriptive group headers; do not repeat any action command.
for label,needle in [
 ("OPEN",'''                Button {
                    text: Translations.context_menu_open_item_text;'''),
 ("RESULTS",'''                // Remove
                Button {'''),
 ("SELECT",'''                // Select
                Button {'''),
 ("EXCLUDE",'''                // Exclude
                Button {'''),
 ("FILE & PATH",'''                // Rename
                Button {''')]:
 h='''                Rectangle {
                    height: 18px;
                    background: #dce6f0;
                    Text {
                        text: "'''+label+'''";
                        color: #274259;
                        font-size: 11px;
                        font-weight: 700;
                        vertical-alignment: center;
                    }
                }
'''
 change("context",needle,h+needle,"context group "+label)
change("context",'''            border-radius: 5px;
            background: ColorPalette.popup_background;
            border-color: ColorPalette.popup_border_color;''','''            border-radius: 2px;
            background: #eaf0f6;
            border-color: #849bae;''',"context panel style")
# Hide the old app's highly repetitive header after replacement shell; full tool navigation stays.
change("main",'''                    text: "KROKIET  /  DUPLICATE FILE SEARCH";''','''                    text: "DUPLICATE FILES  /  RESULTS WORKSPACE";''',"workspace header")
change("main",'''          text: "KROKIET CLASSIC";''','''          text: "DUPLICATE FINDER";''',"brand caption") if '          text: "KROKIET CLASSIC";' in data["main"] else None
# Stamp exact AX build label after the v26AW rollback step.
change("main", 'text: "26AW\\nKrokiet\\n12.0.2";',
               'text: "26AX\\nKrokiet\\n12.0.2";', "candidate label")

for k,p in paths.items():p.write_text(data[k],encoding="utf-8")
print("V26AX_OK: removed duplicate source/results strips, consolidated Selection and View menus, regrouped contextual actions; untouched scan model")
