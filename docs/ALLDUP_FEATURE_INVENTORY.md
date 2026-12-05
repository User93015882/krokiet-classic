# AllDup visual and functional parity — implementation inventory

Reference: https://alldup.info/en/alldup/documentation/main-window.php ; https://alldup.info/en/alldup/documentation/search-result/menu-bar.php ; https://alldup.info/en/alldup/documentation/search-result/context-menu.php ; https://alldup.info/en/alldup/documentation/search-result/file-preview.php

Legend: PRESENT (user-tested), WIRED (callback exists but not user-tested), PARTIAL (some functionality), MISSING (must implement), UNVERIFIED (requires source or runtime check). These are NOT claims of AllDup compatibility.

| AllDup main window area | Current Krokiet | Next action |
|---|---|---|
| Start Search | PRESENT | Single always-visible Scan/Stop |
| Search Results / saved sessions | PARTIAL | Saved-result workflow |
| Profiles | PARTIAL | Expose and test saved configuration presets |
| Options | WIRED | Direct persistent ON/OFF switch and organized settings |
| Log | PRESENT | Collapse/error panel controls |
| Source Folder | PRESENT | Single workspace; remove legacy bottom tray |
| Search Method | PRESENT | Dedicated settings hierarchy |
| Search Options | PARTIAL | Consolidate options |
| Archive Files | UNVERIFIED | Audit backend before exposing |
| Database | PARTIAL | Surface actual SQLite/cache options, avoid false parity |
| File Filter / Folder Filter | PARTIAL | Expose already-supported filters and presets |
| File Preview configuration | PARTIAL | Direct File Preview toggle, then plugins only where implemented |
| File Preview result pane | PARTIAL | Position/resize and loading tests |

| AllDup results menu | Current Krokiet | Next action |
|---|---|---|
| Search Result / file operations | PARTIAL | One File menu and confirmation flow |
| Columns | PARTIAL | Visibility/width menu |
| Filter (group selected-state) | MISSING | True display-index filtering |
| Groups expand/collapse | MISSING | Indexed virtualised results tree, no zero-height hidden rows |
| Mode (all/expanded/highlighted/scoped) | MISSING | Scope-aware safe selection backend |
| Select | PARTIAL | Full known 21 modes plus except first; further rules TBD |
| Deselect | PARTIAL | Mirror supported criteria with correct semantics |
| Remove (from results, not disk) | PARTIAL | Separate removal vs deletion |
| File protection | MISSING | Protection enforced in every file operation |
| Toolbars | PARTIAL | Only one optional compact command row |
| Options / keyboard shortcuts | MISSING | Accessible shortcuts and text scaling |
| Context Menu: File / selected files / groups | PARTIAL | Distinct context and group menus; never unverified commands |
| File Manager | PARTIAL | Preview and group safety checks |
| Preview plugins (multimedia/text) | PARTIAL | Implement per type only when actual viewers work |

## Visual-acceptance specification
- Follow AllDup's Windows-desktop information architecture, proportions, typography, neutral/light surfaces, menus, toolbar placement, group tables, preview pane and dialogs.
- Avoid preserving the Krokiet left navigation and redundant action rows in final form.
- Use the project's own app identity; do not copy AllDup's brand identity or suggest affiliation.
- Preserve all scanner optimizations and stable result model; no destructive action before validated protection.
- Explicit ON/OFF visual state for persistent UI surfaces (Preview, Source Folders, Search Options, Log, filters); single-shot actions are not toggles.
- Screenshot comparison against the official manual and Windows interactive testing at 2,600+ groups are release gates.
- Any not-yet-supported AllDup feature is tracked as missing, not represented by a decorative menu control.
