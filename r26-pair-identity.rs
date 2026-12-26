// R26: the scan's shared OnceLock may contain exactly two individually
// verified identities instead of an entire directory enumeration.
// No path or identity values are logged, persisted, or reused across scans.
#[cfg(target_family = "windows")]
type R26NamedIds = (u32, std::collections::HashMap<std::ffi::OsString, u64>);

#[cfg(target_family = "windows")]
pub(crate) fn r26_pair_requested() -> bool {
    std::env::var_os("KROKIET_R26_IDENTITY_PROFILE").as_deref()
        == Some(std::ffi::OsStr::new("pair"))
}

#[cfg(target_family = "windows")]
fn r26_plan_pairs(
    groups: &[(u64, Vec<FileEntry>)],
    counts: &std::collections::HashMap<std::path::PathBuf, usize>,
) -> std::collections::HashMap<std::path::PathBuf, Vec<std::ffi::OsString>> {
    let mut pairs = std::collections::HashMap::<_, Vec<_>>::new();
    for (_, files) in groups {
        if files.len() < 2 { continue; }
        for file in files {
            if let (Some(parent), Some(name)) = (file.path.parent(), file.path.file_name()) {
                if counts.get(parent) == Some(&2) {
                    pairs.entry(parent.to_path_buf()).or_default().push(name.to_os_string());
                }
            }
        }
    }
    pairs.retain(|_, names| names.len() == 2 && names[0] != names[1]);
    pairs
}

#[cfg(target_family = "windows")]
fn r26_pair_ids(
    parent: &std::path::Path,
    names: &[std::ffi::OsString],
    probe: &mut HardlinkIdentityProbe,
) -> Result<R26NamedIds, ()> {
    // Never publish a partial map. Refuse aliases, non-filenames and unknown
    // identities, and require both files to report the same nonzero volume.
    if names.len() != 2 || names[0] == names[1] { return Err(()); }
    let mut volume = None;
    let mut ids = std::collections::HashMap::with_capacity(2);
    for name in names {
        let path = std::path::Path::new(name);
        if path.file_name() != Some(name.as_os_str()) || path.components().count() != 1 {
            return Err(());
        }
        probe.r26_direct_calls += 1;
        let started = std::time::Instant::now();
        let result = r26_windows_file_identity(&parent.join(name));
        probe.r26_direct_ns = probe.r26_direct_ns.saturating_add(
            started.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64);
        let (serial, id) = result.ok().flatten().ok_or(())?;
        if serial == 0 || id == 0 || volume.is_some_and(|v| v != serial) {
            return Err(());
        }
        volume = Some(serial);
        if ids.insert(name.clone(), id).is_some() { return Err(()); }
    }
    Ok((volume.ok_or(())?, ids))
}

#[cfg(all(test, target_family = "windows"))]
pub(crate) fn r26_owned_pair_probe(root: &std::path::Path) {
    use std::ffi::OsString;
    let names = vec![OsString::from("a1.dat"), OsString::from("a2.dat")];
    // Same two distinct, equal-content, manifest-verified NAS files.
    let entries: Vec<FileEntry> = names.iter().map(|n| FileEntry {
        path: root.join(n), size: 524288, ..Default::default()
    }).collect();
    let full = v26l_directory_ids::enumerate(root).expect("R26 native fixture directory query");
    assert!(names.iter().all(|name| full.1.contains_key(name)));
    assert_ne!(full.1.get(&names[0]),full.1.get(&names[1]),"distinct fixture files share an ID");
    let pair = r26_pair_ids(root, &names, &mut HardlinkIdentityProbe::default());
    if let Ok(ids)=&pair {
        assert_eq!(ids.0, full.0, "R26 volume differs from reference");
        for name in &names { assert_eq!(ids.1.get(name),full.1.get(name)); }
    }
    let groups = vec![(524288, entries.clone())];
    let cache = V26MDirectoryCache::v26w_from_groups(&groups,true);
    let (actual, probe) = filter_hard_links_profiled(entries.clone(),&cache);
    assert_eq!(actual,entries);
    assert_eq!(probe.r26_pair_attempts,1);
    assert_eq!(probe.r26_pair_successes+probe.r26_pair_fallbacks,1);
    let direct_supported=pair.is_ok() && probe.r26_pair_successes==1;
    if probe.r26_pair_successes==1 {
        assert_eq!((probe.r26_direct_calls,probe.v26l_directory_queries),(2,0));
        // Verify the actual cache entry, not just a separate API call.
        let map=cache.entries.lock().unwrap();
        let ids=map.get(root).unwrap().get().unwrap().as_ref().unwrap();
        assert_eq!(ids.0,full.0);
        for name in &names { assert_eq!(ids.1.get(name),full.1.get(name)); }
    } else { assert_eq!(probe.v26l_directory_queries,1); }
    // A second lookup in the same scan uses the shared completed pair.
    let (again, reused) = filter_hard_links_profiled(entries.clone(),&cache);
    assert_eq!(again,entries);
    assert_eq!((reused.r26_pair_attempts,reused.r26_direct_calls,reused.v26l_directory_queries),(0,0,0));
    // Simulate a disappeared candidate using a definitely absent name. The
    // real directory query must run, and the unresolved file must be retained.
    // No actual NAS file is deleted or modified for this check.
    let missing = root.join("r26-never-created.dat");
    assert!(!missing.exists());
    let mut partial = entries.clone();
    partial[1].path = missing;
    let fallback_cache = V26MDirectoryCache::v26w_from_groups(&[(524288,partial.clone())],true);
    let (kept, failure) = filter_hard_links_profiled(partial.clone(),&fallback_cache);
    assert_eq!(kept,partial);
    assert_eq!((failure.r26_pair_attempts,failure.r26_pair_successes,failure.r26_pair_fallbacks,failure.v26l_directory_queries),(1,0,1,1));
    assert_eq!(failure.direct_unusable,1);
    println!("R26_PAIR_ORACLE direct_supported={} distinct_members=true once_per_parent=true missing_fallback=true",direct_supported);
}

