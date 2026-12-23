//! Optional WDDM priority hints for idle, individually committed textures.
//! The frame thread is the only writer of device priorities.

use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::*};
use std::sync::{Arc, Mutex, OnceLock, Weak};
use std::time::Instant;

use windows::Win32::Graphics::Direct3D12::*;
use windows::core::Interface;

use super::HostTexture;

const IDLE_MS: u64 = 60_000;
const FAST_IDLE_MS: u64 = 2_500;
const FAST_NEVER_DRAWN_MS: u64 = 5_000;
const SWEEP_MS: u64 = 5_000;
const FAST_SWEEP_MS: u64 = 500;
const BATCH: usize = 512;

#[inline]
pub(crate) fn idle_low() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_RESIDENCY_IDLE_LOW").is_ok_and(|s| s.trim() == "1"))
}

/// `VODKA_FAST_VRAM_EVICT=1` (opt-in, default off): lower off-screen textures
/// to `MINIMUM` priority after 2.5s (swept every 0.5s), pin hot frame/RT heaps
/// at `HIGH` priority, and accelerate texture-heap hole compaction under
/// pressure.
#[inline]
pub(crate) fn fast_evict() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("VODKA_FAST_VRAM_EVICT").is_ok_and(|s| s.trim() == "1"))
}

#[inline]
fn idle_ms() -> u64 {
    if fast_evict() { FAST_IDLE_MS } else { IDLE_MS }
}

#[inline]
fn sweep_ms() -> u64 {
    if fast_evict() { FAST_SWEEP_MS } else { SWEEP_MS }
}

/// Pin a hot `ID3D12Heap` (never a placed `ID3D12Resource`) at `HIGH` WDDM
/// residency priority when `VODKA_FAST_VRAM_EVICT=1` is enabled.
pub(crate) fn pin_heap_high(device: &ID3D12Device, heap: &ID3D12Heap) {
    if !fast_evict() {
        return;
    }
    if let Ok(dev1) = device.cast::<ID3D12Device1>()
        && let Ok(pageable) = heap.cast::<ID3D12Pageable>()
    {
        let objects = [Some(pageable)];
        let priorities = [D3D12_RESIDENCY_PRIORITY_HIGH];
        // SAFETY: single valid heap pageable and matching priority pointer.
        let _ = unsafe { dev1.SetResidencyPriority(1, objects.as_ptr(), priorities.as_ptr()) };
    }
}

pub(super) fn eligible(committed: bool, flags: u32, rest: Option<u32>) -> bool {
    committed && flags & 7 == 0 && rest.is_none()
}

static RAISE: Mutex<VecDeque<Weak<HostTexture>>> = Mutex::new(VecDeque::new());
static RAISE_PENDING: AtomicBool = AtomicBool::new(false);
static LOWERED: AtomicU64 = AtomicU64::new(0);
static RAISED: AtomicU64 = AtomicU64::new(0);
static MAX_US: AtomicU64 = AtomicU64::new(0);

pub(crate) fn priority_counts() -> [u64; 3] {
    [
        LOWERED.load(Relaxed),
        RAISED.load(Relaxed),
        MAX_US.load(Relaxed),
    ]
}

// Use the host's coarse clock on recording threads, without the frame bits.
pub(super) fn now_ms() -> u64 {
    (crate::host::moment() & 0xffff_ffff) * 100
}

pub(super) fn initial_drawn_ms() -> u64 {
    if fast_evict() { now_ms() } else { 0 }
}

impl HostTexture {
    #[inline]
    pub(crate) fn note_drawn(self: &Arc<Self>) {
        if !self.idle_ok || !idle_low() {
            return;
        }
        let now = now_ms();
        if self.drawn.load(Relaxed) < now {
            self.drawn.fetch_max(now, SeqCst);
        }
        if !self.noted.load(Relaxed) {
            self.noted.store(true, Release);
        }
        if self.low.load(SeqCst) && self.low.swap(false, SeqCst) {
            // Never keep an unused texture alive just to restore priority.
            let mut queue = RAISE.lock().unwrap_or_else(|e| e.into_inner());
            queue.push_back(Arc::downgrade(self));
            RAISE_PENDING.store(true, Release);
        }
    }

