#!/usr/bin/env python3
"""R32 advisory generation-token probe. Never use retained identities for results."""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: apply-v26al-r32-freshness-shadow.py czkawka")
root=Path(sys.argv[1]);here=Path(__file__).resolve().parent
files={}
def edit(rel,old,new,n=1):
 p=root/rel
 if p not in files:files[p]=p.read_text(encoding='utf-8')
 s=files[p]
 if s.count(old)!=n:sys.exit(f"R32_ABORT {rel}: expected {n} anchor(s), found {s.count(old)}: {old[:100]!r}")
 files[p]=s.replace(old,new,n)
mod='czkawka_core/src/tools/duplicate/mod.rs';core='czkawka_core/src/tools/duplicate/core.rs'
edit(mod,'    r30_shadow: Option<std::sync::Arc<r30::Shadow>>,','    r30_shadow: Option<std::sync::Arc<r30::Shadow>>,\n    r32_probe: Option<std::sync::Arc<r32::Probe>>,')
edit(mod,'''                            } else if let Some(shadow)=shared_directory_cache.r30_shadow.as_ref() {
                                shadow.identity(parent)
                            } else { v26l_directory_ids::enumerate(parent) };''','''                            } else if let Some(shadow)=shared_directory_cache.r30_shadow.as_ref() {
                                shadow.identity(parent)
                            } else if let Some(probe)=shared_directory_cache.r32_probe.as_ref() {
                                probe.identity(parent)
                            } else { v26l_directory_ids::enumerate(parent) };''')
for a,b in [
 ('enumerate_impl(folder, None, None, None)','enumerate_impl(folder, None, None, None, None)'),
 ('enumerate_impl(folder, Some((expected, &mut observation)), None, None)','enumerate_impl(folder, Some((expected, &mut observation)), None, None, None)'),
 ('enumerate_impl(folder,None,Some(&mut capture),None)','enumerate_impl(folder,None,Some(&mut capture),None,None)'),
 ('enumerate_impl(folder,None,Some(&mut capture),Some(&mut order))','enumerate_impl(folder,None,Some(&mut capture),Some(&mut order),None)')]:
 edit(mod,a,b)
edit(mod,'''    fn enumerate_impl(folder: &Path, mut shadow: Option<(&R29Expected,&mut R29Observation)>,
        mut capture:Option<&mut super::r30::Snapshot>,mut order:Option<&mut Vec<OsString>>)''','''    // FILE_BASIC_INFO: signed 100ns timestamps; access time deliberately
    // excluded (the read itself may change it). No claim of a stable version.
    #[repr(C)]
    #[derive(Default)]
    struct R32BasicInfo { created:i64, accessed:i64, written:i64, changed:i64, attrs:u32, pad:u32 }
    fn r32_token(handle:&Handle,info:&HandleInfo)->Option<super::r32::Token> {
        let mut basic=R32BasicInfo::default();
        if unsafe {GetFileInformationByHandleEx(handle.0,0,(&mut basic as *mut R32BasicInfo).cast(),std::mem::size_of::<R32BasicInfo>() as u32)}==0 {return None;}
        let parent_id=(u64::from(info.index_high)<<32)|u64::from(info.index_low);
        if info.volume==0 || parent_id==0 || basic.attrs&0x400!=0 || basic.attrs&0x10==0 ||
            basic.created<=0 || basic.written<=0 || basic.changed<=0 {return None;}
        Some(super::r32::Token{volume:info.volume,parent_id,created:basic.created,written:basic.written,changed:basic.changed})
    }
    pub(super) fn r32_probe_token(folder:&Path)->Option<super::r32::Token> {
        let mut wide:Vec<u16>=folder.as_os_str().encode_wide().collect();wide.push(0);
        let raw=unsafe {CreateFileW(wide.as_ptr(),0x0080,7,std::ptr::null_mut(),3,0x02200000,std::ptr::null_mut())};
        if raw.is_null() || raw as isize == -1 {return None;}
        let handle=Handle(raw);let mut info=HandleInfo::default();
        if unsafe{GetFileInformationByHandle(handle.0,&mut info)}==0 {return None;}
        r32_token(&handle,&info)
    }
    pub(super) fn r32_ordered_bracket(folder:&Path)->(Option<(super::r30::Snapshot,Vec<OsString>)>,super::r32::Bracket) {
        let mut capture=super::r30::Snapshot::default();let mut order=Vec::new();let mut bracket=super::r32::Bracket::default();
        let result=enumerate_impl(folder,None,Some(&mut capture),Some(&mut order),Some(&mut bracket));
        let complete=result.as_ref().is_ok_and(|(_,ids)|ids.len()==capture.entries.len()&&ids.len()==order.len());
        (complete.then_some((capture,order)),bracket)
    }
    fn enumerate_impl(folder: &Path, mut shadow: Option<(&R29Expected,&mut R29Observation)>,
        mut capture:Option<&mut super::r30::Snapshot>,mut order:Option<&mut Vec<OsString>>,
        mut bracket:Option<&mut super::r32::Bracket>)''')
