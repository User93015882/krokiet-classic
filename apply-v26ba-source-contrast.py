#!/usr/bin/env python3
"""v2.6BA: fix unreadable Source Folders controls using explicit accessible colours."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: apply-v26ba-source-contrast.py <czkawka>")
base=Path(sys.argv[1])
source=base/"krokiet/ui/screens/classic_source_workspace.slint"
main=base/"krokiet/ui/main_window.slint"
if not source.is_file() or not main.is_file():sys.exit("V26BA_ABORT: missing expected Slint sources")
s=source.read_text(encoding="utf8")
m=main.read_text(encoding="utf8")
if "V26BA_SOURCE_CONTRAST" in s:sys.exit("V26BA_ABORT: already patched")
def once(a,b,label):
 global s
 count=s.count(a)
 if count!=1:sys.exit(f"V26BA_ABORT: {label} expected once, found {count}; unchanged")
 s=s.replace(a,b,1)
# The recording shows a nearly white header with a white-on-white
# theme-coloured Back to Results Slint Button.
once('''            background: #dfe6ed;''','''            // V26BA_SOURCE_CONTRAST: consistent dark header and explicit label contrast.
            background: #243b51;''',"header background")
once('''                    text: "SOURCE FOLDERS";
                    color: #22364b;''','''                    text: "SOURCE FOLDERS";
                    color: #ffffff;''',"header caption")
# Use explicit text/background rather than std-widgets Button theme colours.
def button(text,action,width,element):
 return f'''Rectangle {{
                            width: {width}px;
                            height: 31px;
                            background: {element}.has-hover ? #367bb0 : #19517f;
                            border-color: #97b7d1;
                            border-width: 1px;
                            {element} := TouchArea {{
                                mouse-cursor: pointer;
                                clicked => {{ {action} }}
                            }}
                            Text {{
                                text: "{text}";
                                color: #ffffff;
                                font-size: 13px;
                                font-weight: 700;
                                vertical-alignment: center;
                                horizontal-alignment: center;
                            }}
                        }}'''
once('''                Button { text: "Back to Results"; clicked => { root.show_results(); } }''',button("Back to Results","root.show_results();","166","v26ba_back"),"back control")
for text,action,width,ident in [
 ("Add path","root.add_path(true);","104","v26ba_add"),
 ("Browse...","root.browse_path(true);","109","v26ba_browse_in"),
 ("Add exclusion","root.add_path(false);","138","v26ba_exclude"),
 ("Browse...","root.browse_path(false);","109","v26ba_browse_out"),
]:
 old=f'Button {{ text: "{text}"; clicked => {{ {action} }} }}'
 once(old,button(text,action,width,ident),text+" "+ident)
version_old='text: "26AZ\\nKrokiet\\n12.0.2";'
if m.count(version_old)!=1:sys.exit("V26BA_ABORT: expected 26AZ build marker missing; unchanged")
m=m.replace(version_old,'text: "26BA\\nKrokiet\\n12.0.2";',1)
for token in ["root.show_results();","root.add_path(true);","root.add_path(false);","root.browse_path(true);","root.browse_path(false);"]:
 if token not in s:sys.exit("V26BA_ABORT: missing action "+token)
source.write_text(s,encoding="utf8")
main.write_text(m,encoding="utf8")
print("V26BA_OK: dark source header, visible Back to Results and four source actions; all callbacks retained")
