R24 persistent NAS maintenance candidate (Windows)
==================================================
Keep R23 separately. Extract the complete R24 release to a fixed local disk.
Close Krokiet and double-click R24-AutoTest.cmd normally (not as administrator).
W: must already map to \\192.168.45.21\data, and W:\Incoming must be accessible.

The one-click runner performs 25 R23 regression scans, 16 persistent-state
processes (including two deterministic cooperative interruptions after the
real prehash cache save), then an unmeasured warm-up and four timed scans
(Full, Fast, Fast, Full). 46 total scan invocations. All phases are gated.
Every full-dataset timing uses an isolated copy of the saved single-root
recursive BLAKE3 duplicate preset and warmed cache; both sides retain the
same verified directory-identity optimisations as R23. The R24 persistent
preference and queued requests, not the old forced profile, choose cache
maintenance. The safety scans use only newly owned fixture directories,
with verified individual cleanup. Source data and production caches/settings
are not altered. Test marker aging changes only local test copies, not the
system clock. Neither a physical NAS disconnect nor power loss is performed.

A single report is written to R24-Auto-results-...\R24-Auto-summary.json.
Upload that file whether the run passes or stops. If any phase fails,
subsequent phases do not start. Keep the dataset and settings unchanged
during testing. The same saved preset requirements as R23 apply.

Settings > NAS cache maintenance (near the cache cleanup controls)
----------------------------------------------------------------
Normal krokiet.exe launches use Standard unless Fast is explicitly enabled
and saved here. R24-NAS.cmd also enables the previously verified scoped
directory-identity path, but uses the saved R24 cache preference. This is
the recommended launcher after validation for comparable scan performance.
R24-Baseline.cmd explicitly overrides the persisted preference for that
process and preserves it on disk. Older R23 explicit Fast/Full/Baseline
launchers still override it. When an override is active, the Settings
controls show this and cannot modify the persistent preference.

Enable Fast: the engine must independently verify W: mapping, a single
recursive selected root inside W:\Incoming, no reference paths, BLAKE3
duplicate cache, and automatic outdated cache cleanup. Otherwise use the
standard fallback. A due weekly cleanup may bypass existence probes only
for rows within the actual verified selection, not cache reuse checks.
A full pass is required at least every 28 days when eligible cache loads
occur. Last/next full maintenance is displayed for the prehash and full
hash cache records. A missing or invalid state falls back safely.

Full cleanup on next scan: queue a one-shot request, even in Standard.
The request is acknowledged separately by each cache only after a completed
scan and successful cache save; a missing cache must first be created, and
an unused cache remains pending. It is not a file deletion operation.
Cancelled scans do not advance the managed schedule or acknowledge requests.
Cancel queued cleanup: cancel outstanding request. Turning Fast off also
cancels the queued request. Preference changes are immediately persisted
to the local config folder, independent of individual scan presets.

No production rollout until R24-Auto-summary.json has been reviewed.
The automated test exercises the underlying GUI preference APIs and real
engine; the Windows build compiles the UI, but does not visually operate it.
