#!/usr/bin/env python3
"""v2.6BF: right-click context commands use explicit, theme-independent contrast."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26bf-context-contrast.py czkawka")
base=Path(sys.argv[1])
context=base/"krokiet/ui/components/popup_context_menu.slint"
main=base/"krokiet/ui/main_window.slint"
if not context.is_file() or not main.is_file():sys.exit("V26BF_ABORT missing context/main file")
s=context.read_text(encoding="utf-8"); m=main.read_text(encoding="utf-8")
if "V26BF_CONTEXT_CONTRAST" in s:sys.exit("V26BF_ABORT already applied")
needle='''export component PopupContextMenu inherits Rectangle {'''
component='''// V26BF_CONTEXT_CONTRAST: original callbacks retained; no theme-derived
// std-widgets Button colors can produce white text on white background.
component ContextAction inherits Rectangle {
    in property <string> text;
    callback clicked();
    height: 26px;
    background: context_hit.has-hover ? #c4dcef : #f3f7fb;
    context_hit := TouchArea {
        mouse-cursor: pointer;
        clicked => { root.clicked(); }
    }
    Text {
        x: 9px;
        width: parent.width - 18px;
        text: root.text;
        color: #162a3a;
        font-size: 12px;
        font-weight: 600;
        vertical-alignment: center;
        horizontal-alignment: left;
        overflow: elide;
    }
}

'''
if s.count(needle)!=1:sys.exit("V26BF_ABORT context component anchor")
s=s.replace(needle,component+needle,1)
# Leave the offscreen width-measurement buttons unchanged. Replace only menu
# controls inside the PopupWindow; their existing callbacks are unchanged.
a=s.find("    popup_window := PopupWindow {")
b=s.find("    show_popup() =>",a)
if a<0 or b<a:sys.exit("V26BF_ABORT popup boundary missing")
region=s[a:b]
num=region.count("                Button {")
if num!=13:sys.exit(f"V26BF_ABORT expected 13 actions, found {num}")
region=region.replace("                Button {","                ContextAction {")
# Light popup surface with high-contrast neutral divider and section headings.
if region.count("background: #eaf0f6;")!=1:sys.exit("V26BF_ABORT prior AX background absent")
region=region.replace("background: #eaf0f6;","background: #f3f7fb;",1)
region=region.replace("ColorPalette.popup_border_color.with_alpha(0.25)","#bdcbd6")
# In the existing grouped design the five section heading backgrounds are pale
# blue and titles are dark; preserve those contrasting colours.
if region.count('background: #dce6f0;')!=5:sys.exit("V26BF_ABORT expected 5 category headers")
s=s[:a]+region+s[b:]
# Static verification for every file operation: this must remain wiring-only.
for callback in ["open_item","open_parent","remove_from_results","remove_all_from_folder","remove_all_from_folder_recursive","select_all_from_folder","select_all_from_folder_recursive","exclude_parent_folder","exclude_item","rename_item","copy_file_name","copy_parent_folder_path","copy_full_path"]:
 if f"root.{callback}();" not in s:sys.exit("V26BF_ABORT lost callback "+callback)
stamp='text: "26BE\\nKrokiet\\n12.0.2";'
if m.count(stamp)!=1:sys.exit("V26BF_ABORT BE candidate label absent")
m=m.replace(stamp,'text: "26BF\\nKrokiet\\n12.0.2";',1)
context.write_text(s,encoding="utf-8");main.write_text(m,encoding="utf-8")
print("V26BF_OK: 13 readable actions, explicit hover/foreground and all original callbacks")