    fn mark_idle(&self, now: u64) -> bool {
        if !self.idle_ok || self.low.load(Relaxed) {
            return false;
        }
        let noted = self.noted.load(Acquire);
        if !noted && !fast_evict() {
            return false;
        }
        let last = self.drawn.load(SeqCst);
        let threshold = if noted { idle_ms() } else { FAST_NEVER_DRAWN_MS };
        if now.saturating_sub(last) < threshold {
            return false;
        }
        // Close the race with note_drawn: either its stamp is visible on
        // recheck or it observes low and schedules a raise for the next tick.
        self.low.store(true, SeqCst);
        if self.drawn.load(SeqCst) != last {
            self.low.store(false, SeqCst);
            return false;
        }
        true
    }
}

fn set_priority(batch: &[Arc<HostTexture>], priority: D3D12_RESIDENCY_PRIORITY) -> bool {
    let Some(host) = crate::host::host() else {
        return false;
    };
    let Ok(device) = host.device.cast::<ID3D12Device1>() else {
        return false;
    };
    let objects: Result<Vec<_>, _> = batch
        .iter()
        .map(|copy| {
            debug_assert!(copy.idle_ok);
            copy.texture.cast::<ID3D12Pageable>().map(Some)
        })
        .collect();
    let Ok(objects) = objects else { return false };
    let priorities = vec![priority; objects.len()];
    let start = Instant::now();
    // SAFETY: each entry owns a committed allocation, held for the call.
    // The two arrays have matching lengths and contain no null objects.
    let result = unsafe {
        device.SetResidencyPriority(objects.len() as u32, objects.as_ptr(), priorities.as_ptr())
    };
    MAX_US.fetch_max(start.elapsed().as_micros() as u64, Relaxed);
    if let Err(error) = result {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| tracing::warn!(%error, "idle texture priority update failed"));
        return false;
    }
    true
}

fn raise_pending() {
    let pending: Vec<_> = {
        let mut queue = RAISE.lock().unwrap_or_else(|e| e.into_inner());
        let count = queue.len().min(BATCH);
        let pending = queue.drain(..count).collect();
        RAISE_PENDING.store(!queue.is_empty(), Release);
        pending
    };
    let raised: Vec<_> = pending.iter().filter_map(Weak::upgrade).collect();
    if raised.is_empty() {
        return;
    }
    if set_priority(&raised, D3D12_RESIDENCY_PRIORITY_NORMAL) {
        RAISED.fetch_add(raised.len() as u64, Relaxed);
    } else {
        let mut queue = RAISE.lock().unwrap_or_else(|e| e.into_inner());
        queue.extend(pending);
        RAISE_PENDING.store(true, Release);
    }
}

fn lower_idle(now: u64) {
    let batch: Vec<_> = {
        // Every object leaves this table before its host copy is taken.
        // Clone only Arcs under the lock. Even QueryInterface runs outside.
        let all = super::textures();
        all.objects
            .iter()
            .filter_map(|&at| {
                let (copy, _) = super::resource(at as crate::object::This).host.made.get()?;
                copy.mark_idle(now).then(|| copy.clone())
            })
            .take(BATCH)
            .collect()
    };
    if batch.is_empty() {
        return;
    }
    let priority = if fast_evict() {
        D3D12_RESIDENCY_PRIORITY_MINIMUM
    } else {
        D3D12_RESIDENCY_PRIORITY_LOW
    };
    if set_priority(&batch, priority) {
        LOWERED.fetch_add(batch.len() as u64, Relaxed);
    } else {
        for copy in batch {
            copy.low.store(false, SeqCst);
        }
    }
}

