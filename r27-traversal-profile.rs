// R27: scan-local exact latency histograms. No paths, file contents or per-directory logs.
#[derive(Default)]
struct R27Histogram {
    counts: [V26OAtomicU64; 7],
    count: V26OAtomicU64,
    total_ns: V26OAtomicU64,
    max_ns: V26OAtomicU64,
}
fn r27_bucket(ns: u64) -> usize {
    [1_000_000, 5_000_000, 20_000_000, 100_000_000, 500_000_000, 2_000_000_000]
        .iter().position(|&limit| ns < limit).unwrap_or(6)
}
fn r27_load(value: &V26OAtomicU64) -> u64 { value.load(V26OOrdering::Relaxed) }
impl R27Histogram {
    fn record(&self, ns: u64) {
        self.counts[r27_bucket(ns)].fetch_add(1, V26OOrdering::Relaxed);
        self.count.fetch_add(1, V26OOrdering::Relaxed);
        self.total_ns.fetch_add(ns, V26OOrdering::Relaxed);
        self.max_ns.fetch_max(ns, V26OOrdering::Relaxed);
    }
    fn report(&self, kind: &str) {
        let counts = self.counts.iter().map(r27_load).map(|v|v.to_string()).collect::<Vec<_>>().join(",");
        log::info!("NAS_DIAG_R27 histogram kind={} count={} total_ns={} max_ns={} bins={}",
            kind, r27_load(&self.count), r27_load(&self.total_ns), r27_load(&self.max_ns), counts);
    }
}
#[derive(Default)]
struct R27TraversalProfile {
    listing: R27Histogram,
    directory_task: R27Histogram,
    entries: V26OAtomicU64,
    entry_failures: V26OAtomicU64,
    waves: u64,
    wave_dirs: u64,
    wave_wall_ns: u64,
    narrow_waves: u64,
    narrow_wall_ns: u64,
    max_frontier: u64,
    max_wave_ns: u64,
}
// Starts immediately when a Rayon task begins; dropped on all exits from that task.
struct R27TaskTimer<'a> {
    histogram: &'a R27Histogram,
    started: V26OInstant,
}
impl Drop for R27TaskTimer<'_> {
    fn drop(&mut self) { self.histogram.record(v26o_time_ns(self.started)); }
}
impl R27TraversalProfile {
    fn task(&self) -> R27TaskTimer<'_> {
        R27TaskTimer { histogram: &self.directory_task, started: V26OInstant::now() }
    }
    fn wave(&mut self, dirs: usize, workers: usize, wall_ns: u64) {
        self.waves += 1;
        self.wave_dirs += dirs as u64;
        self.wave_wall_ns += wall_ns;
        self.max_frontier = self.max_frontier.max(dirs as u64);
        self.max_wave_ns = self.max_wave_ns.max(wall_ns);
        if dirs < workers {
            self.narrow_waves += 1;
            self.narrow_wall_ns += wall_ns;
        }
    }
    fn report(&self, workers: usize) {
        self.listing.report("listing");
        self.directory_task.report("directory-task");
        log::info!("NAS_DIAG_R27 waves count={} directories={} wall_ns={} narrow_count={} narrow_wall_ns={} max_frontier={} max_wave_ns={} workers={} entries={} entry_failures={}",
            self.waves,self.wave_dirs,self.wave_wall_ns,self.narrow_waves,self.narrow_wall_ns,
            self.max_frontier,self.max_wave_ns,workers,r27_load(&self.entries),r27_load(&self.entry_failures));
    }
}
fn r27_schedule_requested() -> bool {
    std::env::var_os("KROKIET_R27_SCHEDULE").as_deref() == Some(std::ffi::OsStr::new("single"))
}
fn r27_chunk_limit(requested: bool, verified_scope: bool) -> usize {
    if requested && verified_scope { 1 } else { 2 }
}
#[cfg(test)]
mod r27_traversal_tests {
    use super::*;
    #[test]
    fn r27_histogram_exact_boundaries_and_accounting() {
        let h=R27Histogram::default();
        let bounds=[1_000_000,5_000_000,20_000_000,100_000_000,500_000_000,2_000_000_000];
        for (i,&ns) in bounds.iter().enumerate() {
            assert_eq!(r27_bucket(ns-1),i);
            assert_eq!(r27_bucket(ns),i+1);
            h.record(ns);
        }
        h.record(0);
        assert_eq!(h.counts.iter().map(r27_load).collect::<Vec<_>>(),vec![1;7]);
        assert_eq!(r27_load(&h.count),7);
        assert_eq!(r27_load(&h.total_ns),bounds.iter().sum::<u64>());
        assert_eq!(r27_load(&h.max_ns),2_000_000_000);
    }
    #[test]
    fn r27_chunk_size_fails_closed() {
        assert_eq!(r27_chunk_limit(false,false),2);
        assert_eq!(r27_chunk_limit(false,true),2);
        assert_eq!(r27_chunk_limit(true,false),2);
        assert_eq!(r27_chunk_limit(true,true),1);
    }
    #[test]
    fn r27_wave_and_task_accounting() {
        let mut p=R27TraversalProfile::default();
        { let _timer=p.task(); }
        p.wave(1,4,100);
        p.wave(6,4,200);
        assert_eq!(p.waves,2);
        assert_eq!(p.wave_dirs,7);
        assert_eq!(p.wave_wall_ns,300);
        assert_eq!(p.narrow_waves,1);
        assert_eq!(p.narrow_wall_ns,100);
        assert_eq!(p.max_frontier,6);
        assert_eq!(p.max_wave_ns,200);
        assert_eq!(r27_load(&p.directory_task.count),1);
    }
    #[test]
    fn r27_rayon_single_chunk_visits_exact_same_items() {
        let pool=rayon::ThreadPoolBuilder::new().num_threads(4).build().unwrap();
        let run=|chunk|pool.install(|| (0_usize..97).into_par_iter().with_max_len(chunk).map(|v|v*v).collect::<Vec<_>>());
        assert_eq!(run(1),run(2));
    }
}
