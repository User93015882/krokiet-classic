#!/usr/bin/env python3
"""v2.6AS — AllDup-style group-aware results selection.

Adds a real 'select all except first in each duplicate group' command and
exposes existing 'except newest' / 'except oldest' operations in the
results toolbar. Tests do not touch the filesystem.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26as-selection.py czkawka")
root=Path(sys.argv[1])
paths={
 "main": root/"krokiet/ui/main_window.slint",
 "callbacks": root/"krokiet/ui/globals/callabler.slint",
 "selector": root/"krokiet/src/connect_select/mod.rs",
}
if any(not p.is_file() for p in paths.values()):sys.exit("V26AS_ABORT source file missing")
data={k:p.read_text(encoding="utf-8") for k,p in paths.items()}
if any("V26AS_GROUP_SELECTION" in s for s in data.values()):sys.exit("V26AS_ABORT already applied")
def change(k,old,new,label):
    s=data[k]
    n=s.count(old)
    if n!=1:sys.exit(f"V26AS_ABORT {label}: expected 1, found {n}; unchanged")
    data[k]=s.replace(old,new,1)

change("callbacks",
       '    callback change_number_of_checked_items(int);',
       '''    callback change_number_of_checked_items(int);
    // V26AS_GROUP_SELECTION: checked state only, never a file operation.
    callback select_all_except_first_in_group();''',
       "callback declaration")
change("selector",
       '''    app.global::<Callabler>().on_validate_regex(|regex_str| {''',
       '''    // V26AS_GROUP_SELECTION: use the same persistent result model and
    // checked-file counters as the native selection rules.
    let weak = app.as_weak();
    app.global::<Callabler>().on_select_all_except_first_in_group(move || {
        let app = weak.upgrade().expect("Failed to upgrade app");
        if app.get_scanning() || app.get_processing() {
            return;
        }
        let tab = app.global::<GuiState>().get_active_tab();
        if tab != ActiveTab::DuplicateFiles {
            return;
        }
        let current = tab.get_tool_model(&app);
        let (new_checks, removed_checks, result) = select_all_except_first_in_group(&current);
        tab.set_tool_model(&app, result);
        change_number_of_enabled_items(&app, tab, new_checks as i64 - removed_checks as i64);
    });

    app.global::<Callabler>().on_validate_regex(|regex_str| {''',
       "callback handler")
# Selection is based on the underlying displayed group order.
# Never select a group with only one file, and never select header rows.
# Reset existing checks deterministically, computing accurate deltas.
fn=r'''// Select all duplicates except the first file in each group.
// Only files following an actual group header are considered. This is
// independent of highlighted rows. No filesystem action occurs here.
fn select_all_except_first_in_group(model: &ModelRc<SingleMainListModel>) -> SelectionResult {
    let mut rows: Vec<SingleMainListModel> = model.iter().collect();
    let mut new_checks = 0u64;
    let mut removed_checks = 0u64;
    let mut group_seen = false;
    let mut first_in_group = false;
    for row in &mut rows {
        if row.header_row {
            group_seen = true;
            first_in_group = true;
            // Group headers must never be checked.
            if row.checked { removed_checks += 1; }
            row.checked = false;
            continue;
        }
        let desired = group_seen && !first_in_group;
        if row.checked != desired {
            if desired { new_checks += 1; } else { removed_checks += 1; }
        }
        row.checked = desired;
        if group_seen { first_in_group = false; }
    }
    (new_checks, removed_checks, ModelRc::new(VecModel::from(rows)))
}

'''
anchor='fn select_all(model: &ModelRc<SingleMainListModel>) -> SelectionResult {'
change("selector",anchor,fn+anchor,"selection implementation")
tests=r'''
    // V26AS_GROUP_SELECTION: all checks are model-only and deterministic.
    #[test]
    fn v26as_select_all_except_first_multiple_groups_and_singleton() {
        let mut rows = get_model_vec(9);
        for r in &mut rows { r.header_row = false; r.checked = false; }
        for idx in [0usize, 3, 6] { rows[idx].header_row = true; }
        // Group sizes: 2, 2, 2. Last group will be changed to singleton below.
        rows.remove(8);
        rows.remove(5); // groups: [header, file, file], [header,file], [header,file]
        let source = create_model_from_model_vec(&rows);
        let (added, removed, updated) = select_all_except_first_in_group(&source);
        assert_eq!((added,removed), (1,0));
        let checks: Vec<bool> = updated.iter().map(|r| r.checked).collect();
        assert_eq!(checks, vec![false,false,true,false,false,false,false]);
    }

    #[test]
    fn v26as_select_all_except_first_reconciles_previous_checks() {
        let mut rows = get_model_vec(6);
        for r in &mut rows { r.header_row = false; r.checked = false; }
        rows[0].header_row = true;
        rows[3].header_row = true;
        rows[1].checked = true; // must be cleared (first in group)
        rows[2].checked = true; // preserved
        rows[4].checked = false; // first in group
        rows[5].checked = true; // preserved
        let (added, removed, result) = select_all_except_first_in_group(&create_model_from_model_vec(&rows));
        assert_eq!((added,removed), (0,1));
        assert_eq!(result.iter().map(|r| r.checked).collect::<Vec<_>>(),
            vec![false,false,true,false,false,true]);
    }

    #[test]
    fn v26as_select_all_except_first_empty_and_without_headers() {
        let empty = create_model_from_model_vec(&Vec::<SingleMainListModel>::new());
        let (added,removed,out) = select_all_except_first_in_group(&empty);
        assert_eq!((added,removed,out.row_count()),(0,0,0));
        let mut rows = get_model_vec(2);
        rows[0].checked = true;
        let (added,removed,out) = select_all_except_first_in_group(&create_model_from_model_vec(&rows));
        assert_eq!((added,removed),(0,1));
        assert!(out.iter().all(|r| !r.checked));
    }
'''
# Tests injected immediately inside existing test module; do not edit scanner code.
change("selector",
       '''mod tests {
    use slint::{ModelRc, SharedString, VecModel};''',
       '''mod tests {
    use slint::{ModelRc, SharedString, VecModel};'''+tests,
       "unit test module")
# In v26AR toolbar insert compact quick actions before the existing select popup.
ui_anchor='''                Button {
                    text: "Selection rules...";
                    clicked => {'''
ui_insert='''                Button {
                    text: "Except first";
                    clicked => { Callabler.select_all_except_first_in_group(); }
                }
                Button {
                    text: "Except newest";
                    clicked => { Callabler.select_items(SelectMode.SelectAllExceptNewest); }
                }
                Button {
                    text: "Except oldest";
                    clicked => { Callabler.select_items(SelectMode.SelectAllExceptOldest); }
                }
'''
change("main",ui_anchor,ui_insert+ui_anchor,"quick selection controls")
change("main",
       '''                text: "26AR\\nKrokiet\\n12.0.2";''',
       '''                text: "26AS\\nKrokiet\\n12.0.2";''',
       "build identifier")
# Preserve existing frontend toolbar and full selection popup; no destructive actions.
for k,p in paths.items():p.write_text(data[k],encoding="utf-8")
print("V26AS_OK: except-first group selection and 3 working AllDup-style quick actions, with unit tests")
