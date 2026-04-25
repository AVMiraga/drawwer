pub mod config;
pub mod data;
pub mod errors;
pub mod history;
pub mod staging;
pub mod state;

use std::path::PathBuf;

use anyhow::Result;

pub use crate::config::{Config, ConflictPolicy, Operation};
pub use crate::data::{config_dir, config_path, data_dir, history_path, state_path};
pub use crate::errors::DrawwerError;
pub use crate::history::HistoryEntry;
pub use crate::staging::engine::{StageResult, StagingEngine};
pub use crate::staging::{
    ConflictResolution, CopyStrategy, MoveStrategy, StageOutcome, StagingStrategy,
};
pub use crate::state::DrawerState;

uniffi::setup_scaffolding!();

// ── FFI-safe error ─────────────────────────────────────────────────────────

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum FfiError {
    #[error("{msg}")]
    DrawwerError { msg: String },
}

impl From<anyhow::Error> for FfiError {
    fn from(e: anyhow::Error) -> Self {
        FfiError::DrawwerError { msg: e.to_string() }
    }
}

// ── FFI-safe report (PathBuf → String) ────────────────────────────────────

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiStagingReport {
    pub operation: Operation,
    pub source: String,
    pub destination: String,
}

/// FFI-safe variant of `StageResult` — uniffi enum with named-field variants.
#[derive(Debug, Clone, uniffi::Enum)]
pub enum FfiStageResult {
    Done {
        report: FfiStagingReport,
    },
    NeedsResolution {
        source: String,
        proposed_dest: String,
        keep_both_alt: String,
    },
}

// ── Internal helpers ────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StagingReport {
    pub operation: Operation,
    pub source: PathBuf,
    pub destination: PathBuf,
}

impl From<StageOutcome> for StagingReport {
    fn from(o: StageOutcome) -> Self {
        Self {
            operation: o.operation,
            source: o.source,
            destination: o.destination,
        }
    }
}

impl From<StagingReport> for FfiStagingReport {
    fn from(r: StagingReport) -> Self {
        Self {
            operation: r.operation,
            source: r.source.to_string_lossy().into_owned(),
            destination: r.destination.to_string_lossy().into_owned(),
        }
    }
}

impl From<StageOutcome> for FfiStagingReport {
    fn from(o: StageOutcome) -> Self {
        StagingReport::from(o).into()
    }
}

pub fn run_staging(source_path: String, dest_path: String) -> Result<StagingReport> {
    let config = Config::load()?;
    run_staging_with(&config, source_path, dest_path)
}

pub fn run_staging_with(
    config: &Config,
    source_path: String,
    dest_path: String,
) -> Result<StagingReport> {
    let engine = StagingEngine::from_config(config);
    let source = PathBuf::from(source_path);
    let dest = PathBuf::from(dest_path);
    let outcome = engine.run(&source, &dest)?;
    Ok(outcome.into())
}

pub fn run_staging_op(
    op: Operation,
    source_path: String,
    dest_path: String,
) -> Result<StagingReport> {
    let engine = StagingEngine::with_operation(op);
    let source = PathBuf::from(source_path);
    let dest = PathBuf::from(dest_path);
    let outcome = engine.run(&source, &dest)?;
    Ok(outcome.into())
}

// ── Exported FFI functions ─────────────────────────────────────────────────

/// Stage using the user's saved config (default operation).
/// Errors when destination exists — prefer `ffi_run_staging_with_policy`.
#[uniffi::export]
pub fn ffi_run_staging(
    source_path: String,
    dest_path: String,
) -> std::result::Result<FfiStagingReport, FfiError> {
    let report = run_staging(source_path, dest_path)?;
    Ok(report.into())
}

/// Stage using an explicit operation (Move or Copy).
/// Errors when destination exists — prefer `ffi_run_staging_op_with_policy`.
#[uniffi::export]
pub fn ffi_run_staging_op(
    op: Operation,
    source_path: String,
    dest_path: String,
) -> std::result::Result<FfiStagingReport, FfiError> {
    let report = run_staging_op(op, source_path, dest_path)?;
    Ok(report.into())
}

