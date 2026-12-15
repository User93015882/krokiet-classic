#!/usr/bin/env python3
"""R7: opt-in toggle for automatic image previews in duplicate results."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r7-preview-toggle.py czkawka")
base=Path(sys.argv[1])
main=base/"krokiet/ui/main_window.slint"
state=base/"krokiet/ui/globals/gui_state.slint"
actions=base/"krokiet/ui/screens/action_buttons.slint"
table=base/"krokiet/ui/components/selectable_tree_view.slint"
about=base/"krokiet/ui/screens/about.slint"
popup=base/"krokiet/ui/popups/popup_search_method_r2.slint"
paths=(main,state,actions,table,about,popup)
if any(not p.is_file() for p in paths):sys.exit("R7_ABORT missing UI source")
source={p:p.read_text(encoding="utf-8") for p in paths}
if any("V26AL_R7_PREVIEW_TOGGLE" in s for s in source.values()):sys.exit("R7_ABORT already applied")
def once(p,old,new,name):
    n=source[p].count(old)
    if n!=1:sys.exit(f"R7_ABORT {name} expected once, found {n}; no files changed")
    source[p]=source[p].replace(old,new,1)
once(state,'    in-out property <bool> preview_visible;',
'''    // V26AL_R7_PREVIEW_TOGGLE: default on to preserve prior behaviour.
    in-out property <bool> automatic_image_preview: true;
    in-out property <bool> preview_visible;''',"global toggle state")
once(actions,'import { Button } from "std-widgets.slint";',
'''import { Button, CheckBox } from "std-widgets.slint"; // V26AL_R7_PREVIEW_TOGGLE''',"checkbox import")
# A visible persistent control; only show it while Duplicate Files is the active tool.
# Turning it off immediately collapses the preview. Switching it back on
# re-enables automatic preview on the next file selection.
once(actions,'''    select_button := Button {''',
'''    if lists_enabled && active_tab == ActiveTab.DuplicateFiles: CheckBox {
        text: "Auto preview images";
        checked <=> GuiState.automatic_image_preview;
        toggled => {
            if (!self.checked) {
                GuiState.preview_visible = false;
            }
        }
    }

    select_button := Button {''',"toolbar preview checkbox")
once(table,'import { Callabler } from "../globals/callabler.slint";',
'''import { Callabler } from "../globals/callabler.slint";
import { GuiState } from "../globals/gui_state.slint";''',"import preview state into results component")
once(table,'''    function showPreview(idx: int) {
        if (root.previewImageIdx != -1) {''',
'''    function showPreview(idx: int) {
        // No automatic decoding/network reads when the user disables preview.
        if (!GuiState.automatic_image_preview) {
            GuiState.preview_visible = false;
            return;
        }
        if (root.previewImageIdx != -1) {''',"prevent background preview loading")
# Guard the right pane in case a previous preview image was visible.
# The preview flag is set false when disabled; the scan results panel responds
# to its existing visibility binding, without replacing a modified layout anchor.
once(main,'title: "Krokiet 12.0.2  |  Build v2.6AL-R6";',
    'title: "Krokiet 12.0.2  |  Build v2.6AL-R7";',"window version")
once(about,'text: "Krokiet 12.0.2  |  Build v2.6AL-R6";',
    'text: "Krokiet 12.0.2  |  Build v2.6AL-R7";',"about version")
once(popup,'Krokiet 12.0.2   •   Build v2.6AL-R6   •   Scan engine unchanged',
    'Krokiet 12.0.2   •   Build v2.6AL-R7   •   Scan engine unchanged',"popup version")
for path,data in source.items():path.write_text(data,encoding="utf-8")
print("R7_OK: Auto preview images toggle wired to result selection, preview hiding and loading guard")
