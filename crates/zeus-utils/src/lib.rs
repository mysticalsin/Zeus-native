//! Zero-dependency Rust utility engine linked into Zeus via `libzeus_visual.a`.
//!
//! Pure deterministic state machines, real-time input DSP, window layout geometry,
//! and C-ABI entrypoints. Nothing here calls macOS private APIs, spawns processes,
//! touches the network, or allocates inside hot `CGEventTap` callbacks.

pub mod agents;
pub mod calc;
pub mod emoji;
pub mod fans;
pub mod ffi;
pub mod input;
pub mod scanner;
pub mod telemetry;
pub mod url;
pub mod windows;

#[cfg(test)]
mod fuzz_tests;
