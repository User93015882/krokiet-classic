#!/usr/bin/env python3
"""R4: remove redundant header, choose method before Scan, display active tool.
Only Slint UI changes. No scan-engine or cache changes.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2: sys.exit("Usage: python apply-v26al-r4-toolbar.py czkawka")
base=Path(sys.argv[1])
main=base/"krokiet/ui/main_window.slint"
actions=base/"krokiet/ui/screens/action_buttons.slint"
about=base/"krokiet/ui/screens/about.slint"
popup=base/"krokiet/ui/popups/popup_search_method_r2.slint"
paths=(main,actions,about,popup)
if any(not p.is_file() for p in paths): sys.exit("R4_ABORT required file missing")
data={p:p.read_text(encoding="utf-8") for p in paths}
if any("V26AL_R4_ACTIVE_METHOD" in v for v in data.values()):sys.exit("R4_ABORT already applied")
def change(p,old,new,label):
    n=data[p].count(old)
    if n!=1:sys.exit(f"R4_ABORT {label} anchor count={n}, expected 1; no writes")
    data[p]=data[p].replace(old,new,1)
# Delete only the classic decorative white strip, not the functional actions row.
start='''        // Classic Krokiet toolbar: keeps all existing actions and popup callbacks.
        Rectangle {
            height: 26px;
            background: #e7eaf0;'''
end='''        action_buttons := ActionButtons {'''
if data[main].count(start)!=1 or data[main].count(end)!=1:sys.exit("R4_ABORT white header anchors missing")
a=data[main].index(start)
b=data[main].index(end,a)
header=data[main][a:b]
if 'Select files below, then use the actions toolbar' not in header or 'background: #e7eaf0;' not in header:
    sys.exit("R4_ABORT unexpected header contents")
data[main]=data[main][:a]+'''        // V26AL_R4_ACTIVE_METHOD: no decorative header; toolbar starts here.
'''+data[main][b:]
# Move Search Method out of the group following Scan.
menu='''    // One Search Method entry replaces the Krokiet left-hand tool menu.
    // It does not change hashing or scan state until the user selects a mode.
    if (!scanning && !processing): Button {
        height: parent.height;
        text: "Search Method";
        clicked => { root.show_search_method_popup(); }
    }
    if (!scanning && !processing): Button {
        height: parent.height;
        text: "Settings";
        clicked => { root.show_application_settings(); }
    }
    if (!scanning && !processing): Button {
        height: parent.height;
        text: "Help";
        clicked => { root.show_application_about(); }
    }

'''
change(actions,menu,"","remove old menu group")
scan='''    if (!scanning && !processing && lists_enabled): scan_button :=  Button {'''
active='''    // V26AL_R4_ACTIVE_METHOD: clearly identify what Scan will run.
    if (!scanning && !processing): Button {
        height: parent.height;
        text: "Search Method";
        clicked => { root.show_search_method_popup(); }
    }
    Text {
        vertical-alignment: center;
        color: #e2edf7;
        font-size: 12px;
        text: "Active: " + (
            GuiState.active_tab == ActiveTab.DuplicateFiles ? "Duplicate Files" :
            GuiState.active_tab == ActiveTab.SimilarImages ? "Similar Images" :
            GuiState.active_tab == ActiveTab.SimilarVideos ? "Similar Videos" :
            GuiState.active_tab == ActiveTab.SimilarMusic ? "Music Duplicates" :
            GuiState.active_tab == ActiveTab.EmptyFolders ? "Empty Folders" :
            GuiState.active_tab == ActiveTab.BigFiles ? "Big Files" :
            GuiState.active_tab == ActiveTab.EmptyFiles ? "Empty Files" :
            GuiState.active_tab == ActiveTab.TemporaryFiles ? "Temporary Files" :
            GuiState.active_tab == ActiveTab.InvalidSymlinks ? "Invalid Symlinks" :
            GuiState.active_tab == ActiveTab.BrokenFiles ? "Broken Files" :
            GuiState.active_tab == ActiveTab.BadExtensions ? "Bad Extensions" :
            GuiState.active_tab == ActiveTab.BadNames ? "Bad Names" :
            GuiState.active_tab == ActiveTab.ExifRemover ? "Exif Remover" :
            GuiState.active_tab == ActiveTab.VideoOptimizer ? "Video Optimizer" :
            "No scan selected"
        );
    }
'''
change(actions,scan,active+scan,"place active method before Scan")
stop='''    if (scanning || processing): stop_button := Button {'''
utilities='''    if (!scanning && !processing): Button {
        height: parent.height;
        text: "Settings";
        clicked => { root.show_application_settings(); }
    }
    if (!scanning && !processing): Button {
        height: parent.height;
        text: "Help";
        clicked => { root.show_application_about(); }
    }

'''
change(actions,stop,utilities+stop,"restore Settings Help after Scan")
change(main,'title: "Krokiet 12.0.2  |  Build v2.6AL-R3";',
    'title: "Krokiet 12.0.2  |  Build v2.6AL-R4";',"title")
change(about,'text: "Krokiet 12.0.2  |  Build v2.6AL-R3";',
    'text: "Krokiet 12.0.2  |  Build v2.6AL-R4";',"about version")
change(popup,'Krokiet 12.0.2   •   Build v2.6AL-R3   •   Scan engine unchanged',
    'Krokiet 12.0.2   •   Build v2.6AL-R4   •   Scan engine unchanged',"popup version")
for p,s in data.items():p.write_text(s,encoding="utf-8")
print("R4_OK white header removed; Search Method first; active scan visible; engine unchanged")
