#!/usr/bin/env python3
"""v2.6BB: consolidate command ownership; remove redundant source and menu surfaces."""
from pathlib import Path
import re,sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26bb-consolidated-workspace.py czkawka")
root=Path(sys.argv[1])
p=root/"krokiet/ui/main_window.slint"
if not p.is_file():sys.exit("V26BB_ABORT main window missing")
s=p.read_text(encoding="utf-8")
if "V26BB_SINGLE_COMMAND_SURFACE" in s:sys.exit("V26BB_ABORT already applied")
# Remove only complete Slint items with balanced braces, including nested callbacks.
def remove_item(open_marker,label):
 global s
 starts=[m.start() for m in re.finditer(re.escape(open_marker),s)]
 if len(starts)!=1:sys.exit(f"V26BB_ABORT {label}: expected one item, found {len(starts)}; unchanged")
 i=starts[0]
 j=s.find("{",i)
 if j<0:sys.exit("V26BB_ABORT no opening brace "+label)
 depth=0
 for k in range(j,len(s)):
  if s[k]=="{":depth+=1
  elif s[k]=="}":
   depth-=1
   if depth==0:break
 else:sys.exit("V26BB_ABORT unclosed item "+label)
 s=s[:i]+s[k+1:]
# Remove top-level Selection tab, because all selection rules are already
# available from always-visible one-click actions and Selection Rules popup.
sel_start=s.find("                // V26AX_UNIFIED_MENUS: one menu for all selection operations.")
sel_end=s.find("                Rectangle {\n                    width: 62px;\n                    background: (root.classic_menu == 4)",sel_start)
if sel_start<0 or sel_end<sel_start or sel_end-sel_start>1600:sys.exit("V26BB_ABORT selection tab bounds")
s=s[:sel_start]+s[sel_end:]
# AX duplicated selection commands 7 times in another menu row.
for text in ["All","None","Except first","Except newest","Except oldest","More rules...","Sort results..."]:
 marker=f'''if root.classic_menu == 5: ClassicAccessibleMenuButton {{
                    text: "{text}";'''
 remove_item(marker,"duplicate Selection menu "+text)
# Search > Source Folders and Options duplicate the direct one-click commands.
for menu,text in [(1,"Source Folders"),(1,"Search Options"),(2,"Duplicate Results"),(2,"Show preview"),(2,"Hide preview"),(3,"Show Source Folders")]:
 # Show/Hide preview is dynamic caption, rather than individual literals.
 if text in ("Show preview","Hide preview"):continue
 marker=f'''if root.classic_menu == {menu}: ClassicAccessibleMenuButton {{
                    text: "{text}";'''
 remove_item(marker,"redundant top command "+text)
# Preview menu uses dynamic label.
remove_item('''if root.classic_menu == 2: ClassicAccessibleMenuButton {
                    text: GuiState.preview_visible ? "Hide preview" : "Show preview";''',"duplicate preview action")
# Hide the legacy source-folder tray in Results. The complete, dedicated
# Source Folders workspace remains available from the one-click Folders button.
# Preserve Messages/Errors panel when explicitly chosen.
old='''        bottom_panel := BottomPanel {
            visible: !root.classic_source_visible;'''
new='''        // V26BB_SINGLE_COMMAND_SURFACE: source paths are edited only in
        // ClassicSourceWorkspace, never in a duplicate bottom directories tray.
        bottom_panel := BottomPanel {
            visible: !root.classic_source_visible && GuiState.bottom_panel_visibility == BottomPanelVisibility.TextErrors;'''
if s.count(old)!=1:sys.exit("V26BB_ABORT bottom panel anchor")
s=s.replace(old,new,1)
# Rename menu strip to reflect what it contains; View remains Report/Messages,
# Tools remains Options, Help retains About. Search retains search modes.
v='text: "26BA\\nKrokiet\\n12.0.2";'
if s.count(v)!=1:sys.exit("V26BB_ABORT version marker")
s=s.replace(v,'text: "26BB\\nKrokiet\\n12.0.2";',1)
# Count all remaining top menu commands and prevent invisible orphan Selection menu.
if 'if root.classic_menu == 5: ClassicAccessibleMenuButton' in s:sys.exit("V26BB_ABORT orphan Selection command")
if 'V26AY_ONE_CLICK_ACTIONS' in s:sys.exit("V26BB_ABORT obsolete AY toolbar still present")
for action in ["Callabler.select_all_except_first_in_group();","Callabler.select_items(SelectMode.UnselectAll);","select_popup_window.show_popup();","sort_popup_window.show_popup();"]:
 if action not in s:sys.exit("V26BB_ABORT lost essential action "+action)
p.write_text(s,encoding="utf-8")
print("V26BB_OK: removed 12 redundant top-menu items, Selection tab and bottom source-folder tray; essential actions preserved")
