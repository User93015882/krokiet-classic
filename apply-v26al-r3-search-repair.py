#!/usr/bin/env python3
"""v2.6AL-R3: repair scan chooser, return after selection, and declutter header.

Runs after R2. Changes Slint UI only; no engine, cache or scan logic edits.
"""
from pathlib import Path
import sys
if len(sys.argv) != 2:
    sys.exit("Usage: python apply-v26al-r3-search-repair.py czkawka")
base = Path(sys.argv[1])
main = base / "krokiet/ui/main_window.slint"
popup = base / "krokiet/ui/popups/popup_search_method_r2.slint"
about = base / "krokiet/ui/screens/about.slint"
paths = (main, popup, about)
if any(not p.is_file() for p in paths):
    sys.exit("V26AL_R3_ABORT required R2 UI file missing")
data = {p: p.read_text(encoding="utf-8") for p in paths}
if any("V26AL_R3_SEARCH_REPAIR" in s for s in data.values()):
    sys.exit("V26AL_R3_ABORT patch already applied")
def change(path, old, new, label):
    count = data[path].count(old)
    if count != 1:
        sys.exit(f"V26AL_R3_ABORT {label}: expected 1 anchor, got {count}; no files written")
    data[path] = data[path].replace(old, new, 1)

# The original ScrollView repeats all rows at one position: only the last
# ("Video Optimizer") is clickable. Slint ListView lays repeated rows out.
change(popup,
    'import { Button, CheckBox, ComboBox, ScrollView } from "std-widgets.slint";',
    'import { Button, CheckBox, ComboBox, ListView } from "std-widgets.slint"; // V26AL_R3_SEARCH_REPAIR',
    "list widget import")
change(popup,
    '''                            ScrollView {
                                vertical-stretch: 1;
                                for mode in GuiState.tools_model: Rectangle {''',
    '''                            ListView {
                                vertical-stretch: 1;
                                for mode in GuiState.tools_model: Rectangle {''',
    "stack tool rows with ListView")
change(popup,
    '''                                                root.changed_method();
                                            }
                                        }
                                    }
                                    Text {''',
    '''                                                root.changed_method();
                                            }
                                            // The selector is a command, not a navigation page.
                                            popup.close();
                                        }
                                    }
                                    Text {''',
    "close popup on mode selection")
# Keep title bar as single source of build identity. White strip is left
# available for the original right-hand hint.
change(main,
    '''                Text {
                    text: "Krokiet 12.0.2  |  Build v2.6AL-R2"; // V26AL_R1_BRANDING
                    font-size: 12px;
                    font-weight: 700;
                    color: #273e56;
                    vertical-alignment: center;
                }
''',
    '''                // V26AL_R3_SEARCH_REPAIR: no duplicated version/build on white toolbar.
''',
    "remove duplicated white toolbar version")
change(main,
    'title: "Krokiet 12.0.2  |  Build v2.6AL-R2";',
    'title: "Krokiet 12.0.2  |  Build v2.6AL-R3";',
    "native title version")
change(about,
    'text: "Krokiet 12.0.2  |  Build v2.6AL-R2";',
    'text: "Krokiet 12.0.2  |  Build v2.6AL-R3";',
    "about build label")
change(popup,
    'Krokiet 12.0.2   •   Build v2.6AL-R2   •   Scan engine unchanged',
    'Krokiet 12.0.2   •   Build v2.6AL-R3   •   Scan engine unchanged',
    "popup version")
for path, content in data.items():
    path.write_text(content, encoding="utf-8")
print("V26AL_R3_OK: ListView shows all 14 tools, selection auto-closes, white version removed")
