// R24 GUI glue; only local preference and status. Never mutates process env.
use crate::{ActiveTab, GuiState, MainWindow};
use czkawka_core::common::cache::r24;
use slint::{ComponentHandle, Timer, TimerMode};
use std::time::Duration;

fn busy(app:&MainWindow)->bool {
    app.get_scanning() || app.get_processing() || app.global::<GuiState>().get_cache_cleaning_is_cleaning()
}
fn refresh(app:&MainWindow) {
    let state=app.global::<GuiState>();
    let status=r24::status();
    state.set_r24_busy(busy(app));
    state.set_r24_fast_enabled(status.fast_enabled);
    state.set_r24_override_active(status.override_active);
    state.set_r24_pending(status.pending_count>0);
    state.set_r24_last_full(status.last_full.into());
    state.set_r24_next_full(status.next_full.into());
    state.set_r24_status(status.message.into());
}
fn apply(app:&MainWindow,result:Result<(),String>) {
    let notice=match result {Ok(())=>"Saved.".to_string(),Err(e)=>format!("Not saved: {e}")};
    refresh(app);
    app.global::<GuiState>().set_r24_notice(notice.into());
}
pub(crate) fn connect(app:&MainWindow)->Timer {
    refresh(app);
    let state=app.global::<GuiState>();
    let weak=app.as_weak();
    state.on_r24_set_fast(move |enabled|{
        let Some(app)=weak.upgrade() else {return;};
        let result=if busy(&app) {Err("Wait until the current operation finishes.".into())}else{r24::set_fast_enabled(enabled)};
        apply(&app,result);
    });
    let weak=app.as_weak();
    state.on_r24_request_full(move ||{
        let Some(app)=weak.upgrade() else {return;};
        let result=if busy(&app) {Err("Wait until the current operation finishes.".into())}else{r24::request_full()};
        apply(&app,result);
    });
    let weak=app.as_weak();
    state.on_r24_cancel_full(move ||{
        let Some(app)=weak.upgrade() else {return;};
        let result=if busy(&app) {Err("Wait until the current operation finishes.".into())}else{r24::cancel_full()};
        apply(&app,result);
    });
    let weak=app.as_weak();
    let timer=Timer::default();
    timer.start(TimerMode::Repeated,Duration::from_secs(1),move ||{
        let Some(app)=weak.upgrade() else {return;};
        if app.global::<GuiState>().get_active_tab()==ActiveTab::Settings {
            refresh(&app);
        }
    });
    timer
}
