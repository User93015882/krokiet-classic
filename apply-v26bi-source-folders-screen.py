#!/usr/bin/env python3
"""v2.6BI / screen 1: AllDup-inspired native Source Folders workspace.
Only Slint UI files are modified; scanner and path callbacks remain unchanged.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26bi-source-folders-screen.py czkawka")
base=Path(sys.argv[1])
source=base/"krokiet/ui/screens/classic_source_workspace.slint"
main=base/"krokiet/ui/main_window.slint"
paths=base/"krokiet/ui/screens/included_paths.slint"
if not all(f.is_file() for f in [source,main,paths]):sys.exit("V26BI_ABORT missing Slint input")
old=source.read_text(encoding="utf8");m=main.read_text(encoding="utf8");inc=paths.read_text(encoding="utf8")
if "V26BI_SOURCE_FOLDERS" in old:sys.exit("V26BI_ABORT already applied")
for token in ["callback add_path(bool)","callback browse_path(bool)","callback show_results()","IncludedPaths","ExcludedPaths","Settings.recursive_search"]:
 if token not in old:sys.exit("V26BI_ABORT expected existing callback/model "+token)
new=r'''// V26BI_SOURCE_FOLDERS: first native AllDup-style workspace, backed by real
// Krokiet included/excluded path models and existing browse/type callbacks.
// Other comparison scopes are intentionally disabled until implemented.
import { CheckBox } from "std-widgets.slint";
import { IncludedPaths, ExcludedPaths } from "included_paths.slint";
import { Settings } from "../globals/settings.slint";

component SourceCommand inherits Rectangle {
    in property <string> label;
    callback activated();
    height: 28px;
    background: hit.has-hover ? #d7e7f5 : #e8edf4;
    border-color: #9caebf;
    border-width: 1px;
    hit := TouchArea {
        mouse-cursor: pointer;
        clicked => { root.activated(); }
    }
    Text {
        x: 6px;
        width: parent.width - 12px;
        text: root.label;
        color: #172c40;
        font-size: 12px;
        vertical-alignment: center;
        horizontal-alignment: center;
    }
}

export component ClassicSourceWorkspace inherits Rectangle {
    callback add_path(bool);
    callback browse_path(bool);
    callback show_results();
    in-out property <bool> show_excluded: false;

    background: #ffffff;
    border-color: #bcc7d3;
    border-width: 1px;

    VerticalLayout {
        padding: 10px;
        spacing: 8px;

        Text {
            text: "Which drives or folders should be scanned for duplicates?";
            font-size: 14px;
            font-weight: 700;
            color: #19232f;
            height: 23px;
        }

        // Source paths occupy virtually all the available height, like
        // AllDup's drive/folder tree. No extra sidebar or dark dashboard.
        Rectangle {
            vertical-stretch: 1;
            background: #ffffff;
            border-color: #b8b8b8;
            border-width: 1px;
            VerticalLayout {
                spacing: 0px;
                Rectangle {
                    height: 26px;
                    background: #eff3f8;
                    HorizontalLayout {
                        padding-left: 6px;
                        spacing: 4px;
                        Text {
                            text: "Drives / Folders";
                            color: #263342;
                            font-size: 12px;
                            vertical-alignment: center;
                            horizontal-stretch: 1;
                        }
                        Text {
                            text: "Ref";
                            color: #263342;
                            font-size: 12px;
                            width: 46px;
                            vertical-alignment: center;
                        }
                    }
                }
                Rectangle {
                    height: 35px;
                    background: #f6f8fa;
                    HorizontalLayout {
                        padding-left: 6px;
                        padding-right: 6px;
                        spacing: 5px;
                        SourceCommand {
                            width: 113px;
                            label: "Add folder...";
                            activated => { root.add_path(true); }
                        }
                        SourceCommand {
                            width: 125px;
                            label: "Browse folder...";
                            activated => { root.browse_path(true); }
                        }
                        SourceCommand {
                            width: 133px;
                            label: root.show_excluded ? "Hide exclusions" : "Excluded folders";
                            activated => { root.show_excluded = !root.show_excluded; }
                        }
                        Rectangle { horizontal-stretch: 1; }
                        SourceCommand {
                            width: 112px;
                            label: "Search results";
                            activated => { root.show_results(); }
                        }
                    }
                }
                included := IncludedPaths {
                    vertical-stretch: 1;
                    width: parent.width;
                }
                if root.show_excluded: Rectangle {
                    height: 190px;
                    background: #ffffff;
                    border-color: #b8b8b8;
                    border-width: 1px;
                    VerticalLayout {
                        spacing: 4px;
                        Rectangle {
                            height: 27px;
                            background: #eff3f8;
                            HorizontalLayout {
                                padding-left: 6px;
                                spacing: 6px;
                                Text {
                                    text: "Excluded source paths";
                                    color: #263342;
                                    font-size: 12px;
                                    vertical-alignment: center;
                                }
                                Rectangle { horizontal-stretch: 1; }
                                SourceCommand {
                                    width: 107px;
                                    label: "Add exclusion";
                                    activated => { root.add_path(false); }
                                }
                                SourceCommand {
                                    width: 94px;
                                    label: "Browse...";
                                    activated => { root.browse_path(false); }
                                }
                            }
                        }
                        excluded := ExcludedPaths {
                            vertical-stretch: 1;
                        }
                    }
                }
            }
        }

        Rectangle {
            height: 107px;
            background: #ffffff;
            border-color: #c4cbd3;
            border-width: 1px;
            VerticalLayout {
                padding: 7px;
                spacing: 4px;
                Text {
                    text: "Comparison method";
                    font-weight: 700;
                    font-size: 12px;
                    color: #202c38;
                    height: 18px;
                }
                Text {
                    text: "◉ Compare files from all source folders";
                    font-size: 12px;
                    color: #202c38;
                    height: 17px;
                }
                Text {
                    text: "○ Compare only files within the same source folder — pending backend support";
                    font-size: 12px;
                    color: #8a8f98;
                    height: 17px;
                }
                Text {
                    text: "○ Compare only files between different source folders — pending backend support";
                    font-size: 12px;
                    color: #8a8f98;
                    height: 17px;
                }
                Text {
                    text: "○ Compare only files within the same source and sub folder — pending backend support";
                    font-size: 12px;
                    color: #8a8f98;
                    height: 17px;
                }
            }
        }

        Rectangle {
            height: 70px;
            background: #ffffff;
            border-color: #c4cbd3;
            border-width: 1px;
            VerticalLayout {
                padding: 7px;
                spacing: 5px;
                Text {
                    text: "Options";
                    font-weight: 700;
                    font-size: 12px;
                    color: #202c38;
                    height: 18px;
                }
                CheckBox {
                    text: "Search subfolders (all source folders)";
                    checked <=> Settings.recursive_search;
                }
                Text {
                    text: "Other AllDup source options require dedicated backend support.";
                    font-size: 11px;
                    color: #646d78;
                }
            }
        }
    }
}
'''
stamp='text: "26BH\\nKrokiet\\n12.0.2";'
if m.count(stamp)!=1:sys.exit(f"V26BI_ABORT expected 26BH label, got {m.count(stamp)}")
m=m.replace(stamp,'text: "26BI\\nKrokiet\\n12.0.2";',1)
# Make folder model rows readable against the new light background.
rowbg='background: ColorPalette.get_listview_color(root.focused_row, touch_area.has-hover);'
if inc.count(rowbg)!=1:sys.exit("V26BI_ABORT path row background")
inc=inc.replace(rowbg,'background: root.focused_row ? #c9e3f8 : (touch_area.has-hover ? #e5f1fa : #ffffff);',1)
pathtext='''            text: root.path;
            vertical-alignment: center;'''
if inc.count(pathtext)!=1:sys.exit("V26BI_ABORT path foreground")
inc=inc.replace(pathtext,'''            text: root.path;
            color: #192b3b;
            vertical-alignment: center;''',1)
# Native included path list has its own header labels, styled light.
inc=inc.replace('''                text <=> Translations.ref_text;''','''                text <=> Translations.ref_text;
                color: #1c2d3d;''',1)
inc=inc.replace('''                text <=> Translations.path_text;''','''                text <=> Translations.path_text;
                color: #1c2d3d;''',2)
for cb in ["root.add_path(true);","root.add_path(false);","root.browse_path(true);","root.browse_path(false);","root.show_results();"]:
 if cb not in new:sys.exit("V26BI_ABORT missing callback "+cb)
source.write_text(new,encoding="utf8");main.write_text(m,encoding="utf8");paths.write_text(inc,encoding="utf8")
print("V26BI_OK: AllDup-style light Source Folders workspace, real path handlers and recursive setting, no scanner changes")
