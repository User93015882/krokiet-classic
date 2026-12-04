#!/usr/bin/env python3
"""v2.6AZ accessible high-contrast visible controls; unchanged scan engine and row models."""
from pathlib import Path
import sys,re
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26az-visible-contrast.py czkawka")
base=Path(sys.argv[1]); main=base/"krokiet/ui/main_window.slint"
menu_file=base/"krokiet/ui/components/classic_accessible_menu_button.slint"
if not main.is_file() or menu_file.exists():sys.exit("V26AZ_ABORT missing main or preexisting component")
s=main.read_text(encoding="utf8")
if "V26AZ_HIGH_CONTRAST" in s:sys.exit("V26AZ_ABORT already applied")
a=s.find("        // V26AY_ONE_CLICK_ACTIONS:")
b=s.find("        // Classic Krokiet toolbar:",a)
if a<0 or b<a or b-a>8500:sys.exit("V26AZ_ABORT AY strip boundary")
def tile(title,width,action,enabled="true",last=False):
    return f'''                Rectangle {{
                    width: {width}px;
                    height: 37px;
                    border-width: 1px;
                    border-color: {("("+enabled+")")} ? #85b6dc : #62717d;
                    background: !({enabled}) ? #3e4b56 : (az_{title.lower().replace(" ","_").replace(".","").replace("-","")}.has-hover ? #356e9b : #204a6e);
                    az_{title.lower().replace(" ","_").replace(".","").replace("-","")} := TouchArea {{
                        enabled: {enabled};
                        mouse-cursor: pointer;
                        clicked => {{ {action} }}
                    }}
                    Text {{
                        text: "{title}";
                        font-size: 13px;
                        font-weight: 700;
                        color: ({enabled}) ? #ffffff : #d1d8de;
                        horizontal-alignment: center;
                        vertical-alignment: center;
                    }}
                }}
'''
enabled='!root.scanning && !root.processing'
results=enabled+' && root.duplicate_files_model.length > 0'
strip='''        // V26AZ_HIGH_CONTRAST: essential commands readable without opening menus.
        // Full-size, deliberately dark controls with high-contrast white text.
        if !root.classic_source_visible && GuiState.active_tab == ActiveTab.DuplicateFiles: Rectangle {
            height: 49px;
            background: #142b40;
            border-color: #7f9cb4;
            border-width: 1px;
            HorizontalLayout {
                spacing: 7px;
                padding-left: 9px;
                padding-right: 9px;
'''
strip+=tile("Folders",94,"root.classic_source_visible = true; root.classic_menu = 0;",enabled)
strip+=tile("Search options",145,"GuiState.visible_tool_settings = true; GuiState.preview_visible = false; root.classic_menu = 0;",enabled+" && GuiState.available_subsettings")
strip+=tile("Except first",119,"Callabler.select_all_except_first_in_group();",results)
strip+=tile("Deselect all",116,"Callabler.select_items(SelectMode.UnselectAll);",results)
strip+=tile("Selection rules",150,"select_popup_window.x_offset = 160px; select_popup_window.y_offset = 120px; select_popup_window.show_popup();",results)
strip+=tile("Sort results",116,"sort_popup_window.x_offset = 300px; sort_popup_window.y_offset = 120px; sort_popup_window.show_popup();",results)
strip+=tile("Preview",94,"GuiState.visible_tool_settings = false; GuiState.preview_visible = !GuiState.preview_visible;",enabled)
strip+='''                Rectangle { horizontal-stretch: 1; background: transparent; }
            }
        }
'''
# Keep commands on one row and no additional horizontal scroll.
s=s[:a]+strip+s[b:]
# Dedicated styled menu item replaces theme-dependent default Button with
# fully custom colors, clear hover/disabled state and same callbacks.
component='''// V26AZ_HIGH_CONTRAST: an accessible menu action with explicit contrast.
export component ClassicAccessibleMenuButton inherits Rectangle {
    in property <string> text;
    in property <bool> available: true;
    callback clicked();
    height: 34px;
    border-color: root.available ? #668ead : #46586a;
    border-width: 1px;
    background: !root.available ? #344352 : (hit.has-hover ? #326d9a : #21445f);
    hit := TouchArea {
        enabled: root.available;
        mouse-cursor: pointer;
        clicked => { root.clicked(); }
    }
    Text {
        text: root.text;
        color: root.available ? #ffffff : #c7cfd7;
        font-size: 13px;
        font-weight: 600;
        vertical-alignment: center;
        horizontal-alignment: center;
    }
}
'''
imp='import { ActionButtons } from "screens/action_buttons.slint";'
if s.count(imp)!=1:sys.exit("V26AZ_ABORT import anchor")
s=s.replace(imp,imp+'\nimport { ClassicAccessibleMenuButton } from "components/classic_accessible_menu_button.slint";',1)
# Strictly scope conversion to five top menu sections, not unrelated tool buttons.
start=s.index('''        if root.classic_menu != 0: Rectangle {''')
end=s.index('''        // Classic Krokiet toolbar:''',start)
chunk=s[start:end]
n=len(re.findall(r'if root.classic_menu == [1-5]: Button \{',chunk))
if n<10:sys.exit(f"V26AZ_ABORT found only {n} menu commands")
chunk=re.sub(r'(if root\.classic_menu == [1-5]: )Button \{',r'\1ClassicAccessibleMenuButton {',chunk)
chunk=chunk.replace('Button { text: "Close"; clicked => { root.classic_menu = 0; } }','ClassicAccessibleMenuButton { text: "Close"; clicked => { root.classic_menu = 0; } }')
# Transform only enabled lines attached to menu items (all in this section).
chunk=re.sub(r'(^\s*)enabled:',r'\1available:',chunk,flags=re.M)
# Menu region might be inside this section BEFORE toolbar, ensure 34px row increased.
chunk=chunk.replace('''        if root.classic_menu != 0: Rectangle {
            height: 34px;
            background: #303b46;''','''        if root.classic_menu != 0: Rectangle {
            height: 46px;
            background: #142b40;''')
s=s[:start]+chunk+s[end:]
# Native-style top menu has legible, not washed-out selected and inactive labels.
old='text: "26AY\\nKrokiet\\n12.0.2";'
if s.count(old)!=1:sys.exit("V26AZ_ABORT AY version marker")
s=s.replace(old,'text: "26AZ\\nKrokiet\\n12.0.2";',1)
if s.count('ClassicAccessibleMenuButton {') < n:sys.exit("V26AZ_ABORT incomplete menu conversion")
main.write_text(s,encoding="utf8")
menu_file.write_text(component,encoding="utf8")
print(f"V26AZ_OK: seven high-contrast one-click tools and {n} clearly labelled styled menu commands")
