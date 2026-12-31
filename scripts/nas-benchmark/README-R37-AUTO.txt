Krokiet Classic R37 - compact release and bounded verification retries
=====================================================================
Open W:\Incoming in normal Explorer first. Do NOT run as administrator.
Extract both ZIP layers to a local fixed disk. Keep the known-good build.
Close all Krokiet processes and retain the saved W:\Incoming duplicate
scan preset (BLAKE3, hide hardlinks and cache enabled).

Double-click R37-AutoTest.cmd ONCE. Do not interact with scan windows.
Upload R37-Auto-summary.json from the new R37-Auto-results directory.
If the suite stops, upload that summary anyway. Do not repeat scans manually.
Allow several hours depending on NAS load and disk speed.

The full R36 regression schedule is unchanged: 118 isolated safety
invocations, one warm-up, 188 measured scans (307 base invocations).
Up to two additional attempts per measured slot (5s/15s delay), at most
eight retries across the entire run. Only a completed, otherwise verified
scan with at most eight unusable identities and qualifying path-free
diagnostics can be retried. Access denied, missing files, malformed
evidence, changed membership, traversal failures, warm-up failures and
exhausted budgets stop the suite. Each retry uses a new process and
fresh isolated copies of the immutable warmed cache. Failed attempts
remain recorded and their local evidence is retained. A recovered scan
must pass every original verification gate. Only verified scans count.
If any retry was needed, timing recommendations are advisory; a retry-free
run is required before adopting a speed profile. No default changes.

The release contains only krokiet.exe and one shared core test executable,
the one-click runner and its required helpers, plus explicit diagnostic
launchers. Older source and CI regression tests remain in the repository.
Existing rolling scratch-cache cleanup, atomic reports and hardened
Defender verification are retained. Do not bypass a browser warning.
