use std::fs;
use std::path::Path;

use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};

use crate::data::config_path;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum Operation {
    #[default]
    Move,
    Copy,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize, uniffi::Enum)]
#[serde(rename_all = "snake_case")]
pub enum ConflictPolicy {
    #[default]
    Ask,
    Replace,
    KeepBoth,
}

#[derive(Debug, Clone, Serialize, Deserialize, uniffi::Record)]
pub struct Config {
    #[serde(default)]
    pub default_op: Operation,
    #[serde(default)]
    pub conflict: ConflictPolicy,
    #[serde(default = "default_auto_clear")]
    pub auto_clear: bool,
    #[serde(default = "default_history_limit")]
    pub history_limit: u32,
}

fn default_auto_clear() -> bool {
    true
}

fn default_history_limit() -> u32 {
    500
}

impl Default for Config {
    fn default() -> Self {
        Self {
            default_op: Operation::default(),
            conflict: ConflictPolicy::default(),
            auto_clear: default_auto_clear(),
            history_limit: default_history_limit(),
        }
    }
}

impl Config {
    pub fn load() -> Result<Self> {
        let path = config_path()?;
        Self::load_from(&path)
    }

    pub fn load_from(path: &Path) -> Result<Self> {
        if !path.exists() {
            let cfg = Self::default();
            cfg.save_to(path)?;
            return Ok(cfg);
        }
        let bytes = fs::read(path).with_context(|| format!("read config {}", path.display()))?;
        let cfg: Self = serde_json::from_slice(&bytes)
            .with_context(|| format!("parse config {}", path.display()))?;
        Ok(cfg)
    }

    pub fn save(&self) -> Result<()> {
        self.save_to(&config_path()?)
    }

    pub fn save_to(&self, path: &Path) -> Result<()> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)
                .with_context(|| format!("create config dir {}", parent.display()))?;
        }
        let bytes = serde_json::to_vec_pretty(self)?;
        fs::write(path, bytes).with_context(|| format!("write config {}", path.display()))?;
        Ok(())
    }
}
