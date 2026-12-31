Krokiet Classic R38 - fresh directory prefix query audit
========================================================
Open W:\Incoming in normal Explorer first. Do NOT run as administrator.
Extract both ZIP layers to a local fixed disk. Keep the known-good R37 build.
Close all Krokiet processes. Keep the saved W:\Incoming duplicate scan
preset (BLAKE3, hide hardlinks, cache and recursive search enabled).
Double-click R38-AutoTest.cmd ONCE. Do not interact with scan windows.
Upload R38-Auto-summary.json from the new R38-Auto-results directory,
including if the suite stops. Do not repeat any scans manually.

323 base invocations: 118 safety invocations, one automatic warm-up,
204 measured scans (16 new R38 timings first, then all 188 R37 timings).
The existing 421-entry owned SMB query fixture now also checks prefix
coverage, missing-name refusal, and fresh identity after replacement.
Eight balanced baseline/audit pairs measure directory calls, batches,
end calls, open/info/batch latency, slow queries and matched target names.
The audit makes a separate fresh prefix query on the same directory,
alternating query order; all complete-batch records are parsed. The full
ordinary 64 KiB listing always supplies results, even if the prefix
query succeeds. No metadata-only access, persistent identity reuse,
or new authority. Extra audit traffic is expected; API savings are
not production scan speedups. All original fingerprint and cache gates
remain. Review only after full coverage, zero mismatches/errors, 7/8 API
wins, >=10% paired API gain and >=15% paired query-count reduction,
owned fixture proof and a retry-free suite. Further mutation/permission
validation is required before any candidate can become authoritative.

R37's compact packaging, isolated retries, rolling cache retirement,
and hardened Defender checks remain. Up to 8 additional retries for
qualifying measured-scan identity failures. No default changes.
Do not bypass a browser download warning. Allow several hours.
