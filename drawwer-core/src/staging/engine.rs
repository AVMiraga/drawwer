use std::path::{Path, PathBuf};

use anyhow::Result;

use crate::config::{Config, ConflictPolicy, Operation};
use crate::errors::DrawwerError;
use crate::staging::{
    ConflictResolution, StageOutcome, StagingStrategy, remove_tree, strategy_for, unique_alt,
};

pub struct StagingEngine {
    strategy: Box<dyn StagingStrategy>,
}

/// Outcome of a policy-driven stage attempt.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StageResult {
    Done(StageOutcome),
    /// Destination occupied and policy is `Ask`. Caller must choose a
    /// `ConflictResolution` and re-invoke `run_resolved`.
    NeedsResolution {
        source: PathBuf,
        proposed_dest: PathBuf,
        keep_both_alt: PathBuf,
    },
}

impl StagingEngine {
    pub fn from_config(config: &Config) -> Self {
        Self::with_operation(config.default_op)
    }

    pub fn with_operation(op: Operation) -> Self {
        Self {
            strategy: strategy_for(op),
        }
    }

    pub fn operation(&self) -> Operation {
        self.strategy.operation()
    }

    /// Legacy entry point. Errors when destination already exists.
    pub fn run(&self, source: &Path, dest: &Path) -> Result<StageOutcome> {
        let final_dest = resolve_dest(source, dest)?;
        if final_dest.exists() {
            return Err(DrawwerError::DestExists(final_dest).into());
        }
        self.strategy.stage(source, &final_dest)
    }

    /// Apply a conflict policy. Returns `NeedsResolution` when policy is
    /// `Ask` and the destination is occupied — the caller is expected to
    /// prompt the user and call `run_resolved`.
    pub fn run_with_policy(
        &self,
        source: &Path,
        dest: &Path,
        policy: ConflictPolicy,
    ) -> Result<StageResult> {
        let proposed = resolve_dest(source, dest)?;
        if !proposed.exists() {
            return Ok(StageResult::Done(self.strategy.stage(source, &proposed)?));
        }
        match policy {
            ConflictPolicy::Replace => {
                remove_tree(&proposed)?;
                Ok(StageResult::Done(self.strategy.stage(source, &proposed)?))
            }
            ConflictPolicy::KeepBoth => {
                let alt = unique_alt(&proposed);
                Ok(StageResult::Done(self.strategy.stage(source, &alt)?))
            }
            ConflictPolicy::Ask => {
                let alt = unique_alt(&proposed);
                Ok(StageResult::NeedsResolution {
                    source: source.to_path_buf(),
                    proposed_dest: proposed,
                    keep_both_alt: alt,
                })
            }
        }
    }

    /// Continuation of `run_with_policy` after the user picked a resolution.
    /// Returns `Ok(None)` if the user cancelled.
    pub fn run_resolved(
        &self,
        source: &Path,
        proposed_dest: &Path,
        resolution: ConflictResolution,
    ) -> Result<Option<StageOutcome>> {
        match resolution {
            ConflictResolution::Cancel => Ok(None),
            ConflictResolution::Replace => {
                if proposed_dest.exists() {
                    remove_tree(proposed_dest)?;
                }
                Ok(Some(self.strategy.stage(source, proposed_dest)?))
            }
            ConflictResolution::KeepBoth => {
                let alt = unique_alt(proposed_dest);
                Ok(Some(self.strategy.stage(source, &alt)?))
            }
        }
    }
}

fn resolve_dest(source: &Path, dest: &Path) -> Result<PathBuf> {
    if dest.is_dir() {
        let name = source
            .file_name()
            .ok_or_else(|| DrawwerError::NoFileName(source.to_path_buf()))?;
        Ok(dest.join(name))
    } else {
        Ok(dest.to_path_buf())
    }
}
