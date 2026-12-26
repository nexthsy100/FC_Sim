//! The match clock and the period lengths it runs against.
//!
//! FC_Sim league fixtures use the standard 45-minute halves in both Debug
//! and Release builds. This is simulated match time, not wall-clock waiting.

pub const MATCH_HALF_TIME_MS: u64 = 45 * 60 * 1000;

pub const MATCH_TIME_MS: u64 = MATCH_HALF_TIME_MS * 2;

/// One of the two standard 15-minute extra-time periods.
pub const MATCH_EXTRA_TIME_MS: u64 = 15 * 60 * 1000;

pub struct MatchTime {
    pub time: u64,
}

impl Default for MatchTime {
    fn default() -> Self {
        Self::new()
    }
}

impl MatchTime {
    pub fn new() -> Self {
        MatchTime { time: 0 }
    }

    #[inline]
    pub fn increment(&mut self, val: u64) -> u64 {
        self.time += val;
        self.time
    }
}


#[cfg(test)]
mod tests {
    use super::{MATCH_EXTRA_TIME_MS, MATCH_HALF_TIME_MS, MATCH_TIME_MS};

    #[test]
    fn league_match_clock_is_ninety_simulated_minutes() {
        assert_eq!(MATCH_HALF_TIME_MS, 45 * 60 * 1000);
        assert_eq!(MATCH_TIME_MS, 90 * 60 * 1000);
        assert_eq!(MATCH_EXTRA_TIME_MS, 15 * 60 * 1000);
    }
}
