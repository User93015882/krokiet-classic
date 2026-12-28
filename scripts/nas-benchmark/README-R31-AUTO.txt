KROKIET CLASSIC R31 - OPT-IN NATIVE TRAVERSAL
============================================

Keep your previous working build. Extract the full release onto a local
fixed disk. Close all Krokiet instances. Ensure W:\Incoming is visible in
Explorer under your normal Windows account (do not launch as administrator).
Keep the dataset and saved duplicate preset unchanged while the test runs.

Double-click R31-AutoTest.cmd once. It automatically runs:
  74 isolated safety invocations (including all R30 cases)
   1 unmeasured cache warm-up
  88 measured scans (all R30 runs plus six balanced native/control pairs)
 163 invocations in total

The safety suite uses only uniquely named owned fixtures for mutations,
permission/offline simulations and cleanup. The actual NAS is not disconnected.
Performance scans use per-run copies of the saved configuration and cache,
and do not delete/move production files or edit the original caches.
Ensure adequate local free space for all isolated runs. Do not use Krokiet
or modify the share during this benchmark. Expect roughly 90-110 minutes,
depending on the NAS, cache size and network conditions.

The R31 candidate is enabled only for explicit, verified scoped scans.
It uses ordered native directory enumeration for size and timestamp
metadata. It retains the independent hardlink lookup. Any native query
failure, unsupported metadata, or inconsistent size/timestamp/type for
same-directory hardlink aliases causes the directory and its descendants
to use the original traversal. The normal default remains unchanged.
Directory listings cannot guarantee fresh metadata across all hardlink names;
live fingerprint parity and stable dataset requirements still apply.

Every measured scan must match the complete duplicate membership fingerprint
and cached hash accounting. Six native/control pairs alternate execution
order. The recommendation requires at least five wins, paired median total
gain >=5%, positive median traversal gain, minimum native directory
coverage >=95%, and overall median total gain >=5%. It is a candidate for
review only, not automatic activation. An all-fallback run is not evidence
of useful native traversal.

When finished (or if it stops on a failed check), upload only the
R31-Auto-summary.json file from the new R31-Auto-results-* folder.
The final line of the launcher shows its exact location.
