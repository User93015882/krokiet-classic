#!/usr/bin/env python3
"""v2.6BK: move Source Folders out of the legacy results layout geometry.
The results table and scanning engine remain mounted and unchanged.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26bk-root-source-surface.py czkawka")
base=Path(sys.argv[1]);p=base/"krokiet/ui/main_window.slint"
if not p.is_file():sys.exit("V26BK_ABORT missing main_window.slint")
s=p.read_text(encoding="utf-8")
if "V26BK_ROOT_SOURCE_SURFACE" in s:sys.exit("V26BK_ABORT already applied")
def once(old,new,label):
 global s
 n=s.count(old)
 if n!=1:sys.exit(f"V26BK_ABORT {label} expected 1, got {n}; unchanged")
 s=s.replace(old,new,1)
# Source mode gets its own light window canvas; leave results theme intact.
once('''    default-font-size: FontSizes.normal;''',
'''    default-font-size: FontSizes.normal;
    // V26BK_ROOT_SOURCE_SURFACE: light native configuration workspace, while
    // retaining the pre-existing theme for the separate results workspace.
    background: root.classic_source_visible ? #ffffff : (Settings.dark_theme ? #1c1c1c : #ffffff);''',
"root window background")
# Keep the old embedded component mounted but invisible, so existing UI bindings
# remain available; the real visible instance below is a sibling of the main
# layout and is positioned relative to the full window.
once('''                        visible: root.classic_source_visible && !root.scanning && !root.processing;
                        add_path(included) => {''',
'''                        // Superseded by the window-level source surface below.
                        visible: false;
                        add_path(included) => {''',
"disable embedded source surface")
anchor='''    new_directory_popup_window := PopupNewDirectories {'''
root_overlay='''    // V26BK_ROOT_SOURCE_SURFACE: geometry is relative to the native Window,
    // not the legacy MainList/results container. Fill all remaining space
    // beneath the two 49px AllDup-style configuration toolbar rows.
    root_source_surface := ClassicSourceWorkspace {
        x: 0px;
        y: 100px;
        width: root.width;
        height: max(0px, root.height - 100px);
        z: 110;
        visible: root.classic_source_visible && !root.scanning && !root.processing;
        add_path(included) => {
            GuiState.choosing_include_directories = included;
            new_directory_popup_window.show_popup();
        }
        browse_path(included) => {
            root.folder_choose_requested(included);
        }
        show_results => {
            root.classic_source_visible = false;
            root.classic_menu = 0;
        }
    }

'''
once(anchor,root_overlay+anchor,"window-level source surface")
# The legacy status and bottom panel should never paint over the clean source
# canvas; both remain alive for results and in-scan use.
for name in ["root_source_surface := ClassicSourceWorkspace","height: max(0px, root.height - 100px)","main_list := MainList","root.folder_choose_requested(included)"]:
 if name not in s:sys.exit("V26BK_ABORT missing callback/model "+name)
once('text: "26BJ\\nKrokiet\\n12.0.2";',
     'text: "26BK\\nKrokiet\\n12.0.2";',
     "version marker")
p.write_text(s,encoding="utf-8")
print("V26BK_OK root-level light source canvas fills window beneath main toolbars; existing scan/results state untouched")
