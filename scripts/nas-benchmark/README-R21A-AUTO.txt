Krokiet Classic R21A automatic four-scan benchmark v2
=================================================

Requires the AL-R21A-NAS release from Windows build #287 (caf1ccd).
No new executable or Windows build is required.

Version 2 fixes the false stop after an automatic GUI exit. Replace
both previous helper files. The engine completion record and its
matching duplicate fingerprint are required for every scan. Timing
uses the engine consistently; the GUI time is recorded only if present.

1. Fully close Krokiet. Make sure W:\Incoming is still visible in
   normal (non-administrator) Windows Explorer.
2. Extract R21A-AutoBenchmark.cmd and R21A-AutoBenchmark.ps1 into the
   already-extracted R21A release folder, beside krokiet.exe.
3. Double-click R21A-AutoBenchmark.cmd normally, NOT as administrator.
4. Leave the computer and NAS alone while each Krokiet window opens,
   scans and closes automatically. Do not click result actions.
5. Upload R21A-Auto-summary.json from the newly created
   R21A-Auto-results-... folder when the runner finishes or stops.

Order: Reference, Fast, Fast, Reference. Existing completed manual
Fast/Reference fingerprints are checked if present in the normal logs.

The runner verifies the saved preset includes only W:\Incoming, uses
Content (BLAKE3), recursion, prehash, cache, automatic outdated-cache
cleaning and hard-link hiding. The active saved preset supplies all
other choices exactly as before. If the checks fail, correct and save
the preset in Krokiet, close it and try the helper again.

Each run receives a new isolated copy of the saved GUI configuration,
both legacy BLAKE3 caches, and the SQLite checkpoint database (if
present). The normal settings and cache are not changed. The runner
uses the existing CLI --tool duplicates --preset N --scan --exit.
It isolates logs under its local per-run folders and does not write
files to the NAS. It does not delete/move/link any result.

The summary includes run IDs, engine timing and stage breakdown, cache counters,
fingerprints, and mean/median statistics for the four additional runs.
The benchmark stops if a scan has errors, a fingerprint changes,
new hashes are required, the Fast path is not exercised, or automatic
launch/exit fails. If the runner stops with a remaining Krokiet window,
close that window manually; it will not start another scan.

Report files and cache snapshots are retained locally for inspection;
do not upload the cache snapshots or entire results folder.
