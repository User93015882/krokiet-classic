Krokiet Classic R22 - one-click Synology cache safety suite v2
==========================================================

R22 retains the R21A scanner and its opt-in experimental cache
maintenance policies. It adds a dedicated Windows core test executable
with an independently specified exact file-group oracle.

Version 2 fixes a false stop for short-lived Windows test processes.
It preserves build #288 and the exact same tests, uses a retained .NET
process handle and captures both output streams. Failed summaries embed
bounded diagnostic log tails. No new executable is required.

HOW TO RUN
1. Keep the known-good R21A build separately. Extract the complete R22
   inner release ZIP on a local fixed Windows disk.
2. Close Krokiet. W: must still map to \\192.168.45.21\data and
   W:\Incoming must be visible in ordinary Windows Explorer.
3. Double-click R22-AutoSafety.cmd normally (not as administrator).
   It uses r22-czkawka-core-tests.exe from the same release.
4. Leave it running. It performs one seed scan and eight pairs of
   independent Reference / Fast engine scans (17 scans total).
5. Upload the new R22-Auto-results-...\R22-Auto-summary.json.
   If stopped, the same summary includes the failed case, exit code and
   diagnostic log tails. Individual full logs are retained locally.

The tests create only two uniquely named, flat disposable NAS folders:
one under W:\Incoming, and one as a sibling of Incoming on W:.
The initial fixture is 12 synthetic half-MiB files (6 MiB) plus two tiny
ownership markers. Every file has a known deterministic content digest.
No existing NAS file is scanned, modified, renamed or deleted by the
test. It does not use your real saved GUI settings or real BLAKE3/SQLite
cache. Each run receives byte-identical copies of freshly generated
legacy hash caches and an empty SQLite checkpoint database.

Test cases:
  warm        unchanged fixture, all full hashes reused
  deleted     remove one disposable duplicate member
  renamed     rename a disposable duplicate member
  modified    change one file's content while keeping the same size;
              change its modification time and require fresh hashes
  added       create a new duplicate
  outside     remove one cached file in the out-of-scope fixture;
              both profiles must prune its cache record, retain the
              extant sibling record, and match the in-scope oracle
  unavailable temporarily rename only our owned fixture directory;
              both profiles must report a critical missing-source error,
              no results, no new hashing and unchanged seed cache bytes
  reconnected restore the fixture name and verify exact membership again

The Rust oracle checks each expected exact duplicate group and each
member's canonical fixture parent, not simply totals. The runner also
validates actual R21A cache-profile counters and BLAKE3 hit accounting.
Fast intentionally may retain stale inside-scope cache records, but
those records must not appear in the duplicate results.

The unavailable/restored-directory case tests scoped source loss
without disconnecting W:, disabling the NAS, or altering permissions.
It is NOT a physical SMB disconnect or a mid-scan outage test.
Same-size modifications with a changed timestamp are covered; changes
that preserve both size and timestamp are NOT claimed to be detected.

On success or failure the runner attempts safe cleanup of only its
owned fixture directories, rechecking mapping, marker, exact names,
file contents and lack of reparse points. It refuses ambiguous cleanup
and reports the reason. Never manually delete other folders on W:.
All reports and independent test caches stay next to the launcher.
No production cache policy is enabled by this suite.

The earlier R21A-AutoBenchmark.cmd remains in this release for optional
performance regression runs. R22 needs only R22-AutoSafety.cmd.
