#!/usr/bin/env python3
"""v2.6AV: per-group expandable Duplicate Files results, native model preserved."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26av-group-tree.py czkawka")
base=Path(sys.argv[1]); files={
 "table":base/"krokiet/ui/components/selectable_tree_view.slint",
 "lists":base/"krokiet/ui/screens/main_lists.slint",
 "window":base/"krokiet/ui/main_window.slint",
 "call":base/"krokiet/ui/globals/callabler.slint",
 "connect":base/"krokiet/src/connect_row_selection/mod.rs",
}
if any(not p.is_file() for p in files.values()):sys.exit("V26AV_ABORT missing source")
d={k:p.read_text(encoding="utf-8") for k,p in files.items()}
if any("V26AV_GROUP_TREE" in v for v in d.values()):sys.exit("V26AV_ABORT already applied")
def sub(key,a,b,label):
 n=d[key].count(a)
 if n!=1:sys.exit(f"V26AV_ABORT {label} expected 1 anchor, found {n}; no files changed")
 d[key]=d[key].replace(a,b,1)
sub("table",'''    in-out property <[length]> column_sizes:''','''    // V26AV_GROUP_TREE: display-only mask; full model indices are never changed.
    in property <bool> duplicate_group_tree: false;
    in-out property <[bool]> duplicate_group_visible: [];
    in-out property <[length]> column_sizes:''',"table properties")
sub("table",'''                height: item_height;
                background: r.header_row ? #384858''','''                visible: !root.duplicate_group_tree || root.duplicate_group_visible.length != root.values.length || root.duplicate_group_visible[idx];
                height: self.visible ? item_height : 0px;
                background: r.header_row ? #384858''',"row visibility")
sub("table",'''                    // Workaround for https://github.com/slint-ui/slint/issues/602''','''                    if root.duplicate_group_tree && r.header_row: Rectangle {
                        width: root.column_sizes[0] - 5px;
                        Text {
                            text: root.duplicate_group_visible.length == root.values.length && idx + 1 < root.values.length && !root.duplicate_group_visible[idx + 1] ? "▸" : "▾";
                            color: #ffffff;
                            font-size: 15px;
                            vertical-alignment: center;
                            horizontal-alignment: center;
                        }
                        TouchArea {
                            mouse-cursor: pointer;
                            clicked => { Callabler.toggle_duplicate_group(idx); }
                        }
                    }
                    // Workaround for https://github.com/slint-ui/slint/issues/602''',"group arrow")
sub("table",'''                    HorizontalLayout {
                        spacing: 5px;
                        for f[idx] in r.val_str:''','''                    HorizontalLayout {
                        spacing: 5px;
                        if root.duplicate_group_tree && r.header_row: Text {
                            text: "Duplicate group";
                            width: root.column_sizes[1];
                            color: #ffffff;
                            font-weight: 700;
                            font-size: FontSizes.normal;
                            vertical-alignment: center;
                        }
                        for f[idx] in r.val_str:''',"group title")
sub("table",'''                                Callabler.change_sort_column_mode(sort_column_mode, idx);''','''                                if (root.duplicate_group_tree) { root.duplicate_group_visible = []; }
                                Callabler.change_sort_column_mode(sort_column_mode, idx);''',"column sort reset")
sub("table",'''    public function scan_started() {
        sort_column_idx = -1;''','''    public function scan_started() {
        if (root.duplicate_group_tree) { root.duplicate_group_visible = []; }
        sort_column_idx = -1;''',"scan reset")
sub("table",'''    public function reset_selection() {
        start_shift_idx = -1;''','''    public function reset_selection() {
        if (root.duplicate_group_tree) { root.duplicate_group_visible = []; }
        start_shift_idx = -1;''',"selection reset")
sub("lists",'''    in-out property <[SingleMainListModel]> duplicate_files_model: [];''','''    in-out property <[SingleMainListModel]> duplicate_files_model: [];
    // V26AV_GROUP_TREE
    in-out property <[bool]> duplicate_group_visible: [];''',"list visibility property")
sub("lists",'''    duplicates := SelectableTableView {
        visible: GuiState.active_tab == ActiveTab.DuplicateFiles;''','''    duplicates := SelectableTableView {
        duplicate_group_tree: true;
        duplicate_group_visible <=> root.duplicate_group_visible;
        visible: GuiState.active_tab == ActiveTab.DuplicateFiles;''',"duplicate table binding")
sub("window",'''    in-out property <[SingleMainListModel]> duplicate_files_model: [];''','''    in-out property <[SingleMainListModel]> duplicate_files_model: [];
    // V26AV_GROUP_TREE: view state, separate from checkboxes, hashes and file actions.
    in-out property <[bool]> duplicate_group_visible: [];''',"window visibility property")
sub("window",'''                        duplicate_files_model <=> root.duplicate_files_model;''','''                        duplicate_files_model <=> root.duplicate_files_model;
                        duplicate_group_visible <=> root.duplicate_group_visible;''',"window binding")
sub("window",'''                Button {
                    text: "Sort...";''','''                Button {
                    text: "Collapse groups";
                    clicked => { Callabler.toggle_duplicate_group(-1); }
                }
                Button {
                    text: "Expand groups";
                    clicked => { Callabler.toggle_duplicate_group(-2); }
                }
                Button {
                    text: "Sort...";''',"results toolbar")
sub("window",'''                text: "26AU\\nKrokiet\\n12.0.2";''','''                text: "26AV\\nKrokiet\\n12.0.2";''',"version badge")
sub("call",'''    callback change_number_of_checked_items(int);''','''    // V26AV_GROUP_TREE
    callback toggle_duplicate_group(int);
    callback change_number_of_checked_items(int);''',"Slint callback")
sub("connect",'''pub(crate) mod checker;''','''// V26AV_GROUP_TREE
mod group_visibility;
pub(crate) mod checker;''',"Rust module")
sub("connect",'''    initialize_selection_struct();''','''    initialize_selection_struct();
    group_visibility::connect_duplicate_group_visibility(app);''',"Rust callback registration")
for k,p in files.items():p.write_text(d[k],encoding="utf-8")
rust=base/"krokiet/src/connect_row_selection/group_visibility.rs"
if rust.exists():sys.exit("V26AV_ABORT Rust group module already exists")
rust.write_text(r'''//! v2.6AV — independent visual grouping without filtering the scan result model.
//! A display mask preserves every original model row index and checked state.
use slint::{ComponentHandle, Model, ModelRc, VecModel};
use crate::{ActiveTab, Callabler, GuiState, MainWindow, SingleMainListModel};

/// -1 collapse all, -2 expand all, otherwise toggle the header at that row.
/// All non-header rows remain present in the underlying model.
fn apply_visibility(rows: &[SingleMainListModel], prior: &[bool], action: i32) -> Vec<bool> {
    let n = rows.len();
    let mut visible = if prior.len() == n { prior.to_vec() } else { vec![true; n] };
    let headers: Vec<usize> = rows.iter().enumerate()
        .filter_map(|(idx, r)| r.header_row.then_some(idx)).collect();
    if headers.is_empty() { return vec![true; n]; }
    if action >= 0 && !headers.contains(&(action as usize)) { return visible; }
    for (h_idx, &start) in headers.iter().enumerate() {
        let end = headers.get(h_idx + 1).copied().unwrap_or(n);
        // Header always visible; toggling only affects its own file rows.
        visible[start] = true;
        let show = match action {
            -1 => false,
            -2 => true,
            x if x >= 0 && start == x as usize => {
                if start + 1 < end { !visible[start + 1] } else { true }
            },
            _ => continue,
        };
        for idx in start + 1..end { visible[idx] = show; }
    }
    visible
}

pub(crate) fn connect_duplicate_group_visibility(app: &MainWindow) {
    let weak = app.as_weak();
    app.global::<Callabler>().on_toggle_duplicate_group(move |action| {
        let Some(app) = weak.upgrade() else { return };
        if app.get_scanning() || app.get_processing() ||
            app.global::<GuiState>().get_active_tab() != ActiveTab::DuplicateFiles {
            return;
        }
        let source = app.get_duplicate_files_model();
        let rows: Vec<SingleMainListModel> = source.iter().collect();
        let previous: Vec<bool> = app.get_duplicate_group_visible().iter().collect();
        let next = apply_visibility(&rows, &previous, action);
        app.set_duplicate_group_visible(ModelRc::new(VecModel::from(next)));
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    fn row(header: bool) -> SingleMainListModel {
        SingleMainListModel { header_row: header, ..Default::default() }
    }
    #[test]
    fn v26av_group_tree_independent_expand_and_collapse() {
        let rows = vec![row(true),row(false),row(false),row(true),row(false),row(true),row(false)];
        let collapsed = apply_visibility(&rows,&[],-1);
        assert_eq!(collapsed,vec![true,false,false,true,false,true,false]);
        let expanded_first = apply_visibility(&rows,&collapsed,0);
        assert_eq!(expanded_first,vec![true,true,true,true,false,true,false]);
        let expanded_third = apply_visibility(&rows,&expanded_first,5);
        assert_eq!(expanded_third,vec![true,true,true,true,false,true,true]);
        assert!(apply_visibility(&rows,&expanded_third,-2).into_iter().all(|b| b));
    }
    #[test]
    fn v26av_group_tree_does_not_change_model_or_toggle_nonheader() {
        let rows = vec![row(true),row(false),row(false),row(true),row(false)];
        let mask = apply_visibility(&rows,&[],-1);
        assert_eq!(apply_visibility(&rows,&mask,1),mask);
        assert_eq!(apply_visibility(&rows,&mask,99),mask);
        assert_eq!(apply_visibility(&rows,&[false],-2),vec![true;5]);
        assert_eq!(rows.len(),5);
    }
    #[test]
    fn v26av_group_tree_empty_no_header_and_header_only() {
        assert!(apply_visibility(&[],&[],-1).is_empty());
        assert_eq!(apply_visibility(&[row(false)],&[],-1),vec![true]);
        assert_eq!(apply_visibility(&[row(true)],&[],-1),vec![true]);
    }
}
''',encoding="utf-8")
print("V26AV_OK: independent group collapse/expand, original row indices intact, 3 Rust tests")
