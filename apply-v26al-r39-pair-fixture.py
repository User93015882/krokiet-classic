"""Extend the existing owned local/SMB query fixture; production engine unchanged."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/'czkawka_core/src/tools/duplicate/mod.rs'
s=p.read_text(encoding='utf-8')
def rep(old,new):
    global s
    assert s.count(old)==1,(old,s.count(old))
    s=s.replace(old,new,1)
rep('            let mut prefix_stats=QueryStats::default();', '''            let mut pair_probe=super::super::HardlinkIdentityProbe::default();
            let exact_names=vec![paths[0].file_name().unwrap().to_os_string(),paths[1].file_name().unwrap().to_os_string()];
            let link_names=vec![exact_names[0].clone(),alias.file_name().unwrap().to_os_string()];
            let check_pair=|selected:&[OsString],expected:&(u32,HashMap<OsString,u64>),probe:&mut super::super::HardlinkIdentityProbe|{
                let got=super::super::r26_pair_ids(&big,selected,probe).expect("R39 direct pair");
                assert_eq!(got.0,expected.0);
                for name in selected {assert_eq!(got.1[name],expected.1[name]);}
                got
            };
            let distinct=check_pair(&exact_names,&reference,&mut pair_probe);
            assert_ne!(distinct.1[&exact_names[0]],distinct.1[&exact_names[1]]);
            let linked=check_pair(&link_names,&reference,&mut pair_probe);
            assert_eq!(linked.1[&link_names[0]],linked.1[&link_names[1]]);
            let mut prefix_stats=QueryStats::default();''')
rep('            assert_ne!(after.1[paths[1].file_name().unwrap()],old);', '''            assert_ne!(after.1[paths[1].file_name().unwrap()],old);
            let replaced=check_pair(&exact_names,&fresh,&mut pair_probe);
            assert_ne!(replaced.1[&exact_names[1]],old);
            assert_eq!(pair_probe.r26_direct_calls,6);
            let absent_pair=vec![exact_names[0].clone(),OsString::from("r39-missing")];
            assert!(super::super::r26_pair_ids(&big,&absent_pair,&mut pair_probe).is_err());
            if live{println!("R39_OWNED_PAIR_PARITY distinct=true hardlinks=true replacement=true missing_refused=true direct_calls=6");}''')
p.write_text(s,encoding='utf-8')
print('R39 extended current local and SMB pair tests; no production changes')
