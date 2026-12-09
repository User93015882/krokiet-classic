#!/usr/bin/env python3
"""v2.6AL-R1: remove in-app logos and show version/build in existing toolbar.
Apply only after v2.6AL; scanning and caching backends remain unchanged.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r1-branding.py <czkawka checkout>")
base=Path(sys.argv[1])
main=base/"krokiet/ui/main_window.slint"
about=base/"krokiet/ui/screens/about.slint"
side=base/"krokiet/ui/screens/left_side_panel.slint"
if not all(p.is_file() for p in [main,about,side]):sys.exit("V26AL_R1_ABORT: required UI file not found")
changes={p:p.read_text(encoding="utf-8") for p in [main,about,side]}
if any("V26AL_R1_BRANDING" in v for v in changes.values()):sys.exit("V26AL_R1_ABORT: patch already applied")
def replace1(file,old,new,label):
    n=changes[file].count(old)
    if n!=1:sys.exit(f"V26AL_R1_ABORT: {label} found {n} times; unchanged")
    changes[file]=changes[file].replace(old,new,1)
replace1(main,'text: "KROKIET  /  DUPLICATE FILE SEARCH";',
         'text: "Krokiet 12.0.2  |  Build v2.6AL-R1"; // V26AL_R1_BRANDING',
         "top-left toolbar identity")
replace1(main,'title <=> Translations.main_window_title_text;',
         'title: "Krokiet 12.0.2  |  Build v2.6AL-R1";',
         "native Windows title")
old_side='''        Rectangle {
            visible: GuiState.active_tab != ActiveTab.About;
            height: 80px;
            Image {
                width: parent.height;
                source: @image-url("../../icons/krokiet_logo_flag.svg");
                image-fit: ImageFit.contain;
            }

            touch_area := TouchArea {
                clicked => {
                    GuiState.active_tab = ActiveTab.About;
                    Callabler.tab_changed();
                    root.changed_active_tab();
                    GuiState.bottom_panel_visibility = BottomPanelVisibility.NotVisible;
                }
            }
        }
'''
new_side='''        // V26AL_R1_BRANDING: text-only About control; no Krokiet mascot.
        Rectangle {
            visible: GuiState.active_tab != ActiveTab.About;
            height: 32px;
            background: about_hit.has-hover ? #3b576d : #263d50;
            about_hit := TouchArea {
                mouse-cursor: pointer;
                clicked => {
                    GuiState.active_tab = ActiveTab.About;
                    Callabler.tab_changed();
                    root.changed_active_tab();
                    GuiState.bottom_panel_visibility = BottomPanelVisibility.NotVisible;
                }
            }
            Text {
                text: "Help / About";
                color: #ffffff;
                font-size: 12px;
                font-weight: 600;
                horizontal-alignment: center;
                vertical-alignment: center;
            }
        }
'''
replace1(side,old_side,new_side,"sidebar logo")
old_about='''    img := Image {
        source: @image-url("../../icons/krokiet_logo_flag_name_vertical.png"); // TODO simplify svg, to be able to use here svg version with text
        image-fit: ImageFit.contain;
    }

    Text {
        text: "12.0.2";
        horizontal-alignment: center;
        font-size: max(min(img.width / 20, FontSizes.header), FontSizes.small);
    }
'''
new_about='''    // V26AL_R1_BRANDING: attribution and diagnostics retained; no mascot.
    Text {
        text: "Krokiet 12.0.2  |  Build v2.6AL-R1";
        horizontal-alignment: center;
        font-size: FontSizes.header;
        font-weight: 700;
    }
'''
replace1(about,old_about,new_about,"About logo")
for p,s in changes.items():
    if "krokiet_logo_flag" in s:sys.exit(f"V26AL_R1_ABORT: branding image remains in {p.name}")
for p,s in changes.items():p.write_text(s,encoding="utf-8")
print("V26AL_R1_OK logos removed; About navigation retained; versions labelled; scanner untouched")
