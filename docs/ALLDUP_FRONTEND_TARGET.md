# Krokiet Classic — AllDup frontend parity specification

Status: accepted target architecture, 2026-12-05. This document is a specification, not a claim that features are implemented.

Primary reference: https://alldup.info/en/alldup/documentation/search-result/menu-bar.php
Secondary references: https://alldup.info/en/alldup/documentation/search-result/context-menu.php and AllDup main-window manual.

## Architecture rules
1. Preserve working BLAKE3, SQLite checkpoint/resume, network traversal, hardlink filtering, Similar Images cache optimization and scan settings. Frontend migration must not change scanner semantics.
2. A command has exactly one implementation/handler, with optional discoverability shortcuts. Avoid separate, independently managed command copies and duplicate source-folder panels.
3. Replace Krokiet-themed buttons and horizontal menu-command strips with a conventional desktop menu bar and hierarchical drop-downs/submenus. For limited window widths, menus must remain visible and scrollable.
4. User-facing headings should follow the official AllDup functions, while not implying unimplemented capabilities.
5. Keep scan results as the authoritative backing model. Any grouped visible-row model uses explicit display-index -> original-row-index mapping; never simulate collapsing by hidden, zero-height virtualized rows (v2.6AV regression).
6. Distinguish file checkbox selection, highlighted rows, group expansion, filters and scope/mode. Display them separately in the status summary.
7. Potentially destructive actions require group-safety validation, read-only/protected-path logic, warning about selecting all copies of a group, and an explicit confirmation. Similar Images perceptual matches are not byte-identical duplicates; they must not inherit silent deletion rules for exact BLAKE3 matches.
8. Accessible contrast, fixed sizing/spacing, keyboard access, correct popup bounds, and interactive latency are acceptance criteria.

## Desired results window menu hierarchy (AllDup-aligned)
- Search Result / File: save, export, logs, close; use only supported actions.
- Columns: show/hide available columns, width management.
- Filter: groups with no/some/all checked files; separate filtering from selection.
- Groups: expand/collapse all and conditional expansion after indexed visible-row model lands.
- Mode: all, expanded, collapsed, highlighted, unhighlighted and group checkbox-state scopes; disabled until scoped selections are actually supported.
- Select:
  - All; invert; undo (only once implemented).
  - In each group: except first/last, newest/oldest, largest/smallest, path/name rules, image-resolution rules, according to actual implementation.
  - By folder/name/path/size/date/match; custom criteria.
- Deselect: All; by folder/name/path/size/date and related supported criteria.
- Remove / File Manager: preview/confirm and safely act on checked files; mark unimplemented options as absent, not active.
- File protection: explicit protected sources/rules with backend enforcement before exposure.
- Toolbars: show/hide compact high-value controls; don't duplicate a second toolbar.
- Options: accessibility, preview, fonts, thumbnails, keyboard shortcuts and supported settings.

## Source/search configuration
AllDup main-window organization is separate from results-only menu behavior:
Source folders; Search methods; Search options; File filters; Folder filters; Cache/database; Profiles; General options.
One source management workspace; one canonical settings handler per feature.

## Existing implementation to retain and expose
Rust SelectMode: SelectAll, UnselectAll, InvertSelection, InvertSelectionInGroup, SelectTheBiggestSize, SelectTheBiggestResolution, SelectTheSmallestSize, SelectTheSmallestResolution, SelectNewest, SelectOldest, SelectShortestPath, SelectLongestPath, SelectAllExceptBiggestSize, SelectAllExceptSmallestSize, SelectAllExceptBiggestResolution, SelectAllExceptSmallestResolution, SelectAllExceptNewest, SelectAllExceptOldest, SelectAllExceptLongestPath, SelectAllExceptShortestPath, SelectCustom.
v2.6AS adds select_all_except_first_in_group.
Capabilities and supported tabs must be checked before enabling any individual command.

## Incremental implementation / release gates
Gate A: inventory existing menus and callbacks; single declarative action registry; new top-level menu structure; no second ribbon.
Gate B: complete categorised selection submenus, ensure all working selection algorithms accessible, add source-specific selection only with matching backend code/tests.
Gate C: indexed visible-row virtualization and expand/collapse plus mode/filter; 2,577+ groups test and group-count invariant.
Gate D: protected originals, selection undo, preview summaries, validation of all-selected groups; destructive-action tests.
Gate E: polish: consistent menu/context behavior, keyboard controls, accessibility, no overlapping text, and stable Windows interactions.

Every build: run patch-anchor checks, Slint compilation, Rust selection regression tests, and verify menu open/close. Verify row count and scroll/perf on the user's ~2,637-group real workload before claiming runtime success. Keep last known-good build as a fallback.