/// Apply a conflict policy. Returns `NeedsResolution` when `policy = Ask`
/// and the destination is occupied. On success, history is appended.
#[uniffi::export]
pub fn ffi_run_staging_op_with_policy(
    op: Operation,
    source_path: String,
    dest_path: String,
    policy: ConflictPolicy,
) -> std::result::Result<FfiStageResult, FfiError> {
    let engine = StagingEngine::with_operation(op);
    let source = PathBuf::from(&source_path);
    let dest = PathBuf::from(&dest_path);
    let result = engine.run_with_policy(&source, &dest, policy)?;
    Ok(map_stage_result(result))
}

/// Caller-supplied resolution after a `NeedsResolution` response.
/// Returns `None` if the user cancelled.
#[uniffi::export]
pub fn ffi_run_staging_resolved(
    op: Operation,
    source_path: String,
    proposed_dest: String,
    resolution: ConflictResolution,
) -> std::result::Result<Option<FfiStagingReport>, FfiError> {
    let engine = StagingEngine::with_operation(op);
    let source = PathBuf::from(&source_path);
    let proposed = PathBuf::from(&proposed_dest);
    let outcome = engine.run_resolved(&source, &proposed, resolution)?;
    if let Some(out) = outcome {
        let entry = HistoryEntry::from_outcome(&out);
        history::append(&entry).ok();
        Ok(Some(out.into()))
    } else {
        Ok(None)
    }
}

fn map_stage_result(r: StageResult) -> FfiStageResult {
    match r {
        StageResult::Done(out) => {
            let entry = HistoryEntry::from_outcome(&out);
            history::append(&entry).ok();
            FfiStageResult::Done {
                report: out.into(),
            }
        }
        StageResult::NeedsResolution {
            source,
            proposed_dest,
            keep_both_alt,
        } => FfiStageResult::NeedsResolution {
            source: source.to_string_lossy().into_owned(),
            proposed_dest: proposed_dest.to_string_lossy().into_owned(),
            keep_both_alt: keep_both_alt.to_string_lossy().into_owned(),
        },
    }
}

/// Load config from disk (creates default if missing).
#[uniffi::export]
pub fn ffi_load_config() -> std::result::Result<Config, FfiError> {
    Ok(Config::load()?)
}

/// Persist config to disk.
#[uniffi::export]
pub fn ffi_save_config(config: Config) -> std::result::Result<(), FfiError> {
    Ok(config.save()?)
}

// ── History FFI ────────────────────────────────────────────────────────────

#[uniffi::export]
pub fn ffi_history_recent(limit: u32) -> std::result::Result<Vec<HistoryEntry>, FfiError> {
    Ok(history::recent(limit as usize)?)
}

#[uniffi::export]
pub fn ffi_history_pop_last() -> std::result::Result<Option<HistoryEntry>, FfiError> {
    Ok(history::pop_last()?)
}

#[uniffi::export]
pub fn ffi_history_undo(entry: HistoryEntry) -> std::result::Result<(), FfiError> {
    Ok(history::undo(&entry)?)
}

#[uniffi::export]
pub fn ffi_history_truncate(limit: u32) -> std::result::Result<(), FfiError> {
    Ok(history::truncate(limit as usize)?)
}

// ── Drawer state FFI ───────────────────────────────────────────────────────

#[uniffi::export]
pub fn ffi_state_load() -> std::result::Result<DrawerState, FfiError> {
    Ok(DrawerState::load()?)
}

#[uniffi::export]
pub fn ffi_state_save(state: DrawerState) -> std::result::Result<(), FfiError> {
    Ok(state.save()?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_config_dir() {
        let cfg = Config::load().unwrap();
        println!("{cfg:?}");
    }
}
