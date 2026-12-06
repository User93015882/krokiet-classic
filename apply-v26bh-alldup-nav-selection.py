#!/usr/bin/env python3
"""v2.6BH — position Help last, simplify About, add real AllDup file-position selection."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26bh-alldup-nav-selection.py czkawka")
base=Path(sys.argv[1])
paths={k:base/p for k,p in {
"main":"krokiet/ui/main_window.slint",
"about":"krokiet/ui/screens/about.slint",
"call":"krokiet/ui/globals/callabler.slint",
"select":"krokiet/src/connect_select/mod.rs",
}.items()}
if not all(x.is_file() for x in paths.values()):sys.exit("V26BH_ABORT missing sources")
d={k:p.read_text(encoding="utf-8") for k,p in paths.items()}
if any("V26BH_" in v for v in d.values()):sys.exit("V26BH_ABORT already patched")
def once(k,a,b,label):
 n=d[k].count(a)
 if n!=1:sys.exit(f"V26BH_ABORT {label}: expected 1, found {n}; no writes")
 d[k]=d[k].replace(a,b,1)
# Extract Help tab from left part of top menu, with brace pairing.
s=d["main"];center=s.find('text: "Help";')
if center<0:sys.exit("V26BH_ABORT Help tab label not found")
start=s.rfind('                Rectangle {',0,center)
if start<0:sys.exit("V26BH_ABORT Help tab start")
depth=0;end=-1
for i in range(s.index("{",start),len(s)):
 if s[i]=="{":depth+=1
 if s[i]=="}":
  depth-=1
  if depth==0:
   end=i+1;break
if end<0 or end-start>1400 or "v26an_touch_help" not in s[start:end]:
 sys.exit("V26BH_ABORT Help tab extraction ambiguous")
help_tab=s[start:end]
s=s[:start]+s[end:]
# Help is now the final control after the branded text, which is explicitly
# followed by the parent row's closure.
# v2.6BE retains DUPLICATE FINDER when that was the incoming brand.
# Require exactly one supported label, rather than accepting an arbitrary row.
brand_labels = ('text: "RESULTS WORKSPACE";', 'text: "DUPLICATE FINDER";')
brand_matches = [label for label in brand_labels if s.count(label) == 1]
if len(brand_matches) != 1 or sum(s.count(label) for label in brand_labels) != 1:
 sys.exit("V26BH_ABORT branded menu row absent or ambiguous")
i=s.index(brand_matches[0])
j=s.rfind('                Text {',0,i)
if j<0:sys.exit("V26BH_ABORT brand Text start")
depth=0;k=-1
for q in range(s.index("{",j),len(s)):
 if s[q]=="{":depth+=1
 if s[q]=="}":
  depth-=1
  if depth==0:
   k=q+1;break
if k<0 or k-j>500:sys.exit("V26BH_ABORT brand Text end")
s=s[:k]+'\n                // V26BH_HELP_LAST: standard Windows Help at the extreme right.\n'+help_tab+s[k:]
if s.count('text: "Help";')!=1:sys.exit("V26BH_ABORT Help duplicate")
d["main"]=s
# Remove enormous Krokiet mascot from Help/About; preserve attribution and
# diagnostics, including build/runtime feature information.
logo='''    img := Image {
        source: @image-url("../../icons/krokiet_logo_flag_name_vertical.png"); // TODO simplify svg, to be able to use here svg version with text
        image-fit: ImageFit.contain;
    }

'''
once("about",logo,'''    // V26BH_ABOUT_COMPACT: no oversized logo; information is text-first.
    Text {
        text: "ABOUT — KROKIET CLASSIC";
        font-size: FontSizes.header;
        horizontal-alignment: center;
        color: #d9e7f5;
    }

''',"oversized About mascot")
once("about","font-size: max(min(img.width / 20, FontSizes.header), FontSizes.small);",
     "font-size: FontSizes.normal;","version no logo width")
# Genuine group-position selection rules, checked-state only.
once("call","    callback select_all_except_first_in_group();",
'''    callback select_all_except_first_in_group();
    // V26BH_GROUP_POSITION: 0 except-last, 1 only-first, 2 only-last
    callback select_group_file_position(int);''',"selection callback")
needle='''    app.global::<Callabler>().on_validate_regex(|regex_str| {'''
handler='''    // V26BH_GROUP_POSITION: new AllDup file-position selection rules.
    let weak_position = app.as_weak();
    app.global::<Callabler>().on_select_group_file_position(move |mode| {
        let Some(app) = weak_position.upgrade() else { return };
        if app.get_scanning() || app.get_processing() { return; }
        let tab = app.global::<GuiState>().get_active_tab();
        if tab != ActiveTab::DuplicateFiles { return; }
        let current = tab.get_tool_model(&app);
        let (new_checks, removed_checks, output) = select_group_file_position(&current, mode);
        tab.set_tool_model(&app, output);
        change_number_of_enabled_items(&app, tab, new_checks as i64 - removed_checks as i64);
    });

'''
once("select",needle,handler+needle,"callback hookup")
anchor='''fn select_all_except_first_in_group(model: &ModelRc<SingleMainListModel>) -> SelectionResult {'''
fn='''// V26BH_GROUP_POSITION: group file-order selection.
// 0: all except last; 1: only first; 2: only last.
// Original model indices remain unchanged, including group headers.
fn select_group_file_position(model: &ModelRc<SingleMainListModel>, mode: i32) -> SelectionResult {
    let mut rows: Vec<SingleMainListModel> = model.iter().collect();
    let mut chosen = vec![false; rows.len()];
    let headers: Vec<usize> = rows.iter().enumerate()
        .filter_map(|(idx, row)| row.header_row.then_some(idx)).collect();
    for (group, &header) in headers.iter().enumerate() {
        let end = headers.get(group + 1).copied().unwrap_or(rows.len());
        if header + 1 >= end { continue; }
        let first = header + 1;
        let last = end - 1;
        match mode {
            0 => {
                for idx in first..last { chosen[idx] = true; }
            }
            1 => chosen[first] = true,
            2 => chosen[last] = true,
            _ => (),
        }
    }
    let mut added = 0u64;
    let mut removed = 0u64;
    for (idx, row) in rows.iter_mut().enumerate() {
        let target = !row.header_row && chosen[idx];
        if target && !row.checked { added += 1; }
        if !target && row.checked { removed += 1; }
        row.checked = target;
    }
    (added, removed, ModelRc::new(VecModel::from(rows)))
}

'''
once("select",anchor,fn+anchor,"group selector function")
test_anchor='''mod tests {
    use slint::{ModelRc, SharedString, VecModel};'''
tests='''
    #[test]
    fn v26bh_select_position_groups_and_singletons() {
        let mut rows = get_model_vec(9);
        for r in &mut rows { r.checked = false; r.header_row = false; }
        for i in [0usize, 4, 7] { rows[i].header_row = true; }
        // header 0 + 3 files; header 4 + 2 files; header 7 + 1 file
        let model = create_model_from_model_vec(&rows);
        let (add, remove, last_excluded) = select_group_file_position(&model, 0);
        assert_eq!((add,remove),(3,0));
        assert_eq!(last_excluded.iter().map(|r| r.checked).collect::<Vec<_>>(),
            vec![false,true,true,false,false,true,false,false,false]);
        let (add, remove, first_only) = select_group_file_position(&last_excluded, 1);
        assert_eq!((add,remove),(1,1));
        assert_eq!(first_only.iter().map(|r| r.checked).collect::<Vec<_>>(),
            vec![false,true,false,false,false,true,false,false,true]);
        let (_,_,last_only) = select_group_file_position(&first_only, 2);
        assert_eq!(last_only.iter().map(|r| r.checked).collect::<Vec<_>>(),
            vec![false,false,false,true,false,false,true,false,true]);
        assert_eq!(last_only.row_count(),model.row_count());
    }
    #[test]
    fn v26bh_select_position_empty_and_unheaded() {
        let empty = create_model_from_model_vec(&Vec::<SingleMainListModel>::new());
        assert_eq!(select_group_file_position(&empty,0).2.row_count(),0);
        let mut rows = get_model_vec(2);
        rows[0].checked = true;
        let (_,removed,after) = select_group_file_position(&create_model_from_model_vec(&rows),1);
        assert_eq!(removed,1);
        assert!(after.iter().all(|row| !row.checked));
    }
'''
once("select",test_anchor,test_anchor+tests,"unit tests")
# Display actual new rules, not decorative entries; top Select menu.
selection_anchor='''                if root.classic_menu == 5: ClassicAccessibleMenuButton {
                    text: "All selection criteria...";'''
menu='''                // V26BH_GROUP_POSITION: genuinely implemented checked-state actions.
                if root.classic_menu == 5: ClassicAccessibleMenuButton {
                    text: "Except last in each group";
                    available: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_group_file_position(0); root.classic_menu = 0; }
                }
                if root.classic_menu == 5: ClassicAccessibleMenuButton {
                    text: "Only first in each group";
                    available: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_group_file_position(1); root.classic_menu = 0; }
                }
                if root.classic_menu == 5: ClassicAccessibleMenuButton {
                    text: "Only last in each group";
                    available: !root.scanning && !root.processing && GuiState.active_tab == ActiveTab.DuplicateFiles && root.duplicate_files_model.length > 0;
                    clicked => { Callabler.select_group_file_position(2); root.classic_menu = 0; }
                }
'''
once("main",selection_anchor,menu+selection_anchor,"working selection menu entries")
once("main",'text: "26BG\\nKrokiet\\n12.0.2";','text: "26BH\\nKrokiet\\n12.0.2";',"version marker")
for name,p in paths.items():p.write_text(d[name],encoding="utf-8")
print("V26BH_OK Help rightmost, compact About, group position selection rules plus Rust regression tests")
