use std::path::PathBuf;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum ViceFixError {
    #[error("I/O error at {path}: {source}")]
    Io {
        path: PathBuf,
        #[source]
        source: std::io::Error,
    },

    #[error("JSON error: {0}")]
    Json(#[from] serde_json::Error),

    #[error("ZIP archive error: {0}")]
    Zip(#[from] zip::result::ZipError),

    #[error("HTTP error: {0}")]
    Http(#[from] reqwest::Error),

    #[error("Invalid GTA VI installation: {0}")]
    InvalidGame(String),

    #[error("Port error: {0}")]
    Port(String),

    #[error("Dependency error: {0}")]
    Dependency(String),

    #[error("GTA VI or a PC port is currently running ({0}). Please close the game before modifying VicePlus files.")]
    GameRunning(String),

    #[error("Checksum mismatch for {file}: expected {expected}, got {actual}")]
    ChecksumMismatch {
        file: String,
        expected: String,
        actual: String,
    },

    #[error("Operation failed: {0}")]
    Other(String),
}

pub type Result<T> = std::result::Result<T, ViceFixError>;

pub fn io_err(path: impl Into<PathBuf>, source: std::io::Error) -> ViceFixError {
    ViceFixError::Io {
        path: path.into(),
        source,
    }
}
