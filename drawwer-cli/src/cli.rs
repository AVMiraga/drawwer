use clap::{Parser, Subcommand, ValueEnum};
use std::path::PathBuf;

#[derive(Parser, Debug)]
#[command(name = "drawwer", version, about = "drawwer CLI — file staging utility", long_about = None)]
pub struct Cli {
    /// Override default operation to copy for this invocation.
    #[arg(long = "prefercopy", global = true, conflicts_with = "prefermove")]
    pub prefercopy: bool,

    /// Override default operation to move for this invocation.
    #[arg(long = "prefermove", global = true, conflicts_with = "prefercopy")]
    pub prefermove: bool,

    /// Custom config file path.
    #[arg(short, long, value_name = "FILE", global = true)]
    pub config: Option<PathBuf>,

    #[command(subcommand)]
    pub command: Commands,
}

#[derive(Subcommand, Debug)]
pub enum Commands {
    /// Stage one or more files or directories in the drawer.
    Add {
        #[arg(required = true, value_name = "PATH")]
        paths: Vec<PathBuf>,
    },

    /// Print all currently staged file paths.
    List,

    /// Move all staged files to <DEST>. Clears the drawer on success.
    Move {
        #[arg(value_name = "DEST")]
        dest: PathBuf,
    },

    /// Copy all staged files to <DEST>. Clears the drawer on success.
    Copy {
        #[arg(value_name = "DEST")]
        dest: PathBuf,
    },

    /// Move or copy all staged files based on configured default.
    Deliver {
        #[arg(value_name = "DEST")]
        dest: PathBuf,
    },

    /// Remove all staged files from the drawer (does not delete from disk).
    Clear,

    /// Print the last N operations from the history log.
    History {
        #[arg(long, default_value_t = 20)]
        limit: usize,
    },

    /// Reverse the most recent operation from the current session.
    Undo,

    /// Configuration commands.
    Config {
        #[command(subcommand)]
        action: ConfigAction,
    },
}

#[derive(Subcommand, Debug)]
pub enum ConfigAction {
    /// Set a configuration value.
    Set {
        #[arg(value_name = "KEY")]
        key: ConfigKey,
        #[arg(value_name = "VALUE")]
        value: String,
    },
    /// Print current configuration.
    Show,
}

#[derive(Copy, Clone, Debug, ValueEnum)]
pub enum ConfigKey {
    #[value(name = "default_op", alias = "default-op")]
    DefaultOp,
    #[value(name = "conflict")]
    Conflict,
    #[value(name = "auto_clear", alias = "auto-clear")]
    AutoClear,
    #[value(name = "history_limit", alias = "history-limit")]
    HistoryLimit,
}
