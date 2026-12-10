#!/usr/bin/env python3
"""R8: practical Similar Images Fast, Balanced and Deep presets.
Existing image-comparison engine remains unchanged. Deep is an enhanced
single-pass configuration, not multi-algorithm or crop-resistant verification.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r8-image-presets.py czkawka")
base=Path(sys.argv[1])
popup=base/"krokiet/ui/popups/popup_search_method_r2.slint"
main=base/"krokiet/ui/main_window.slint"
about=base/"krokiet/ui/screens/about.slint"
files=(popup,main,about)
if any(not p.is_file() for p in files):sys.exit("R8_ABORT missing UI file")
data={p:p.read_text(encoding="utf-8") for p in files}
if any("V26AL_R8_IMAGE_PRESETS" in s for s in data.values()):sys.exit("R8_ABORT already applied")
def one(p,old,new,label):
    n=data[p].count(old)
    if n!=1:sys.exit(f"R8_ABORT {label}: expected 1 anchor, got {n}; no files changed")
    data[p]=data[p].replace(old,new,1)

# Keep the actual native ToolSettings controls directly under the preset
# buttons. The buttons update the same persistent settings consumed by Rust.
anchor='''                            Rectangle {
                                background: #262c33;
                                border-width: 1px;
                                border-color: #414c59;
                                vertical-stretch: 1;
'''
new='''                            // V26AL_R8_IMAGE_PRESETS: preset buttons use native settings.
                            if GuiState.active_tab == ActiveTab.SimilarImages: VerticalLayout {
                                spacing: 6px;
                                Text {
                                    text: "Similarity preset (applies on next scan)";
                                    color: #e2edf7;
                                    font-weight: 700;
                                    font-size: 12px;
                                }
                                HorizontalLayout {
                                    spacing: 6px;
                                    Button {
                                        text: "Fast";
                                        clicked => {
                                            Settings.similar_images_sub_hash_alg_index = 1;
                                            Settings.similar_images_sub_hash_alg_value = "Gradient";
                                            Settings.similar_images_sub_hash_size_index = 1;
                                            Settings.similar_images_sub_hash_size_value = "16";
                                            Settings.similar_images_sub_geometric_invariance_index = 0;
                                            Settings.similar_images_sub_geometric_invariance_value = "Off";
                                            Settings.similar_images_sub_current_similarity = 12;
                                        }
                                    }
                                    Button {
                                        text: "Balanced";
                                        clicked => {
                                            Settings.similar_images_sub_hash_alg_index = 2;
                                            Settings.similar_images_sub_hash_alg_value = "BlockHash";
                                            Settings.similar_images_sub_hash_size_index = 1;
                                            Settings.similar_images_sub_hash_size_value = "16";
                                            Settings.similar_images_sub_geometric_invariance_index = 0;
                                            Settings.similar_images_sub_geometric_invariance_value = "Off";
                                            Settings.similar_images_sub_current_similarity = 16;
                                        }
                                    }
                                    Button {
                                        text: "Deep";
                                        clicked => {
                                            Settings.similar_images_sub_hash_alg_index = 4;
                                            Settings.similar_images_sub_hash_alg_value = "DoubleGradient";
                                            Settings.similar_images_sub_hash_size_index = 2;
                                            Settings.similar_images_sub_hash_size_value = "32";
                                            Settings.similar_images_sub_geometric_invariance_index = 2;
                                            Settings.similar_images_sub_geometric_invariance_value = "Mirror + Flip + Rotate 90";
                                            Settings.similar_images_sub_current_similarity = 24;
                                        }
                                    }
                                }
                                Text {
                                    text: "Active configuration: " + Settings.similar_images_sub_hash_alg_value
                                        + " / " + Settings.similar_images_sub_hash_size_value
                                        + " / difference " + round(Settings.similar_images_sub_current_similarity);
                                    color: #b8d0e2;
                                    font-size: 11px;
                                }
                                Text {
                                    text: "Deep includes rotation/flip matching. Crop-resistant and multi-hash comparison are not yet implemented.";
                                    color: #aebcca;
                                    font-size: 11px;
                                    wrap: word-wrap;
                                }
                            }
                            Rectangle {
                                background: #262c33;
                                border-width: 1px;
                                border-color: #414c59;
                                vertical-stretch: 1;
'''
one(popup,anchor,new,"image preset pane")
one(main,'title: "Krokiet 12.0.2  |  Build v2.6AL-R7";',
    'title: "Krokiet 12.0.2  |  Build v2.6AL-R8";',"title")
one(about,'text: "Krokiet 12.0.2  |  Build v2.6AL-R7";',
    'text: "Krokiet 12.0.2  |  Build v2.6AL-R8";',"about")
one(popup,'Krokiet 12.0.2   •   Build v2.6AL-R7   •   Scan engine unchanged',
    'Krokiet 12.0.2   •   Build v2.6AL-R8   •   Scan engine unchanged',"popup")
for p,s in data.items():p.write_text(s,encoding="utf-8")
print("R8_OK: Fast=Gradient16, Balanced=BlockHash16, Deep=DoubleGradient32+rotation/flip; hashes BLAKE3 untouched")
