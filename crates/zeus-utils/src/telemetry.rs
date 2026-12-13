//! Zero-dependency telemetry ring buffers, session network byte accumulators,
//! and multi-condition sustained alert engine for System Monitor, Network & Alerts.

pub const HISTORY_CAPACITY: usize = 60;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub enum TelemetryChannel {
    Cpu = 0,
    Gpu = 1,
    Memory = 2,
    Temperature = 3,
    FanRpm = 4,
    NetDown = 5,
    NetUp = 6,
}

impl TelemetryChannel {
    pub fn from_i32(raw: i32) -> Option<Self> {
        match raw {
            0 => Some(Self::Cpu),
            1 => Some(Self::Gpu),
            2 => Some(Self::Memory),
            3 => Some(Self::Temperature),
            4 => Some(Self::FanRpm),
            5 => Some(Self::NetDown),
            6 => Some(Self::NetUp),
            _ => None,
        }
    }
}

#[derive(Debug, Clone)]
struct Ring60 {
    buf: [f64; HISTORY_CAPACITY],
    head: usize,
    len: usize,
}

impl Default for Ring60 {
    fn default() -> Self {
        Self {
            buf: [0.0; HISTORY_CAPACITY],
            head: 0,
            len: 0,
        }
    }
}

impl Ring60 {
    fn push(&mut self, value: f64) {
        if !value.is_finite() {
            return;
        }
        self.buf[self.head] = value;
        self.head = (self.head + 1) % HISTORY_CAPACITY;
        if self.len < HISTORY_CAPACITY {
            self.len += 1;
        }
    }

    fn clear(&mut self) {
        self.head = 0;
        self.len = 0;
    }

    fn copy_oldest_first(&self, out: &mut [f64]) -> usize {
        let count = self.len.min(out.len());
        if count == 0 {
            return 0;
        }
        let start = if self.len == HISTORY_CAPACITY {
            (self.head + (HISTORY_CAPACITY - count)) % HISTORY_CAPACITY
        } else {
            self.len - count
        };
        for (i, slot) in out.iter_mut().take(count).enumerate() {
            *slot = self.buf[(start + i) % HISTORY_CAPACITY];
        }
        count
    }
}

#[derive(Debug, Default)]
pub struct TelemetryRing {
    cpu: Ring60,
    gpu: Ring60,
    memory: Ring60,
    temp: Ring60,
    fan_rpm: Ring60,
    net_down: Ring60,
    net_up: Ring60,
    session_down_bytes: u64,
    session_up_bytes: u64,
}

impl TelemetryRing {
    pub fn push_sample(
        &mut self,
        cpu_pct: f64,
        gpu_pct: f64,
        mem_pct: f64,
        temp_c: f64,
        fan_rpm: f64,
        net_down_bps: f64,
        net_up_bps: f64,
        delta_down_bytes: u64,
        delta_up_bytes: u64,
    ) {
        if cpu_pct.is_finite() && cpu_pct >= 0.0 {
            self.cpu.push(cpu_pct.clamp(0.0, 100.0));
        }
        if gpu_pct.is_finite() && gpu_pct >= 0.0 {
            self.gpu.push(gpu_pct.clamp(0.0, 100.0));
        }
        if mem_pct.is_finite() && mem_pct >= 0.0 {
            self.memory.push(mem_pct.clamp(0.0, 100.0));
        }
        if temp_c.is_finite() && temp_c >= 0.0 {
            self.temp.push(temp_c.clamp(0.0, 130.0));
        }
        if fan_rpm.is_finite() && fan_rpm >= 0.0 {
            self.fan_rpm.push(fan_rpm.clamp(0.0, 15_000.0));
        }
        if net_down_bps.is_finite() && net_down_bps >= 0.0 {
            self.net_down.push(net_down_bps.max(0.0));
        }
        if net_up_bps.is_finite() && net_up_bps >= 0.0 {
            self.net_up.push(net_up_bps.max(0.0));
        }
        self.session_down_bytes = self.session_down_bytes.saturating_add(delta_down_bytes);
        self.session_up_bytes = self.session_up_bytes.saturating_add(delta_up_bytes);
    }

