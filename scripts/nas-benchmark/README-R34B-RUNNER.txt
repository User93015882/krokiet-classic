R34b - low-disk-space rolling cache runner (same R34 engine)
===========================================================
Requires the existing successfully built R34 Windows release.
Extract this runner overlay into the R34 release folder next to krokiet.exe
and R34-AutoTest.cmd. Allow the PowerShell scripts to be replaced.
The file-lock correction from R34a is included. No new executable.
Close Krokiet and any other runner, then double-click R34-AutoTest.cmd
normally (not elevated). Upload the NEW R34-Auto-summary.json afterward.
All 99 safety checks, the warm-up and 140 timed scans remain unchanged.

Each independent process receives a fresh copy of the same warmed cache.
AFTER a completed process has exited, all verification has passed and its
report has been saved, only known disposable BLAKE3/SQLite cache blobs
from that specific new owned local run are retired. All logs, config,
maintenance records, original production cache and warmed seed are kept.
Previous run folders and unrelated files are untouched.
Free space is checked before each measured scan; the minimum requirement
is two working cache copies plus one GiB reserve, not 140 snapshots.
No performance measurements or failed scan evidence are discarded.
