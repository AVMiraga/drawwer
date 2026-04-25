use std::path::PathBuf;

use anyhow::Result;
use dirs::home_dir;

use crate::errors::DrawwerError;

/// Config directory: `~/.config/drawwer` on macOS (per spec §5.5),
/// platform config-local dir + `drawwer` elsewhere.
pub fn config_dir() -> Result<PathBuf> {
    #[cfg(target_os = "macos")]
    {
        Ok(home_dir()
            .ok_or(DrawwerError::ConfigDirUnresolved)?
            .join(".config/drawwer"))
    }
    #[cfg(not(target_os = "macos"))]
    {
        let base = dirs::config_local_dir().ok_or(DrawwerError::ConfigDirUnresolved)?;
        Ok(base.join("drawwer"))
    }
}

/// Application data directory: `~/Library/Application Support/drawwer` on macOS
/// (per spec §5.5: settings + history live here), platform data-local dir elsewhere.
pub fn data_dir() -> Result<PathBuf> {
    #[cfg(target_os = "macos")]
    {
        Ok(home_dir()
            .ok_or(DrawwerError::ConfigDirUnresolved)?
            .join("Library/Application Support/drawwer"))
    }
    #[cfg(not(target_os = "macos"))]
    {
        let base = dirs::data_local_dir().ok_or(DrawwerError::ConfigDirUnresolved)?;
        Ok(base.join("drawwer"))
    }
}

pub fn config_path() -> Result<PathBuf> {
    Ok(config_dir()?.join("config.json"))
}

pub fn state_path() -> Result<PathBuf> {
    Ok(config_dir()?.join("state.json"))
}

pub fn history_path() -> Result<PathBuf> {
    Ok(data_dir()?.join("history.jsonl"))
}