/// Called only when opted in. Serialize overlapping frame starts without
/// holding a mutex across a driver call or making a second thread wait.
pub(crate) fn residency_tick() {
    static ACTIVE: AtomicBool = AtomicBool::new(false);
    static LAST: AtomicU64 = AtomicU64::new(0);
    let now = now_ms();
    let sweep = sweep_ms();
    if !RAISE_PENDING.load(Acquire) && now.saturating_sub(LAST.load(Relaxed)) < sweep {
        return;
    }
    if ACTIVE.swap(true, Acquire) {
        return;
    }
    if RAISE_PENDING.load(Acquire) {
        raise_pending();
    } else if now.saturating_sub(LAST.load(Relaxed)) >= sweep {
        LAST.store(now, Relaxed);
        lower_idle(now);
    }
    ACTIVE.store(false, Release);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_committed_read_only_title_copies_are_eligible() {
        assert!(eligible(true, 0, None));
        assert!(!eligible(false, 0, None));
        for flags in 1..=7 {
            assert!(!eligible(true, flags, None));
        }
        assert!(!eligible(true, 0, Some(0)));
    }

    #[test]
    fn default_off_skips_stamps() {
        if crate::descriptor::stage::run_isolated_with(
            "resource::idle::tests::default_off_skips_stamps",
            |cmd| {
                cmd.env_remove("LARP_RESIDENCY_IDLE_LOW");
            },
        ) {
            return;
        }
        assert!(!idle_low());
        let memory = Box::new([0u8; 256]);
        let owner = super::super::placed_unmap_tests::anchor(memory.as_ptr() as u64);
        let copy = super::super::host_copy(owner.get()).unwrap();
        assert!(copy.idle_ok);
        copy.note_drawn();
        assert!(!copy.noted.load(Relaxed));
        assert_eq!(copy.drawn.load(Relaxed), 0);
        assert_eq!(priority_counts(), [0; 3]);
    }

    #[test]
    fn only_noted_idle_copies_lower_and_next_use_raises_once() {
        if crate::descriptor::stage::run_isolated_with(
            "resource::idle::tests::only_noted_idle_copies_lower_and_next_use_raises_once",
            |cmd| {
                cmd.env("LARP_RESIDENCY_IDLE_LOW", "1");
            },
        ) {
            return;
        }
        let memory = Box::new([0u8; 256]);
        let at = memory.as_ptr() as u64;
        let owner = super::super::placed_unmap_tests::anchor(at);
        let copy = super::super::host_copy(owner.get()).unwrap();
        assert!(copy.idle_ok);
        let placed =
            super::super::texture_at_table(at, &super::super::placed_unmap_tests::DESC).unwrap();
        let synthetic = super::super::host_copy(placed.get().unwrap()).unwrap();
        assert!(!synthetic.idle_ok);
        synthetic.note_drawn();
        assert!(!synthetic.noted.load(Relaxed));
        lower_idle(IDLE_MS);
        assert!(!copy.low.load(Relaxed));
        copy.note_drawn();
        let last = copy.drawn.load(Relaxed);
        lower_idle(last + IDLE_MS - 1);
        assert!(!copy.low.load(Relaxed));
        lower_idle(last + IDLE_MS);
        assert!(copy.low.load(Relaxed));
        lower_idle(last + IDLE_MS);
        assert_eq!(LOWERED.load(Relaxed), 1);
        copy.note_drawn();
        copy.note_drawn();
        assert!(RAISE_PENDING.load(Acquire));
        assert!(!copy.low.load(Relaxed));
        residency_tick();
        assert!(!RAISE_PENDING.load(Acquire));
        assert_eq!(RAISED.load(Relaxed), 1);
    }

    #[test]
    fn fast_evict_lowers_never_drawn_and_raises_on_use() {
        if crate::descriptor::stage::run_isolated_with(
            "resource::idle::tests::fast_evict_lowers_never_drawn_and_raises_on_use",
            |cmd| {
                cmd.env("LARP_RESIDENCY_IDLE_LOW", "1");
                cmd.env("VODKA_FAST_VRAM_EVICT", "1");
            },
        ) {
            return;
        }
        assert!(fast_evict());
        let memory = Box::new([0u8; 256]);
        let owner = super::super::placed_unmap_tests::anchor(memory.as_ptr() as u64);
        let copy = super::super::host_copy(owner.get()).unwrap();
        assert!(copy.idle_ok);
        assert!(!copy.noted.load(Relaxed));
        let created = copy.drawn.load(Relaxed);
        lower_idle(created + FAST_NEVER_DRAWN_MS - 1);
        assert!(!copy.low.load(Relaxed));
        lower_idle(created + FAST_NEVER_DRAWN_MS);
        assert!(copy.low.load(Relaxed));
        assert_eq!(LOWERED.load(Relaxed), 1);
        copy.note_drawn();
        assert!(RAISE_PENDING.load(Acquire));
        assert!(!copy.low.load(Relaxed));
        residency_tick();
        assert!(!RAISE_PENDING.load(Acquire));
        assert_eq!(RAISED.load(Relaxed), 1);
    }
}
