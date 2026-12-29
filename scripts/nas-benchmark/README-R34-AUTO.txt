Krokiet Classic R34 - fresh SMB hardlink query efficiency candidate
=================================================================
Open W:\Incoming in normal Explorer first. Do NOT run as administrator.
Extract both ZIP layers to a local fixed disk, retain the known-good build.
Close all Krokiet processes; retain the existing saved duplicate scan preset
for W:\Incoming, BLAKE3, hidden hardlinks and existing cache. Double-click
R34-AutoTest.cmd ONCE. Do not touch the automatically opened scan windows.
Allow approximately 130-155 minutes based on R33; actual time may vary.
Upload R34-Auto-summary.json from the newly created R34-Auto-results folder.
No further manual tests are required. If it stops, send the summary anyway.

240 total invocations: 25 original safety cases, 71 persistent safety cases,
3 real owned SMB fixture tests, one automatic warm-up and 140 timed scans.
All 195 R33 invocations remain. Added: 12 persistent queries, one real owned
SMB parity test (421 directory entries including a hardlink) and 32 timed
scans in eight balanced four-profile blocks. The suite checks exact result
fingerprints, prior safety regressions, timing and native query accounting.
The production NAS dataset is read-only except verified owned temporary
fixtures that are removed; do not add/remove production files during timing.
The runner uses local isolated copies of existing scan settings and cache.

R34 measures fresh hardlink-stage open, volume-information and native
directory enumeration separately. Baseline uses 64 KiB; 128 KiB and 256 KiB
are opt-in only on the verified W:\Incoming scope with two hardlink workers.
An enlarged query error discards partial results and reopens at 64 KiB.
Metadata-only file opens are shadow measurements only; ordinary read opens
remain authoritative, including permission failures. The audit cannot change
duplicate results. Traversal metadata is not reused. Worker count, scheduler,
default query size and normal operation remain unchanged.
Buffer review requires at least seven of eight matched block wins, at least
5 percent paired and overall median improvement, positive hardlink-stage
improvement, fewer batch calls, exact parity and no real or fixture retries.
No automatic rollout. A green CI build is not a real NAS performance result.
