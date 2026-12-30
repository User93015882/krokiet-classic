R34a - report/runner reliability correction (same R34 engine)
==============================================================
Requires the successfully built R34 Windows release. No new executable.
Close Krokiet and any old test runner. Extract this artifact ZIP into the
R34 release directory alongside krokiet.exe and R34-AutoTest.cmd. Allow the
three existing PowerShell files to be replaced. The new R34-LocalReport.ps1
must be in the same directory as those scripts. Do not replace other files.
Double-click R34-AutoTest.cmd normally (not elevated) and leave it to run.
Upload the newly generated R34-Auto-summary.json. Keep old reports for history.
The full 240 invocations remain unchanged. Diagnostics, acceptance thresholds
and NAS fixture safety checks remain unchanged. No production files are edited.
Atomic local JSON snapshots avoid truncating the last report; only known
transient local file locks are retried (Win32 32, 33 and 1224). Progress log
locks do not prevent cleanup. A persistent lock or actual test error still
fails closed, with error location added. No scan is automatically retried.
