// R41 shadow-only cache existence study. The original Path::exists result
// remains authoritative. Nothing from the directory audit can delete a cache
// entry, supply a hash hit or change persistent maintenance state.
use std::collections::{BTreeMap, HashMap, HashSet};
use std::ffi::{OsStr, OsString};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, atomic::{AtomicU64, Ordering::Relaxed}};
use std::time::Instant;

const MAX_ROWS: usize = 100_000;
const MAX_DIRS: usize = 12_000;
const MAX_ENTRIES: usize = 500_000;
const MAX_PER_DIR: usize = 100_000;

fn ns(t: Instant) -> u64 { t.elapsed().as_nanos().min(u64::MAX as u128) as u64 }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Verdict { Present, Absent, Unknown }
#[derive(Default)]
struct Counts {
    dirs: usize, guards: usize, listings: usize, entries: usize, metadata: usize, errors: usize,
    matched: usize, false_present: usize, false_missing: usize, unknown: usize,
}
impl Counts {
    fn compare(&mut self, actual: bool, candidate: Verdict) {
        match candidate {
            Verdict::Unknown => self.unknown += 1,
            Verdict::Present if !actual => self.false_present += 1,
            Verdict::Absent if actual => self.false_missing += 1,
            _ => self.matched += 1,
        }
    }
}
struct Row { path: PathBuf, exists: bool }
pub(super) struct Audit {
    profile: &'static str,
    scoped: AtomicU64, unscoped: AtomicU64, present: AtomicU64, authority_ns: AtomicU64,
    rows: Mutex<Vec<Row>>,
}
impl Audit {
    pub(super) fn select(action: super::r23::Action, name: &str) -> Option<Self> {
        if !cfg!(windows) || action != super::r23::Action::Full
            || !matches!(name,"cache_duplicates_Blake3_prehash_120.bin"|"cache_duplicates_Blake3_120.bin")
            || std::env::var_os("KROKIET_BENCHMARK_RUN_ID").is_none() { return None; }
        let profile = match std::env::var("KROKIET_R41_CACHE_PROFILE").ok().as_deref() {
            Some("baseline") => "baseline", Some("audit") => "audit", _ => return None,
        };
        Some(Self { profile, scoped: 0.into(), unscoped: 0.into(), present: 0.into(),
            authority_ns: 0.into(), rows: Mutex::new(Vec::new()) })
    }
    pub(super) fn exists(&self, path: &Path, scoped: bool) -> bool {
        if !scoped { self.unscoped.fetch_add(1, Relaxed); return path.exists(); }
        let start = Instant::now();
        let exists = path.exists();
        self.authority_ns.fetch_add(ns(start), Relaxed);
        self.scoped.fetch_add(1, Relaxed);
        if exists { self.present.fetch_add(1, Relaxed); }
        // Both profiles capture the same bounded evidence so their timing
        // difference reflects the extra candidate work, not capture overhead.
        let mut rows = self.rows.lock().unwrap_or_else(|e| e.into_inner());
        if rows.len() < MAX_ROWS { rows.push(Row {path: path.to_owned(), exists}); }
        exists
    }
    pub(super) fn finish(self, name: &str, filter_wall_ns: u64) {
        let rows = self.rows.into_inner().unwrap_or_else(|e| e.into_inner());
        let scoped = self.scoped.load(Relaxed);
        let present = self.present.load(Relaxed);
        let captured = rows.len();
        let start = Instant::now();
        let c = if self.profile == "audit" { compare_rows(rows) } else { Counts::default() };
        let candidate_ns = if self.profile == "audit" { ns(start) } else { 0 };
        log::debug!("NAS_DIAG_R41 cache={} profile={} candidate_authority=false scoped={} unscoped={} present={} missing={} captured={} overflow={} authority_ns={} filter_wall_ns={} dirs={} guards={} listings={} entries={} metadata={} errors={} matched={} false_present={} false_missing={} unknown={} candidate_wall_ns={}",
            name,self.profile,scoped,self.unscoped.load(Relaxed),present,scoped-present,captured,scoped-captured as u64,
            self.authority_ns.load(Relaxed),filter_wall_ns,c.dirs,c.guards,c.listings,c.entries,c.metadata,c.errors,c.matched,c.false_present,c.false_missing,c.unknown,candidate_ns);
    }
}
fn ordinary(m: &fs::Metadata) -> bool {
    #[cfg(windows)] {
        use std::os::windows::fs::MetadataExt;
        m.file_attributes() & 0x400 == 0
    }
    #[cfg(not(windows))] { !m.file_type().is_symlink() }
}
// Check ancestors from root downward, avoiding known junctions/reparse
// points. A concurrent namespace change is still possible; shadow only.
fn safe_parent(p: &Path, memo: &mut HashMap<PathBuf,bool>, c: &mut Counts) -> bool {
    if let Some(&ok) = memo.get(p) { return ok; }
    let mut ancestors: Vec<_> = p.ancestors().collect();
    ancestors.reverse();
    let mut ok = p.is_absolute();
    for a in ancestors {
        if let Some(&prior) = memo.get(a) { ok &= prior; continue; }
        if ok {
            c.guards += 1;
            ok = fs::symlink_metadata(a).is_ok_and(|m| ordinary(&m) && m.is_dir());
        }
        memo.insert(a.to_owned(), ok);
    }
    ok
}
fn missing_verdict(name: &OsStr, seen_folded: &HashSet<String>) -> Verdict {
    // Case aliases, possible 8.3 aliases and non-ASCII normalization are
    // unknown; even an absent result is just a hypothesis, not a deletion.
    let Some(s) = name.to_str() else { return Verdict::Unknown; };
    if !s.is_ascii() || s.contains('~') || seen_folded.contains(&s.to_ascii_lowercase()) {
        Verdict::Unknown
    } else { Verdict::Absent }
}
fn compare_rows(rows: Vec<Row>) -> Counts {
    let mut c = Counts::default();
    let mut groups: BTreeMap<PathBuf,Vec<(OsString,bool)>> = BTreeMap::new();
    for row in rows {
        if let (Some(p),Some(n)) = (row.path.parent(),row.path.file_name()) {
            if groups.len() >= MAX_DIRS && !groups.contains_key(p) { c.unknown += 1; continue; }
            groups.entry(p.to_owned()).or_default().push((n.to_owned(),row.exists));
        } else { c.unknown += 1; }
    }
    let mut memo = HashMap::new();
    for (parent, targets) in groups {
        c.dirs += 1;
        if c.entries >= MAX_ENTRIES || !safe_parent(&parent,&mut memo,&mut c) {
            c.errors += 1; c.unknown += targets.len(); continue;
        }
        let names: HashSet<_> = targets.iter().map(|(n,_)| n.clone()).collect();
        let mut found: HashMap<OsString,Verdict> = HashMap::new();
        let mut folded = HashSet::new();
        c.listings += 1;
        let mut complete = false;
        if let Ok(mut iter) = fs::read_dir(&parent) {
            let mut count = 0;
            loop {
                match iter.next() {
                    None => { complete = true; break; }
                    Some(Err(_)) => break,
                    Some(Ok(entry)) => {
                        if count >= MAX_PER_DIR || c.entries >= MAX_ENTRIES { break; }
                        count += 1; c.entries += 1;
                        let name = entry.file_name();
                        if let Some(s) = name.to_str() { folded.insert(s.to_ascii_lowercase()); }
                        if names.contains(&name) {
                            c.metadata += 1;
                            let verdict = match entry.metadata() {
                                Ok(m) if ordinary(&m) && m.is_file() => Verdict::Present,
                                _ => Verdict::Unknown,
                            };
                            found.insert(name,verdict);
                        }
                    }
                }
            }
        }
        if !complete { c.errors += 1; c.unknown += targets.len(); continue; }
        for (name,actual) in targets {
            let candidate = found.get(&name).copied().unwrap_or_else(|| missing_verdict(&name,&folded));
            c.compare(actual,candidate);
        }
    }
    c
}
#[cfg(test)]
mod tests {
    use super::*;
    fn probe(p: &Path) -> Counts { compare_rows(vec![Row{path:p.to_owned(),exists:p.exists()}]) }
    fn fixture(root: &Path) {
        let dir = root.join("group"); fs::create_dir(&dir).unwrap();
        let a = dir.join("alpha.txt"); let b = dir.join("beta.txt"); let missing = dir.join("missing.txt");
        fs::write(&a,b"alpha").unwrap(); fs::write(&b,b"beta").unwrap();
        let c = compare_rows([&a,&b,&missing].into_iter().map(|p| Row{path:p.to_owned(),exists:p.exists()}).collect());
        assert_eq!((c.matched,c.listings,c.false_present,c.false_missing,c.unknown),(3,1,0,0,0));
        fs::remove_file(&a).unwrap(); fs::write(&a,b"replacement").unwrap();
        assert_eq!(probe(&a).matched,1);
        fs::remove_file(&a).unwrap(); fs::create_dir(&a).unwrap(); assert_eq!(probe(&a).unknown,1); fs::remove_dir(&a).unwrap();
        let alias = dir.join("BETA.TXT"); assert_eq!(probe(&alias).unknown,1);
        fs::remove_file(&b).unwrap(); fs::remove_dir(&dir).unwrap(); assert_eq!(probe(&missing).unknown,1);
        let mut c = Counts::default(); c.compare(true,Verdict::Unknown); c.compare(false,Verdict::Unknown);
        c.compare(true,Verdict::Absent); c.compare(false,Verdict::Present);
        assert_eq!((c.unknown,c.false_missing,c.false_present),(2,1,1));
    }
    #[test]
    fn r41_local_cache_grouping() {
        let root = tempfile::tempdir().unwrap(); fixture(root.path());
        println!("R41_LOCAL_GROUPING parity=true replacement=true alias_unknown=true unavailable_unknown=true mismatch_accounting=true cleanup=PASS");
    }
    #[cfg(windows)]
    #[test]
    fn r41_owned_smb_cache_grouping() {
        let Some(nonce) = std::env::var_os("KROKIET_R41_FIXTURE_NONCE") else {println!("R41_OWNED_SMB_SKIP");return;};
        let nonce = nonce.to_str().expect("ASCII nonce");
        let token = std::env::var("KROKIET_R41_FIXTURE_TOKEN").expect("ownership token");
        assert!(nonce.len()==32 && nonce.bytes().all(|x|x.is_ascii_hexdigit()));
        assert!(token.len()==32 && token.bytes().all(|x|x.is_ascii_hexdigit()));
        let parent = PathBuf::from(r"W:\Incoming").join(format!("Krokiet_R22_Test_{nonce}"));
        for dir in [Path::new(r"W:\"),Path::new(r"W:\Incoming"),parent.as_path()] {
            let m=fs::symlink_metadata(dir).unwrap(); assert!(m.is_dir() && ordinary(&m));
        }
        let marker=parent.join(".krokiet-r22-owned");
        let m=fs::symlink_metadata(&marker).unwrap(); assert!(m.is_file() && ordinary(&m));
        assert_eq!(fs::read_to_string(marker).unwrap(),token);
        let root=parent.join("r41-cache-audit"); fs::create_dir(&root).unwrap();
        fixture(&root); fs::remove_dir(&root).unwrap();
        println!("R41_OWNED_GROUPING parity=true replacement=true alias_unknown=true unavailable_unknown=true mismatch_accounting=true cleanup=PASS");
    }
}
