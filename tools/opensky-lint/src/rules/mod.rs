//! One file per rule. A rule reads the shared `Tree` and returns findings; it reads no file
//! itself, so one more rule costs little time.

pub mod missing_import;
pub mod public_import;

use crate::Tree;

pub struct Finding {
    pub path: &'static str,
    pub line: u32,
    pub rule: &'static str,
    pub text: String,
}

/// Every rule that runs. A new rule is a file in this folder and a line here.
pub const RULES: &[fn(&Tree<'static>) -> Vec<Finding>] =
    &[missing_import::check, public_import::check];
