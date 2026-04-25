use std::fs;
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};

use crate::data::state_path;

/// Shared drawer state — the list of staged file paths.
/// Persisted to `~/.config/drawwer/state.json` per spec §5.5.
#[derive(Debug, Clone, Default, Serialize, Deserialize, uniffi::Record)]
pub struct DrawerState {
    #[serde(default)]
    pub paths: Vec<String>,
}

impl DrawerState {
    pub fn load() -> Result<Self> {
        let path = state_path()?;
        Self::load_from(&path)
    }

    pub fn load_from(path: &Path) -> Result<Self> {
        if !path.exists() {
            return Ok(Self::default());
        }
        let bytes = fs::read(path).with_context(|| format!("read state {}", path.display()))?;
        let s: Self = serde_json::from_slice(&bytes)
            .with_context(|| format!("parse state {}", path.display()))?;
        Ok(s)
    }

    pub fn save(&self) -> Result<()> {
        self.save_to(&state_path()?)
    }

    pub fn save_to(&self, path: &Path) -> Result<()> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)
                .with_context(|| format!("create state dir {}", parent.display()))?;
        }
        let bytes = serde_json::to_vec_pretty(self)?;
        fs::write(path, bytes).with_context(|| format!("write state {}", path.display()))?;
        Ok(())
    }

    /// Append a path if not already present. Returns `true` if added.
    pub fn add(&mut self, path: PathBuf) -> bool {
        let s = path.to_string_lossy().into_owned();
        if self.paths.iter().any(|p| p == &s) {
            return false;
        }
        self.paths.push(s);
        true
    }

    pub fn remove(&mut self, path: &Path) -> bool {
        let s = path.to_string_lossy();
        let before = self.paths.len();
        self.paths.retain(|p| p != s.as_ref());
        self.paths.len() != before
    }

    pub fn clear(&mut self) {
        self.paths.clear();
    }

    pub fn is_empty(&self) -> bool {
        self.paths.is_empty()
    }

    pub fn iter_paths(&self) -> impl Iterator<Item = PathBuf> + '_ {
        self.paths.iter().map(PathBuf::from)
    }
}