edit(mod,'''        if order.is_some() && (info.attrs & 0x400!=0 || info.attrs & 0x10==0) {return Err(());}
        if let Some(s)=capture.as_deref_mut() {''','''        if order.is_some() && (info.attrs & 0x400!=0 || info.attrs & 0x10==0) {return Err(());}
        if let Some(b)=bracket.as_deref_mut(){
            let started=std::time::Instant::now();b.before=r32_token(&handle,&info);
            b.ns=started.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64;
        }
        if let Some(s)=capture.as_deref_mut() {''')
edit(mod,'''                return if seen_any && (error == 18 || error == 38) {
                    Ok((info.volume, entries))
                } else { Err(()) };''','''                return if seen_any && (error == 18 || error == 38) {
                    if let Some(b)=bracket.as_deref_mut(){
                        let started=std::time::Instant::now();b.after=r32_token(&handle,&info);
                        b.ns=b.ns.saturating_add(started.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64);
                    }
                    Ok((info.volume, entries))
                } else { Err(()) };''')
# R31 still discards all IDs from emitted FileEntry. Only the opted-in
# advisory probe stores a private bounded copy of validated directory records.
edit(mod,'    pub(crate) struct Plan { state:Mutex<State> }','    pub(crate) struct Plan { state:Mutex<State>, freshness:Option<Arc<super::r32::Probe>> }')
edit(mod,'''        pub(crate) fn query(&self,folder:&Path)->Option<Vec<Entry>> {''','''        pub(crate) fn attach_freshness(&mut self,probe:Option<Arc<super::r32::Probe>>) {self.freshness=probe;}
        pub(crate) fn query(&self,folder:&Path)->Option<Vec<Entry>> {''')
edit(mod,'''            let ordered=v26l_directory_ids::enumerate_ordered_snapshot(folder);
            let (result,query_error)=match ordered {
                Some((snapshot,order))=>(validated(snapshot,order),false),
                None=>(None,true),
            };''','''            let (ordered,bracket)=if self.freshness.is_some(){
                let (list,bracket)=v26l_directory_ids::r32_ordered_bracket(folder);(list,Some(bracket))
            }else{(v26l_directory_ids::enumerate_ordered_snapshot(folder),None)};
            let (result,query_error)=match ordered {
                Some((snapshot,order))=>{
                    let saved=self.freshness.as_ref().map(|_|r30::Snapshot{volume:snapshot.volume,parent_id:snapshot.parent_id,entries:snapshot.entries.clone()});
                    let result=validated(snapshot,order);
                    if result.is_some(){
                        if let (Some(probe),Some(saved),Some(bracket))=(self.freshness.as_ref(),saved,bracket){
                            probe.observe(folder,saved,bracket);
                        }
                    }
                    (result,false)
                },
                None=>(None,true),
            };''')
edit(core,'''        let r31_plan=crate::tools::duplicate::r31::Plan::select(''','''        let mut r31_plan=crate::tools::duplicate::r31::Plan::select(''')
edit(core,'''        let builder = DirTraversalBuilder::new()
            .common_data(&self.common_data)
            .group_by(|fe| fe.size)''','''        #[cfg(windows)]
        let r32_probe=crate::tools::duplicate::r32::Probe::select(
            std::env::var_os("KROKIET_R32_FRESHNESS_SHADOW").is_some()
            && self.get_hide_hard_links()
            && crate::common::cache::r23::scan_scope(&self.common_data).is_some(),r31_plan.is_some());
        #[cfg(windows)]
        if let Some(plan)=r31_plan.as_mut().and_then(std::sync::Arc::get_mut) {
            plan.attach_freshness(r32_probe.clone());
        }
        let builder = DirTraversalBuilder::new()
            .common_data(&self.common_data)
            .group_by(|fe| fe.size)''')
edit(core,'''                { v26m_directory_cache.r30_shadow=r30_shadow; }''','''                { v26m_directory_cache.r30_shadow=r30_shadow;v26m_directory_cache.r32_probe=r32_probe; }''')
edit(core,'''                if let Some(shadow)=v26m_directory_cache.r30_shadow.as_ref() { shadow.report_identity(); }''','''                if let Some(shadow)=v26m_directory_cache.r30_shadow.as_ref() { shadow.report_identity(); }
                #[cfg(windows)]
                if let Some(probe)=v26m_directory_cache.r32_probe.as_ref() { probe.report(); }''')
files[root/mod]+='\n'+(here/'r32-freshness-shadow.rs').read_text(encoding='utf-8')
for p,s in files.items():p.write_text(s,encoding='utf-8')
print('R32 applied: advisory generation-token comparison; independent identity unchanged; no reuse')