#[cfg(all(test, target_family = "windows"))]
mod r26_pair_tests {
    use super::*;
    use std::ffi::OsString;
    use std::path::PathBuf;
    #[test]
    fn r26_plan_exactly_two_candidates_across_groups() {
        let a=PathBuf::from(r"W:\Incoming\a");
        let b=PathBuf::from(r"W:\Incoming\b");
        let c=PathBuf::from(r"W:\Incoming\c");
        let entry=|p:&std::path::Path,n:&str| FileEntry {path:p.join(n),..Default::default()};
        let groups=vec![(1,vec![entry(&a,"one"),entry(&b,"x"),entry(&c,"one")]),
                        (2,vec![entry(&a,"two"),entry(&c,"two"),entry(&c,"three")]),
                        (3,vec![entry(&b,"unique")])];
        let counts=std::collections::HashMap::from([(a.clone(),2),(b.clone(),1),(c.clone(),3)]);
        let plan=r26_plan_pairs(&groups,&counts);
        assert_eq!(plan.len(),1);
        assert_eq!(plan.get(&a),Some(&vec![OsString::from("one"),OsString::from("two")]));
    }
    #[test]
    fn r26_real_windows_hardlink_and_distinct_ids() {
        let dir=tempfile::tempdir().unwrap();
        let p=dir.path();
        std::fs::write(p.join("one"),b"same data").unwrap();
        std::fs::hard_link(p.join("one"),p.join("link")).unwrap();
        std::fs::write(p.join("copy"),b"same data").unwrap();
        let names=|a:&str,b:&str| vec![OsString::from(a),OsString::from(b)];
        let full=v26l_directory_ids::enumerate(p).unwrap();
        let mut probe=HardlinkIdentityProbe::default();
        let same=r26_pair_ids(p,&names("one","link"),&mut probe).unwrap();
        let distinct=r26_pair_ids(p,&names("one","copy"),&mut probe).unwrap();
        assert_eq!(same.0,full.0);
        assert_eq!(distinct.0,full.0);
        assert_eq!(same.1.get(&OsString::from("one")),same.1.get(&OsString::from("link")));
        assert_ne!(distinct.1.get(&OsString::from("one")),distinct.1.get(&OsString::from("copy")));
        for (name,id) in same.1.iter().chain(distinct.1.iter()) { assert_eq!(full.1.get(name),Some(id)); }
        assert_eq!(probe.r26_direct_calls,4);
        assert!(r26_pair_ids(p,&names("one","missing"),&mut probe).is_err());
        assert!(r26_pair_ids(p,&names("one","one"),&mut probe).is_err());
        assert!(r26_pair_ids(p,&names("one",".."),&mut probe).is_err());
        std::fs::create_dir(p.join("folder")).unwrap();
        assert!(r26_pair_ids(p,&names("one","folder"),&mut probe).is_err());
    }
}
