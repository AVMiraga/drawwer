use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};

use crate::config::Operation;
use crate::data::history_path;
use crate::staging::StageOutcome;

#[derive(Debug, Clone, Serialize, Deserialize, uniffi::Record)]
pub struct HistoryEntry {
    pub timestamp: u64,
    pub operation: Operation,
    pub source: String,
    pub destination: String,
}

impl HistoryEntry {
    pub fn from_outcome(outcome: &StageOutcome) -> Self {
        Self {
            timestamp: now_unix(),
            operation: outcome.operation,
            source: outcome.source.to_string_lossy().into_owned(),
            destination: outcome.destination.to_string_lossy().into_owned(),
        }
    }
}

fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn ensure_parent(path: &PathBuf) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)
            .with_context(|| format!("create history dir {}", parent.display()))?;
    }
    Ok(())
}

/// Append one entry to the JSONL history log at the default location.
pub fn append(entry: &HistoryEntry) -> Result<()> {
    let path = history_path()?;
    ensure_parent(&path)?;
    let mut file = OpenOptions::new()
        .create(true)
        .append(true)
        .open(&path)
        .with_context(|| format!("open history {}", path.display()))?;
    let line = serde_json::to_string(entry)?;
    writeln!(file, "{line}").with_context(|| format!("write history {}", path.display()))?;
    Ok(())
}

/// Read all entries (oldest → newest). Skips malformed lines.
pub fn read_all() -> Result<Vec<HistoryEntry>> {
    let path = history_path()?;
    if !path.exists() {
        return Ok(Vec::new());
    }
    let file = File::open(&path).with_context(|| format!("open history {}", path.display()))?;
    let reader = BufReader::new(file);
    let mut out = Vec::new();
    for line in reader.lines() {
        let line = line.with_context(|| format!("read history {}", path.display()))?;
        if line.trim().is_empty() {
            continue;
        }
        if let Ok(entry) = serde_json::from_str::<HistoryEntry>(&line) {
            out.push(entry);
        }
    }
    Ok(out)
}

/// Return at most the last `limit` entries (newest last).
pub fn recent(limit: usize) -> Result<Vec<HistoryEntry>> {
    let mut all = read_all()?;
    if all.len() > limit {
        let drop = all.len() - limit;
        all.drain(0..drop);
    }
    Ok(all)
}

/// Remove and return the most recent entry.
pub fn pop_last() -> Result<Option<HistoryEntry>> {
    let mut all = read_all()?;
    let last = all.pop();
    rewrite_all(&all)?;
    Ok(last)
}

/// Trim the log to at most `limit` entries (newest kept).
pub fn truncate(limit: usize) -> Result<()> {
    let all = read_all()?;
    if all.len() <= limit {
        return Ok(());
    }
    let kept = &all[all.len() - limit..];
    rewrite_all(kept)
}

fn rewrite_all(entries: &[HistoryEntry]) -> Result<()> {
    let path = history_path()?;
    ensure_parent(&path)?;
    let mut file =
        File::create(&path).with_context(|| format!("rewrite history {}", path.display()))?;
    for e in entries {
        let line = serde_json::to_string(e)?;
        writeln!(file, "{line}")?;
    }
    Ok(())
}

/// Reverse a recorded operation:
/// - Move: rename destination back to source.
/// - Copy: delete destination.
pub fn undo(entry: &HistoryEntry) -> Result<()> {
    let dest = PathBuf::from(&entry.destination);
    let src = PathBuf::from(&entry.source);
    match entry.operation {
        Operation::Move => {
            if !dest.exists() {
                anyhow::bail!("destination missing — cannot undo: {}", dest.display());
            }
            if src.exists() {
                anyhow::bail!("original source already exists — cannot undo: {}", src.display());
            }
            if let Some(parent) = src.parent()
                && !parent.as_os_str().is_empty()
                && !parent.exists()
            {
                fs::create_dir_all(parent)
                    .with_context(|| format!("recreate {}", parent.display()))?;
            }
            fs::rename(&dest, &src).with_context(|| {
                format!("rename {} -> {}", dest.display(), src.display())
            })?;
        }
        Operation::Copy => {
            if !dest.exists() {
                return Ok(());
            }
            crate::staging::remove_tree(&dest)?;
        }
    }
    Ok(())
}
