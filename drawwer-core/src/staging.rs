pub mod engine;

use std::ffi::OsString;
use std::fs;
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};

use crate::config::Operation;
use crate::errors::DrawwerError;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StageOutcome {
    pub operation: Operation,
    pub source: PathBuf,
    pub destination: PathBuf,
}

pub trait StagingStrategy: Send + Sync {
    fn operation(&self) -> Operation;

    /// Execute on a final, conflict-resolved destination path.
    /// Caller is responsible for ensuring `dest` does not already exist
    /// (or has been intentionally cleared by the caller's conflict policy).
    fn stage(&self, source: &Path, dest: &Path) -> Result<StageOutcome>;
}

/// Source/parent-only validation — does NOT check whether dest exists.
/// Conflict resolution belongs to the engine layer.
pub(crate) fn validate_source(source: &Path, dest: &Path) -> Result<()> {
    if !source.exists() {
        return Err(DrawwerError::SourceMissing(source.to_path_buf()).into());
    }
    if let Some(parent) = dest.parent()
        && !parent.as_os_str().is_empty()
        && !parent.exists()
    {
        return Err(DrawwerError::DestParentMissing(parent.to_path_buf()).into());
    }
    Ok(())
}

pub struct MoveStrategy;

impl StagingStrategy for MoveStrategy {
    fn operation(&self) -> Operation {
        Operation::Move
    }

    fn stage(&self, source: &Path, dest: &Path) -> Result<StageOutcome> {
        validate_source(source, dest)?;

        match fs::rename(source, dest) {
            Ok(()) => {}
            Err(e) if is_cross_device(&e) => {
                copy_tree(source, dest)?;
                remove_tree(source)?;
            }
            Err(e) => {
                copy_tree(source, dest)?;
                remove_tree(source)?;

                let msg = format!("rename {} -> {}: {}", source.display(), dest.display(), e);

                return Err(e).context(msg);
            }
        }

        Ok(StageOutcome {
            operation: Operation::Move,
            source: source.to_path_buf(),
            destination: dest.to_path_buf(),
        })
    }
}

pub struct CopyStrategy;

impl StagingStrategy for CopyStrategy {
    fn operation(&self) -> Operation {
        Operation::Copy
    }

    fn stage(&self, source: &Path, dest: &Path) -> Result<StageOutcome> {
        validate_source(source, dest)?;
        copy_tree(source, dest)?;
        Ok(StageOutcome {
            operation: Operation::Copy,
            source: source.to_path_buf(),
            destination: dest.to_path_buf(),
        })
    }
}

pub fn strategy_for(op: Operation) -> Box<dyn StagingStrategy> {
    match op {
        Operation::Move => Box::new(MoveStrategy),
        Operation::Copy => Box::new(CopyStrategy),
    }
}

fn is_cross_device(e: &std::io::Error) -> bool {
    matches!(e.raw_os_error(), Some(18))
}

pub(crate) fn copy_tree(source: &Path, dest: &Path) -> Result<()> {
    let meta =
        fs::symlink_metadata(source).with_context(|| format!("stat {}", source.display()))?;
    let ty = meta.file_type();

    if ty.is_file() {
        fs::copy(source, dest)
            .with_context(|| format!("copy {} -> {}", source.display(), dest.display()))?;
        return Ok(());
    }

    if ty.is_dir() {
        fs::create_dir_all(dest).with_context(|| format!("mkdir {}", dest.display()))?;
        for entry in
            fs::read_dir(source).with_context(|| format!("read_dir {}", source.display()))?
        {
            let entry = entry?;
            let child_src = entry.path();
            let child_dest = dest.join(entry.file_name());
            copy_tree(&child_src, &child_dest)?;
        }
        return Ok(());
    }

    if ty.is_symlink() {
        let target =
            fs::read_link(source).with_context(|| format!("readlink {}", source.display()))?;
        std::os::unix::fs::symlink(target, dest)
            .with_context(|| format!("symlink {}", dest.display()))?;
        return Ok(());
    }

    Err(anyhow::anyhow!(
        "unsupported file type at {}",
        source.display()
    ))
}

pub(crate) fn remove_tree(path: &Path) -> Result<()> {
    let meta = fs::symlink_metadata(path).with_context(|| format!("stat {}", path.display()))?;
    if meta.file_type().is_dir() {
        fs::remove_dir_all(path).with_context(|| format!("rm -r {}", path.display()))?;
    } else {
        fs::remove_file(path).with_context(|| format!("rm {}", path.display()))?;
    }
    Ok(())
}

/// Pick a non-conflicting alternative path by appending ` (N)` before the extension.
/// e.g. `report.pdf` -> `report (1).pdf`, `report (1).pdf` -> `report (2).pdf`.
pub fn unique_alt(target: &Path) -> PathBuf {
    if !target.exists() {
        return target.to_path_buf();
    }

    let parent = target.parent().unwrap_or_else(|| Path::new(""));
    let stem = target
        .file_stem()
        .map(|s| s.to_os_string())
        .unwrap_or_else(|| OsString::from("file"));
    let ext = target.extension().map(|e| e.to_os_string());

    for i in 1..u32::MAX {
        let mut name = stem.clone();
        name.push(format!(" ({i})"));
        if let Some(ref e) = ext {
            name.push(".");
            name.push(e);
        }
        let candidate = parent.join(name);
        if !candidate.exists() {
            return candidate;
        }
    }
    target.to_path_buf()
}

/// One-time conflict resolution chosen by the user.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum ConflictResolution {
    Replace,
    KeepBoth,
    Cancel,
}
