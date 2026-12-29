Krokiet Classic R33 - fresh hardlink directory scheduler candidate
=================================================================
Open W:\Incoming in normal Explorer first. Do NOT run as administrator.
Extract both ZIP layers to a local fixed disk, retain the known-good build.
Close all Krokiet processes; retain the existing saved duplicate scan preset
for W:\Incoming, BLAKE3, hidden hardlinks and existing cache. Double-click
R33-AutoTest.cmd ONCE. Do not touch the automatically opened scan windows.
Allow approximately 110-135 minutes based on R32; actual time may vary.
Upload R33-Auto-summary.json from the newly created R33-Auto-results folder.
No other manual tests are required. If it stops, send the summary anyway.

195 total invocations: 25 original safety cases, 59 persistent safety cases,
2 real owned SMB fixture tests, one automatic warm-up and 108 timed scans.
All 177 R32 invocations remain. Added: 5 persistent scheduler checks, 1 real
owned SMB identity/fault/membership check and 12 matched A/B or B/A timings.
Safety cases exercise isolated owned fixtures, including missing names/dirs,
cross-directory hardlinks, independent copies, cancellation and cache state.
The runner uses local isolated copies of existing scan settings and cache;
the production NAS dataset is read-only, except for owned temporary fixtures
that the runner verifies and removes. Do not add/remove files during timing.
The runner checks exact fingerprint, native lookup coverage, unchanged
cache policy, worker bounds, fallback accounting and complete cleanup.

R32 showed that a directory freshness token cannot safely authorize reuse.
R33 does NOT reuse traversal identities or results from previous scans.
It changes only the order of fresh hardlink-stage work in the opt-in mode:
one query per multi-candidate directory; ordinary direct API for singleton
files; original group filtering and direct fallback for missing/failed
directory results. Unknown identities remain unknown and are retained.
Worker count remains two for hardlinks and four for traversal. Standard
traversal and normal default scheduler remain unchanged. No auto rollout.
Six matched pairs require at least 5/6 wins, >=5% overall median improvement
and positive hardlink-stage improvement before a candidate review.
A green Windows build confirms compilation and CI tests, not NAS results.
