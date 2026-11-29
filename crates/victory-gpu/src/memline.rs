//! Where the memory is, one line every 10 s, in every build: the process,
//! the card as the system counts it, and what this crate holds alive by
//! kind. A pool that only grows over a long play shows here (diagnostics
//! builds have the long memory lines of `copystat` besides).

use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

const EVERY_MS: u64 = 10_000;

/// The title's allocations through `XMemAlloc` (victory-hle's `xmem`): the
/// blocks of the host heap alive and their bytes, then the 32-bit
/// reservations alive and the bytes of those made since the start (their
/// frees name no size). The process's committed memory less these is ours,
/// the driver's and the title's other memory.
static TITLE_ALLOCS: [AtomicU64; 4] = [const { AtomicU64::new(0) }; 4];

/// `XMemAllocDefault` / `XMemFreeDefault` (victory-hle): `low` for a 32-bit
/// reservation, `add` for an allocation; `bytes` 0 when not known.
pub fn title_allocation(low: bool, add: bool, bytes: usize) {
    let (n, b) = if low { (2, 3) } else { (0, 1) };
    if add {
        TITLE_ALLOCS[n].fetch_add(1, Relaxed);
        TITLE_ALLOCS[b].fetch_add(bytes as u64, Relaxed);
    } else {
        let _ = TITLE_ALLOCS[n].fetch_update(Relaxed, Relaxed, |v| Some(v.saturating_sub(1)));
        if !low {
            let _ = TITLE_ALLOCS[b].fetch_update(Relaxed, Relaxed, |v| Some(v.saturating_sub(bytes as u64)));
        }
    }
}

/// Logs the line if 10 s went by since the last one (the first call logs).
pub(crate) fn line() {
    static LAST: AtomicU64 = AtomicU64::new(u64::MAX);
    let now = crate::host::now_ms();
    let last = LAST.load(Relaxed);
    if last != u64::MAX && now.saturating_sub(last) < EVERY_MS {
        return;
    }
    LAST.store(now, Relaxed);
    let mb = |v: u64| v >> 20;
    let (working, private) = process_memory();
    let card = crate::host::host().and_then(|h| h.video_memory()).unwrap_or_default();
    let textures = [0, 1].map(|i| crate::resource::HOST_TEXTURES[i].load(Relaxed));
    let filled = [0, 1].map(|i| crate::resource::KINDS[i].load(Relaxed));
    let gone = [0, 1, 2, 3].map(|i| crate::resource::TARGETS_GONE[i].load(Relaxed));
    let copies = crate::shadow::live();
    let exact = crate::shadow::exact_memory();
    let [blocks, staging] = crate::pool::memory();
    let alive = [1, 2, 3, 4, 6, 7].map(|i| crate::host::ALIVE[i].load(Relaxed));
    let title = [0, 1, 2, 3].map(|i| TITLE_ALLOCS[i].load(Relaxed));
    let walk = [0, 1, 2, 3, 4, 5, 6].map(|i| crate::resource::TARGETS_WALK[i].load(Relaxed));
    let looks = crate::shadow::exact_looks();
    let objects = crate::resource::texture_objects();
    tracing::info!(
        "memory: process {} MB in RAM, {} MB committed; the card {} MB in use of a budget of {} MB, the PC's memory \
         shared with it {} MB; host textures {} alive {} MB, of them the title fills {} ({} MB) and the host draws \
         into or writes {} ({} MB); render targets let go as dead since the start: {} unmapped {} MB, {} drawn over \
         {} MB; host copies of title memory {} alive {} MB; copies of single views {} kept {} MB, {} buffers {} MB \
         in their pool; texture blocks {} MB, staging blocks {} MB; lists' scratch {} chunks {} MB ({} spare {} MB), \
         other upload buffers {} {} MB",
        mb(working),
        mb(private),
        mb(card[1]),
        mb(card[0]),
        mb(card[3]),
        textures[0],
        mb(textures[1]),
        filled[0],
        mb(filled[1]),
        textures[0].saturating_sub(filled[0]),
        mb(textures[1].saturating_sub(filled[1])),
        gone[0],
        mb(gone[1]),
        gone[2],
        mb(gone[3]),
        copies[0],
        mb(copies[1]),
        exact[0],
        mb(exact[1]),
        exact[2],
        mb(exact[3]),
        blocks,
        staging,
        alive[0],
        mb(alive[1]),
        alive[2],
        mb(alive[3]),
        alive[4],
        mb(alive[5]),
    );
    tracing::info!(
        "memory, who holds it: the title's XMemAlloc blocks {} alive {} MB, its 32-bit reservations {} alive ({} MB made \
         since the start); title texture objects {}, placed textures made from views {} (kept for the run); the dead \
         targets' walks {}, the last: {} idle host-written textures, {} of them dead, kept: {} held by a list, {} shown by \
         a slot, {} asked for again, {} without a host copy; copies of single views: {} looks, the last kept {} held by a \
         list, {} shown by a slot, {} asked for lately and let go {}, the next look at {} kept",
        title[0],
        mb(title[1]),
        title[2],
        mb(title[3]),
        objects[0],
        objects[1],
        walk[0],
        walk[1],
        walk[2],
        walk[3],
        walk[4],
        walk[5],
        walk[6],
        looks[0],
        looks[1],
        looks[2],
        looks[3],
        looks[4],
        looks[5],
    );
}

/// The process's memory in bytes: in physical memory, and committed
/// (private bytes).
fn process_memory() -> (u64, u64) {
    use windows_sys::Win32::System::ProcessStatus::{K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
    use windows_sys::Win32::System::Threading::GetCurrentProcess;
    let mut c = PROCESS_MEMORY_COUNTERS { cb: size_of::<PROCESS_MEMORY_COUNTERS>() as u32, ..Default::default() };
    // SAFETY: our own process and a sized structure.
    unsafe { K32GetProcessMemoryInfo(GetCurrentProcess(), &mut c, c.cb) };
    (c.WorkingSetSize as u64, c.PagefileUsage as u64)
}
