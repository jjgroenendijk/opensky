//! Hash tables with a cheap hash. The keys are names from our own source, so the protection
//! of the standard hash against chosen keys is not needed.

use std::hash::{BuildHasherDefault, Hasher};

#[derive(Default, Clone, Copy)]
pub struct Cheap(u64);

impl Cheap {
    const fn mix(&mut self, word: u64) {
        self.0 = (self.0.rotate_left(5) ^ word).wrapping_mul(0x517c_c1b7_2722_0a95);
    }
}

impl Hasher for Cheap {
    fn write(&mut self, bytes: &[u8]) {
        if let Some(last) = bytes.last_chunk::<8>() {
            for chunk in bytes.as_chunks::<8>().0 {
                self.mix(u64::from_le_bytes(*chunk));
            }
            // The last 8 bytes, some of them a second time: cheaper than one by one.
            self.mix(u64::from_le_bytes(*last));
        } else {
            let mut word = [0; 8];
            word[..bytes.len()].copy_from_slice(bytes);
            self.mix(u64::from_le_bytes(word));
        }
    }
    fn write_u8(&mut self, value: u8) {
        self.mix(u64::from(value));
    }
    fn finish(&self) -> u64 {
        // The table reads the top bits, and a multiplication mixes those best.
        self.0 ^ (self.0 >> 32)
    }
}

pub type HashMap<K, V> = std::collections::HashMap<K, V, BuildHasherDefault<Cheap>>;
pub type HashSet<K> = std::collections::HashSet<K, BuildHasherDefault<Cheap>>;
