# AllDup-inspired Krokiet Classic UX specification

Reference: AllDup manual provided by the user in October 2026 (CHM and HTML help archive), plus:
- https://alldup.de/en/alldup/documentation/main-window.php
- https://alldup.de/en/alldup/documentation/search-result/menu-bar.php
- https://alldup.de/en/alldup/documentation/search-result/index.php
- https://alldup.de/en/alldup/documentation/search-options.php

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