use std::path::PathBuf;

use thiserror::Error;

#[derive(Debug, Error)]
pub enum DrawwerError {
    #[error("config directory could not be resolved")]
    ConfigDirUnresolved,

    #[error("source path does not exist: {0}")]
    SourceMissing(PathBuf),

    #[error("destination parent directory does not exist: {0}")]
    DestParentMissing(PathBuf),

    #[error("destination already exists: {0}")]
    DestExists(PathBuf),

    #[error("source has no file name component: {0}")]
    NoFileName(PathBuf),

    #[error("io error: {0}")]
    Io(#[from] std::io::Error),

    #[error("serde error: {0}")]
    Serde(#[from] serde_json::Error),
}

pub type Result<T> = std::result::Result<T, DrawwerError>;
