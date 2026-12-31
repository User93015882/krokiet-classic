Krokiet Classic R36 - isolated NAS traversal concurrency
========================================================
Open W:\Incoming in normal Explorer first. Do NOT run as administrator.
Extract both ZIP layers to a local fixed disk; retain the known-good build.
Close all Krokiet processes and retain the saved W:\Incoming duplicate
scan preset (BLAKE3, hide hardlinks and cache enabled).
Double-click R36-AutoTest.cmd ONCE. Do not interact with scan windows.
Allow approximately 3-3.5 hours depending on NAS load and disk speed.
Upload R36-Auto-summary.json from the new R36-Auto-results directory.
If the suite stops, upload that summary anyway. Do not repeat scans manually.

307 invocations: 25 original safety scans, 88 persistent scans, four owned
SMB tests, one local access test, one automatic warm-up and 188 timed scans.
24 new measurements come first in eight matched three-profile blocks:
4x2 baseline, 5x2 and 6x2, with hardlink workers fixed at two.
All previous 164 performance scans follow, preserving their comparison
order (R35 priority 24, then 140 earlier scans). R36 evidence is saved
before the retained regressions. Exact duplicate fingerprints, candidate
counts, directory/entry counts, independent identity accounting, cache
coverage and zero new hashes/errors are mandatory for timing comparisons.
Safety invocations include idle, weekly fast and manual full maintenance,
invalid profile and conflict refusal plus the multi-root refusal test.
Existing ordinary file opens, 64 KiB directory identity buffer, standard
directory traversal, chunk 2 and 4x2 ordinary settings are unchanged.
No permission/identity reuse, no automatic rollout.

R36 reuses the established R28 scoped worker selector, with bounded new
5x2 and 6x2 profiles. The comparison reports directory listing latency
distribution including the percentage >=100 ms, average/max latency,
pool occupancy, total/traversal/hardlink times and matched block wins.
Review only with >=7/8 wins, >=5% median paired and overall gain,
>=8% median paired traversal gain, no more than 5% median paired hardlink
regression and at most 2 percentage points increase in slow listings.
All safety and parity gates must pass. No default changes in R36.
Existing rolling scratch-cache cleanup, atomic local reports, and hardened
release verification are retained. Do not bypass a browser download warning.
