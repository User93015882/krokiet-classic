Krokiet Classic v2.6AL-R10-NAS: performance test candidate
============================================================
Purpose: Evaluate faster hard-link identity lookups on the Synology SMB
share W:\Incoming. This is a controlled test, NOT a validated performance
improvement. The underlying scanner, BLAKE3 hash and checkpoint logic
remain unchanged from R9.

Extract ALL files from the inner krokiet-classic-release.zip into the
same directory. Do not overwrite your known-good Krokiet executable.

Run one of these .cmd launchers from the extracted folder:
  01-baseline.cmd                      Previous Windows identity behaviour.
  02-direct-file-identity.cmd          Skip known-failing initial identity API
                                       for W:\Incoming; use existing per-file
                                       Win32 fallback.
  03-directory-identity-experimental.cmd
                                       Reuse directory identity listings for
                                       W:\Incoming, falling back to per-file
                                       lookups where needed. Experimental.

TEST PROTOCOL (do not run builds in parallel):
1. Keep exactly the same W:\Incoming included path, exclusion rules, size
   limits, and Duplicate Files / Content (BLAKE3) method for each test.
2. Make a backup of any settings important to you. DO NOT select/delete/move
   duplicate results during comparison.
3. Close Krokiet completely between runs. Launch each candidate separately.
4. Record scan total, CollectingFiles(Size), Duplicate(HidingHardLinks),
   duplicate file/group counts and warnings, using scan_stages.log,
   krokiet.log, and last_scan_report.txt. Note whether W: was accessible.
5. Repeat each mode at least twice, preferably in alternating order. NAS
   caching, other NAS workloads and Windows SMB cache affect timings.
6. All three modes must produce the same duplicate grouping and candidate
   counts. If different, discontinue the experimental mode immediately.
7. Do not treat a shorter scan or successful Windows CI build as proof that
   hardlink identity on Synology SMB is correct.

Current baseline from 2026-12-15: 89,074 files collected; 10,740 hardlink
candidates; hardlink stage ~301.5 seconds; total ~344.3 seconds.
These are reference measurements, not hard-coded expectations.

Safety:
- These launchers configure only process environment variables; they do
  not change or write anything to W:\Incoming.
- Krokiet itself still has move/delete actions; do NOT use those until
  cross-mode parity is confirmed.
- Identity optimisation is restricted to W:\Incoming. All other paths use
  original identity behaviour.
- Diagnostic logs remain in the normal Krokiet application log location.
- Do not use the executable directly to benchmark accelerated modes; use
  the launchers so the test settings are applied.
- Windows local NTFS hardlink identity parity is tested by CI. Synology SMB
  parity can only be established against real NAS data with the above tests.
