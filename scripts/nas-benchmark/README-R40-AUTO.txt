Krokiet Classic R40 - 6x4 worker and NAS latency review
======================================================
Open W:\Incoming in normal Explorer first. Do NOT run as administrator.
Extract both ZIP layers to a local fixed disk. Keep the verified R39 build.
Close all Krokiet processes. Keep the saved W:\Incoming duplicate scan
preset (BLAKE3, hide hardlinks, cache and recursive search enabled).
Double-click R40-AutoTest.cmd ONCE; do not interact with scan windows.
Upload R40-Auto-summary.json from the new R40-Auto-results directory,
including if the suite stops. No manual scans required.

371 base invocations: 118 safety invocations, one automatic warm-up
and 252 measured scans. First run 12 balanced, alternating-order pairs
of 4x2 baseline versus 6x4 workers, then all 228 R39 measurements.
Reuse current scan-local R27 listing histograms and V26V directory
identity timings, not extra probes. Report whole-scan/stage gains,
mean and maximum call times, approximate p95 histogram bucket,
>=100/500/2000 ms listing proportions, wave latency and occupancy.
These are client-side pressure indicators, not NAS-wide CPU,
disk or network utilisation measurements.

Review (never automatically adopt) only with 10/12 wins, >=5% median
paired whole-scan gain, positive metadata gain, nonnegative traversal
and hardlink-stage gains, clean identical membership/workload and
owned fixture proof for baseline and 6x4 idle/fast/full.
Provisional latency pressure limits: <=25% paired median increase in
both mean directory-listing and mean native identity call latency;
<=2, <=1 and <=0.2 percentage-point median increases in listings
taking >=100, >=500 and >=2000 ms, respectively. Speed and latency
gates are reported separately. Keep 4x2 by default even if both pass.
Retried runs remain advisory. All production defaults unchanged.

R39 warm-up retry/independent confirmation, measured-scan retry limits,
all prior safety cases, compact packaging, rolling scratch cleanup,
and hardened Defender verification remain unchanged. Failed attempt
evidence retained; production caches untouched. Do not bypass browser
download warnings. Allow about four hours, potentially longer.