    pub fn copy_history(&self, channel: TelemetryChannel, out: &mut [f64]) -> usize {
        let ring = match channel {
            TelemetryChannel::Cpu => &self.cpu,
            TelemetryChannel::Gpu => &self.gpu,
            TelemetryChannel::Memory => &self.memory,
            TelemetryChannel::Temperature => &self.temp,
            TelemetryChannel::FanRpm => &self.fan_rpm,
            TelemetryChannel::NetDown => &self.net_down,
            TelemetryChannel::NetUp => &self.net_up,
        };
        ring.copy_oldest_first(out)
    }

    pub fn session_down_bytes(&self) -> u64 {
        self.session_down_bytes
    }

    pub fn session_up_bytes(&self) -> u64 {
        self.session_up_bytes
    }

    pub fn reset_session(&mut self) {
        self.session_down_bytes = 0;
        self.session_up_bytes = 0;
    }

    pub fn clear_all(&mut self) {
        self.cpu.clear();
        self.gpu.clear();
        self.memory.clear();
        self.temp.clear();
        self.fan_rpm.clear();
        self.net_down.clear();
        self.net_up.clear();
        self.reset_session();
    }
}

// MARK: Multi-Condition Sustained Alert Engine

pub const ALERT_BIT_HIGH_CPU: u32 = 1 << 0;
pub const ALERT_BIT_HIGH_GPU: u32 = 1 << 1;
pub const ALERT_BIT_HIGH_FAN: u32 = 1 << 2;
pub const ALERT_BIT_HIGH_THERMAL: u32 = 1 << 3;
pub const ALERT_BIT_NETWORK_OFFLINE: u32 = 1 << 4;
pub const ALERT_BIT_HIGH_MEMORY_PRESSURE: u32 = 1 << 5;
pub const ALERT_BIT_LOW_DISK_SPACE: u32 = 1 << 6;

const ALERT_COUNT: usize = 7;

#[derive(Debug, Clone, Copy)]
pub struct AlertThresholds {
    pub cpu_percent: f64,
    pub gpu_percent: f64,
    pub fan_rpm: f64,
    pub temp_c: f64,
    pub memory_percent: f64,
    pub disk_low_bytes: u64,
    pub cooldown_s: f64,
    pub sustained_samples: u32,
}

