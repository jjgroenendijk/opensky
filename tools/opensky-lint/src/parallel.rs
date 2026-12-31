//! Spreads work over the cores.

use std::sync::atomic::{AtomicUsize, Ordering};

/// Runs `work` on every item, on all cores, and keeps the order. A thread takes the next few
/// items when it is done, so a slow core does not hold up the rest.
pub fn parallel<'t, T: Sync, R: Send>(items: &'t [T], work: impl Fn(&'t T) -> R + Sync) -> Vec<R> {
    in_steps::<32, T, (), R>(items, |(), item| work(item))
}

/// The same for a few large items.
pub fn each_in_parallel<'t, T: Sync, R: Send>(
    items: &'t [T],
    work: impl Fn(&'t T) -> R + Sync,
) -> Vec<R> {
    in_steps::<1, T, (), R>(items, |(), item| work(item))
}

/// The same with something that each thread keeps between items, such as a buffer.
pub fn with_buffer<'t, T: Sync, B: Default, R: Send>(
    items: &'t [T],
    work: impl Fn(&mut B, &'t T) -> R + Sync,
) -> Vec<R> {
    in_steps::<32, T, B, R>(items, work)
}

fn in_steps<'t, const STEP: usize, T: Sync, B: Default, R: Send>(
    items: &'t [T],
    work: impl Fn(&mut B, &'t T) -> R + Sync,
) -> Vec<R> {
    let threads = std::thread::available_parallelism().map_or(4, usize::from);
    let threads = threads.min(items.len().div_ceil(STEP));
    let (next, work) = (AtomicUsize::new(0), &work);
    let run = || {
        let mut buffer = B::default();
        let mut done = Vec::new();
        loop {
            let start = next.fetch_add(STEP, Ordering::Relaxed);
            let Some(some) = items.get(start..items.len().min(start + STEP)) else {
                return done;
            };
            if some.is_empty() {
                return done;
            }
            done.push((start, some.iter().map(|item| work(&mut buffer, item)).collect::<Vec<_>>()));
        }
    };
    let mut parts: Vec<(usize, Vec<R>)> = Vec::new();
    std::thread::scope(|scope| {
        let mut running = Vec::with_capacity(threads);
        running.resize_with(threads, || scope.spawn(run));
        for thread in running {
            parts.extend(thread.join().expect("a worker panicked"));
        }
    });
    parts.sort_unstable_by_key(|(start, _)| *start);
    parts.into_iter().flat_map(|(_, part)| part).collect()
}
