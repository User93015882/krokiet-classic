# AllDup-inspired Krokiet Classic UX specification

Reference: AllDup manual provided by the user in October 2026 (CHM and HTML help archive), plus:
- https://alldup.de/en/alldup/documentation/main-window.php
- https://alldup.de/en/alldup/documentation/search-result/menu-bar.php
- https://alldup.de/en/alldup/documentation/search-result/index.php
- https://alldup.de/en/alldup/documentation/search-options.php

## PRIORITY DECISION — 2026-12-02
P0: Match the AllDup frontend as closely as technically and legally practical,
both appearance AND end-to-end behaviour. AllDup's manual is the primary
interaction specification; existing Krokiet menus/sidebar are transitional
only, NOT the target design.

Priority order:
1. AllDup-style main-window navigation and complete source-folder management,
   including inclusion, exclusion, reference/protected folders and profiles.
2. AllDup-style search-method and search-option panels with working, persisted,
   validated settings mapped to currently supported Krokiet scan algorithms.
3. Full-featured hierarchical grouped results, filtering, sorting, previews,
   and selection rules, with group/file selection and checked state distinct.
4. Safe file operations with clear previews, confirmations, preservation rules,
   reference-folder protection, cancellation and undo where supported.
5. Advanced diagnostics and scanner enhancements only when necessary for
   correctness, safety or an agreed functional parity requirement.

Quality gates: compare real AllDup screens and manual section-by-section;
test Windows keyboard/menus, resized/high-DPI layouts, scan profiles, large
results lists and SMB paths; no dead buttons, misleading progress indicators
or silent unsupported options. Retain Krokiet's functional scan backend,
BLAKE3, SQLite resume/cache and v26AJ SMB hard-link optimisation. Avoid
copying AllDup proprietary artwork or distributing its code.

For each release, explain exactly which AllDup interactions are functional,
which are absent, and provide ONE verified build and executable to test.
Documentation-only priority decisions should NOT trigger Windows builds.

## Product direction
Traditional dense Windows desktop GUI. Krokiet branding, existing Slint toolkit,
BLAKE3 and SQLite checkpoint backend, opt-in NAS identity support and correctness
safeguards remain. Inspired by AllDup organisation, without copying its artwork.

## Main window layout target
- Menu bar: File, Search, Results, View, Tools, Options, Help.
- Two compact icon/text toolbars: Start/Stop, Results, Profile, Log, Options;
  then Source Folders, Search Method, Search Options, Database, Filters, Preview.
- Main workspace: searchable source-folder table with search/subfolder and protection
  settings; dedicated compact options panels; no large sidebar for tools.
- Status bar: source, scan state, files checked, duplicate groups, selected files,
  potential savings, last completed stage, elapsed time.
- No inert menu entries: add commands only after bindings, working behaviour and
  keyboard focus/shortcut handling are implemented.

## Live scan progress target
- Compact top stage/overall progress bars and true percent where available;
  indeterminate enumeration without fabricated ETA.
- Separate scan-wide totals (discovered files, elapsed, cache/checkpoint counts)
  from stage-local counters (items checked, rate, backend update age).
- Bounded time-stamped event log, easy to copy/export, search-report accessible
  on scan completion.
- Metric provenance explicit: item rates are NOT network MB/s; hardlink traversal
  items are NOT necessarily candidate duplicate files.
- A backend update gap must not be labelled as a hung scan.
- Maintain v26AJ 1,172 directory queries / 10,905 scoped candidate benchmark and
  target W:\Incoming scan duration near 60-80 seconds under comparable conditions.

## Verified AllDup selection and file manager reference — 2026-12-03
Source: user screenshots of AllDup 4.5.72 Search Result 'File content', Select
menu, expanded duplicate group and File Manager. These are observed behaviour
requirements, not claims that Krokiet implements them.

### Result tree and selection
- Expand/collapse duplicate group rows; group size, duplicate count and file
  sizes shown in aligned columns; individual file rows carry checkboxes.
- File focus/highlight must remain independent of checked/selected-for-action.
- Implement equivalent menu hierarchy: Search Result, Columns, Filter, Groups,
  Process Mode, Select, Deselect, Remove, File Protection, Toolbars, Options.
- Visible Select-menu operations include: Select all; highlight all; select
  within/outside a folder; duplicates within a selected folder; all except
  first/last/newest/oldest in each group; only first/last; all except
  smallest/largest; shortest/longest name or path; by name/path/size/date;
  by match percentage; greatest image resolution; without hard links;
  corrupted image/audio files; invert selection.
- Implement each rule only with its actual semantics and tie-breaking tests.
  Avoid misleading placeholder entries and avoid assuming unsupported modes.
- Observed test: 2,582 groups, 5,604 total duplicate files, 3,022 checked
  (5604 - 2582), compatible with retaining one unchecked file per group.
  This is selection-only evidence, not approval to process files.

### File Manager confirmation dialog
- Preserve an explicit second, reviewable stage between marking results and
  touching the filesystem.
- Dialog header states number and total size of selected files.
- Scope: all groups vs currently filtered groups; guard 'Do not process groups
  with all files selected'.
- Actions observed: Delete (secure delete optional), Recycle Bin, copy to
  folder, move to folder, rename files.
- Destination controls: backup folder, optional dated subfolder, preserve
  relative folder structure when appropriate.
- Additional options visible: shortcuts, hard links, remove processed files
  from results, remove singleton groups, error handling, optional empty-folder
  cleanup, optional action logging, post-operation behaviour.
- These are acceptance criteria to plan and validate individually, NOT
  authorisation to implement or enable destructive operations without robust
  filesystem tests, prompts and explicit consent.
- Protection must be enforced by the action executor; UI checks alone are
  insufficient. Group survival invariants, symlink/hard-link identity,
  network/NAS failures, retries and partial failures require fixtures.
- Refuse execution when zero files are selected, selection is stale, paths
  are protected, or processing would remove every copy in a protected group.
  This is an additional Krokiet safeguard; do not attribute it to AllDup.

## Search results target
- Full-width sortable multi-column tree/grid: grouped duplicates with expandable
  group rows; file row checkbox, filename, path, size, dates, hash, match information.
- Compact toolbar/menu: Search Result, Columns, Filter, Groups, Mode, Select,
  Deselect, Remove, File Protection, Toolbars, Options.
- Group selection and file selection separate from highlight/focus.
- File preview pane optionally visible, thumbnail support for images, metadata.
- File actions require confirmation, retain at least one file per group when
  automatic selection is used, honour protected paths, avoid unsafe hardlink
  changes, never operate on unsaved/ambiguous selection.

## Implementation phases
1. v2.6AL: rebalance compact live monitor layout (no change in scan worker).
2. Real menu/toolbars and source-folder configuration; preserve currently working controls.
3. Grouped result tree, filter/search, sort, selection rules and previews.
4. Safe file manager actions and automated regression tests on local fixtures;
   only then extend network/NAS testing and release hardening.

No claim of full AllDup feature parity until each command is implemented,
tested, and accessible. 