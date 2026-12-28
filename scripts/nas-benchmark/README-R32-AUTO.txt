KROKIET CLASSIC R32 - ADVISORY DIRECTORY FRESHNESS INVESTIGATION
=============================================================
Keep your previous known-good build. Extract the complete release on a fixed
local disk. Close all Krokiet windows. Check W:\Incoming is visible in Explorer
under your normal Windows account; do not run as administrator. Keep your
saved preset, NAS dataset and other background activity stable.

Double-click R32-AutoTest.cmd once. It runs:
  25 original fixture scans
  54 persistent fixture scans (all R31 + five R32 policy/scope checks)
   1 real owned SMB freshness-mutation test invocation (seven cases)
   1 automatic unmeasured warm-up
  96 measured scans (all 88 R31 plus four balanced R32 probe/control pairs)
 177 invocations total, automatically.

R32 tests whether a token made from parent identity and creation/write/change
timestamps can detect changes before a native hardlink lookup. It is only
advisory. The independent identity lookup remains authoritative and no
retained identities influence scan results. Traversal captures are bounded
and scan-local. A token equal to its previous value is NOT proof of freshness.
The suite records false identity/metadata matches rather than hiding them.
Cumulative hypothetical query savings are NOT end-to-end performance gains.
Even a perfect result will not automatically enable reuse.

Real SMB mutations occur only inside a newly created, named child of the
verified disposable fixture: stable, resize, same-size/time replacement,
rename, hardlink add/remove (if supported), and missing directory. If a
hardlink operation is unavailable, record it as unsupported rather than
claiming coverage. Actual NAS disconnection is not performed. On a mutation
failure the fixture may be retained for manual review rather than recursively
deleting unexpected contents. All production scans remain read-only on NAS
with isolated local cache/config copies.

Allow roughly 100-120 minutes depending on network and NAS; local disk
preflight checks free space. This is not a release rollout. Keep ordinary
standard traversal and independent hardlink verification unchanged.

When done (including failure), upload R32-Auto-summary.json from the latest
R32-Auto-results-* folder. The launcher prints its exact path.