impl Default for AlertThresholds {
    fn default() -> Self {
        Self {
            cpu_percent: 92.0,
            gpu_percent: 92.0,
            fan_rpm: 5200.0,
            temp_c: 95.0,
            memory_percent: 90.0,
            disk_low_bytes: 10 * 1_073_741_824, // 10 GiB
            cooldown_s: 300.0,
            sustained_samples: 3,
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct AlertSample {
    /// Negative means unavailable.
    pub cpu_percent: f64,
    pub gpu_percent: f64,
    pub fan_rpm: f64,
    pub temp_c: f64,
    pub memory_percent: f64,
    /// Darwin `kern.memorystatus_vm_pressure_level`: 1 normal, 2 warn, 4 critical, 0 unknown.
    pub memory_pressure_level: i32,
    /// Valid whenever `disk_total_bytes > 0` (0 free bytes on a non-zero volume means 100% full).
    pub disk_free_bytes: u64,
    pub disk_total_bytes: u64,
    pub network_online: bool,
}

#[derive(Debug, Clone)]
pub struct AlertEngine {
    thresholds: AlertThresholds,
    streaks: [u32; ALERT_COUNT],
    last_fired: [Option<f64>; ALERT_COUNT],
    was_online: bool,
}

impl Default for AlertEngine {
    fn default() -> Self {
        Self {
            thresholds: AlertThresholds::default(),
            streaks: [0; ALERT_COUNT],
            last_fired: [None; ALERT_COUNT],
            was_online: true,
        }
    }
}

impl AlertEngine {
    pub fn reset(&mut self) {
        self.streaks = [0; ALERT_COUNT];
        self.last_fired = [None; ALERT_COUNT];
        self.was_online = true;
    }

    pub fn set_thresholds(&mut self, t: AlertThresholds) {
        self.thresholds = AlertThresholds {
            cpu_percent: if t.cpu_percent.is_finite() { t.cpu_percent.clamp(50.0, 100.0) } else { 92.0 },
            gpu_percent: if t.gpu_percent.is_finite() { t.gpu_percent.clamp(50.0, 100.0) } else { 92.0 },
            fan_rpm: if t.fan_rpm.is_finite() { t.fan_rpm.clamp(1500.0, 10_000.0) } else { 5200.0 },
            temp_c: if t.temp_c.is_finite() { t.temp_c.clamp(65.0, 110.0) } else { 95.0 },
            memory_percent: if t.memory_percent.is_finite() { t.memory_percent.clamp(60.0, 99.0) } else { 90.0 },
            disk_low_bytes: t.disk_low_bytes,
            cooldown_s: if t.cooldown_s.is_finite() { t.cooldown_s.clamp(10.0, 3600.0) } else { 300.0 },
            sustained_samples: t.sustained_samples.max(1),
        };
    }

    /// Evaluates one telemetry sample at monotonic timestamp `now_s` and returns a bitmask
    /// of newly fired alerts (`ALERT_BIT_*`).
    pub fn evaluate(&mut self, sample: AlertSample, enabled: bool, now_s: f64) -> u32 {
        if !enabled || !now_s.is_finite() {
            self.streaks = [0; ALERT_COUNT];
            return 0;
        }
        let prev_online = self.was_online;
        self.was_online = sample.network_online;

        let mut fired_mask: u32 = 0;
        let sustained = self.thresholds.sustained_samples;

        let checks: [(usize, u32, bool); 6] = [
            (
                0,
                ALERT_BIT_HIGH_CPU,
                sample.cpu_percent.is_finite()
                    && sample.cpu_percent >= 0.0
                    && sample.cpu_percent >= self.thresholds.cpu_percent,
            ),
            (
                1,
                ALERT_BIT_HIGH_GPU,
                sample.gpu_percent.is_finite()
                    && sample.gpu_percent >= 0.0
                    && sample.gpu_percent >= self.thresholds.gpu_percent,
            ),
            (
                2,
                ALERT_BIT_HIGH_FAN,
                sample.fan_rpm.is_finite()
                    && sample.fan_rpm >= 0.0
                    && sample.fan_rpm >= self.thresholds.fan_rpm,
            ),
            (
                3,
                ALERT_BIT_HIGH_THERMAL,
                sample.temp_c.is_finite()
                    && sample.temp_c >= 0.0
                    && sample.temp_c >= self.thresholds.temp_c,
            ),
            (
                5,
                ALERT_BIT_HIGH_MEMORY_PRESSURE,
                sample.memory_pressure_level >= 4
                    || (sample.memory_percent.is_finite()
                        && sample.memory_percent >= 0.0
                        && sample.memory_percent >= self.thresholds.memory_percent),
            ),
            (
                6,
                ALERT_BIT_LOW_DISK_SPACE,
                self.thresholds.disk_low_bytes > 0
                    && sample.disk_total_bytes > 0
                    && sample.disk_free_bytes <= self.thresholds.disk_low_bytes,
            ),
        ];

        for (idx, bit, exceeded) in checks {
            if exceeded {
                self.streaks[idx] = self.streaks[idx].saturating_add(1);
                if self.streaks[idx] >= sustained && self.can_fire(idx, now_s) {
                    self.last_fired[idx] = Some(now_s);
                    fired_mask |= bit;
                }
            } else {
                self.streaks[idx] = 0;
            }
        }

        if prev_online && !sample.network_online && self.can_fire(4, now_s) {
            self.last_fired[4] = Some(now_s);
            fired_mask |= ALERT_BIT_NETWORK_OFFLINE;
        }

        fired_mask
    }

    fn can_fire(&self, idx: usize, now_s: f64) -> bool {
        match self.last_fired[idx] {
            None => true,
            Some(prev) => {
                if !prev.is_finite() || now_s < prev {
                    return true;
                }
                let elapsed = now_s - prev;
                !elapsed.is_finite() || elapsed >= self.thresholds.cooldown_s
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn telemetry_ring_wraps_cleanly_and_accumulates_session_bytes() {
        let mut ring = TelemetryRing::default();
        for i in 0..80 {
            ring.push_sample(i as f64, 10.0, 50.0, 60.0, 2000.0, 1000.0, 500.0, 1024, 512);
        }
        let mut out = [0.0; 60];
        let n = ring.copy_history(TelemetryChannel::Cpu, &mut out);
        assert_eq!(n, 60);
        assert_eq!(out[0], 20.0);
        assert_eq!(out[59], 79.0);
        assert_eq!(ring.session_down_bytes(), 80 * 1024);
        assert_eq!(ring.session_up_bytes(), 80 * 512);
        ring.reset_session();
        assert_eq!(ring.session_down_bytes(), 0);
        assert_eq!(ring.session_up_bytes(), 0);
    }

    #[test]
    fn alert_engine_tracks_memory_pressure_low_disk_and_cooldowns() {
        let mut engine = AlertEngine::default();
        engine.set_thresholds(AlertThresholds {
            cpu_percent: 90.0,
            gpu_percent: 90.0,
            fan_rpm: 5000.0,
            temp_c: 92.0,
            memory_percent: 88.0,
            disk_low_bytes: 5 * 1_073_741_824,
            cooldown_s: 120.0,
            sustained_samples: 2,
        });

        let stressed = AlertSample {
            cpu_percent: 95.0,
            gpu_percent: 20.0,
            fan_rpm: 3000.0,
            temp_c: 70.0,
            memory_percent: 91.0,
            memory_pressure_level: 2,
            disk_free_bytes: 4 * 1_073_741_824,
            disk_total_bytes: 500 * 1_073_741_824,
            network_online: true,
        };

        // First sample builds streak (sustained == 2).
        assert_eq!(engine.evaluate(stressed, true, 10.0), 0);
        // Second sample fires CPU, Memory, and Low Disk together.
        let mask = engine.evaluate(stressed, true, 12.0);
        assert_ne!(mask & ALERT_BIT_HIGH_CPU, 0);
        assert_ne!(mask & ALERT_BIT_HIGH_MEMORY_PRESSURE, 0);
        assert_ne!(mask & ALERT_BIT_LOW_DISK_SPACE, 0);
        assert_eq!(mask & ALERT_BIT_HIGH_GPU, 0);

        // Cooldown suppresses immediate re-fire.
        assert_eq!(engine.evaluate(stressed, true, 50.0), 0);

        // Network drop fires immediately on edge transition.
        let mut offline = stressed;
        offline.network_online = false;
        let net_mask = engine.evaluate(offline, true, 55.0);
        assert_eq!(net_mask, ALERT_BIT_NETWORK_OFFLINE);
        // Staying offline does not spam.
        assert_eq!(engine.evaluate(offline, true, 60.0), 0);

        // After cooldown elapses, sustained alerts can fire again.
        let again = engine.evaluate(offline, true, 200.0);
        assert_ne!(again & ALERT_BIT_HIGH_CPU, 0);
    }

    #[test]
    fn disabled_or_nan_samples_never_trigger_alerts() {
        let mut engine = AlertEngine::default();
        let bad = AlertSample {
            cpu_percent: f64::NAN,
            gpu_percent: f64::INFINITY,
            fan_rpm: -1.0,
            temp_c: f64::NAN,
            memory_percent: f64::NAN,
            memory_pressure_level: 0,
            disk_free_bytes: 0,
            disk_total_bytes: 0,
            network_online: true,
        };
        assert_eq!(engine.evaluate(bad, true, 1.0), 0);
        assert_eq!(engine.evaluate(bad, true, 2.0), 0);
        assert_eq!(engine.evaluate(bad, false, 3.0), 0);
    }
}
