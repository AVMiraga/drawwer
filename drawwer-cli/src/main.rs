mod cli;

use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use anyhow::{Context, Result, anyhow, bail};
use clap::Parser;
use drawwer_core::{
    Config, ConflictPolicy, ConflictResolution, DrawerState, HistoryEntry, Operation, StageOutcome,
    StageResult, StagingEngine, history,
};

use crate::cli::{Cli, Commands, ConfigAction, ConfigKey};

fn main() -> ExitCode {
    let cli = Cli::parse();
    match run(cli) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("error: {e:#}");
            ExitCode::FAILURE
        }
    }
}

fn run(cli: Cli) -> Result<()> {
    let mut config = Config::load()?;
    if cli.prefercopy {
        config.default_op = Operation::Copy;
    } else if cli.prefermove {
        config.default_op = Operation::Move;
    }

    match cli.command {
        Commands::Add { paths } => cmd_add(paths),
        Commands::List => cmd_list(),
        Commands::Move { dest } => cmd_deliver(&dest, Operation::Move, &config),
        Commands::Copy { dest } => cmd_deliver(&dest, Operation::Copy, &config),
        Commands::Deliver { dest } => cmd_deliver(&dest, config.default_op, &config),
        Commands::Clear => cmd_clear(),
        Commands::History { limit } => cmd_history(limit),
        Commands::Undo => cmd_undo(),
        Commands::Config { action } => cmd_config(action),
    }
}

fn cmd_add(paths: Vec<PathBuf>) -> Result<()> {
    let mut state = DrawerState::load()?;
    let mut added = 0usize;
    let mut skipped = 0usize;

    for raw in paths {
        let abs = absolutize(&raw)?;
        if !abs.exists() {
            eprintln!("skip: {} (not found)", abs.display());
            skipped += 1;
            continue;
        }
        if state.add(abs.clone()) {
            println!("staged: {}", abs.display());
            added += 1;
        } else {
            eprintln!("skip: {} (already staged)", abs.display());
            skipped += 1;
        }
    }

    state.save()?;
    println!("{} added, {} skipped, {} total", added, skipped, state.paths.len());
    Ok(())
}

fn cmd_list() -> Result<()> {
    let state = DrawerState::load()?;
    if state.is_empty() {
        println!("(drawer empty)");
        return Ok(());
    }
    for p in &state.paths {
        println!("{p}");
    }
    Ok(())
}

fn cmd_clear() -> Result<()> {
    let mut state = DrawerState::load()?;
    let n = state.paths.len();
    state.clear();
    state.save()?;
    println!("cleared {} entries", n);
    Ok(())
}

fn cmd_deliver(dest: &Path, op: Operation, config: &Config) -> Result<()> {
    let mut state = DrawerState::load()?;
    if state.is_empty() {
        bail!("drawer empty — nothing to deliver");
    }

    let dest_abs = absolutize(dest)?;
    if !dest_abs.exists() {
        bail!("destination does not exist: {}", dest_abs.display());
    }
    if !dest_abs.is_dir() {
        bail!("destination must be a directory: {}", dest_abs.display());
    }

    let engine = StagingEngine::with_operation(op);
    let label = match op {
        Operation::Move => "moved",
        Operation::Copy => "copied",
    };

    let mut delivered: Vec<(PathBuf, PathBuf)> = Vec::new();
    let mut failed: Vec<(PathBuf, String)> = Vec::new();
    let mut cancelled: Vec<PathBuf> = Vec::new();

    let sources: Vec<PathBuf> = state.iter_paths().collect();
    for src in sources {
        match deliver_one(&engine, &src, &dest_abs, config.conflict, label) {
            Ok(Some(out)) => delivered.push((src, out.destination)),
            Ok(None) => {
                eprintln!("cancel: {}", src.display());
                cancelled.push(src);
            }
            Err(e) => {
                eprintln!("fail: {} ({:#})", src.display(), e);
                failed.push((src, format!("{e:#}")));
            }
        }
    }

    // Drawer post-delivery rules:
    //   auto_clear = true   → remove every delivered entry
    //   auto_clear = false  + Move → repoint entry to the new destination
    //                       + Copy → keep original (file still exists at src)
    if !delivered.is_empty() {
        let mut changed = false;
        for (src, dest) in &delivered {
            if config.auto_clear {
                state.remove(src);
                changed = true;
            } else if op == Operation::Move {
                state.remove(src);
                state.add(dest.clone());
                changed = true;
            }
        }
        if changed {
            state.save()?;
        }
    }

    // Trim the history log to configured limit.
    history::truncate(config.history_limit as usize).ok();

    if !failed.is_empty() {
        bail!(
            "{} delivered, {} cancelled, {} failed",
            delivered.len(),
            cancelled.len(),
            failed.len()
        );
    }

    Ok(())
}

fn deliver_one(
    engine: &StagingEngine,
    src: &Path,
    dest_dir: &Path,
    policy: ConflictPolicy,
    label: &str,
) -> Result<Option<StageOutcome>> {
    let result = engine.run_with_policy(src, dest_dir, policy)?;
    match result {
        StageResult::Done(out) => {
            println!(
                "{label}: {} -> {}",
                out.source.display(),
                out.destination.display()
            );
            history::append(&HistoryEntry::from_outcome(&out)).ok();
            Ok(Some(out))
        }
        StageResult::NeedsResolution {
            source,
            proposed_dest,
            keep_both_alt,
        } => {
            let resolution = prompt_conflict(&proposed_dest, &keep_both_alt)?;
            match engine.run_resolved(&source, &proposed_dest, resolution)? {
                Some(out) => {
                    println!(
                        "{label}: {} -> {}",
                        out.source.display(),
                        out.destination.display()
                    );
                    history::append(&HistoryEntry::from_outcome(&out)).ok();
                    Ok(Some(out))
                }
                None => Ok(None),
            }
        }
    }
}

fn prompt_conflict(proposed: &Path, keep_both_alt: &Path) -> Result<ConflictResolution> {
    eprintln!("\nconflict: \"{}\" already exists", proposed.display());
    eprintln!("  [r]eplace   — overwrite the existing file");
    eprintln!(
        "  [k]eep both — write to \"{}\"",
        keep_both_alt.display()
    );
    eprintln!("  [c]ancel    — skip this file");

    loop {
        eprint!("choose [r/k/c]: ");
        io::stderr().flush().ok();
        let mut buf = String::new();
        io::stdin()
            .read_line(&mut buf)
            .context("read stdin for conflict resolution")?;
        let choice = buf.trim().to_ascii_lowercase();
        match choice.as_str() {
            "r" | "replace" => return Ok(ConflictResolution::Replace),
            "k" | "keep" | "keepboth" | "keep_both" | "keep both" => {
                return Ok(ConflictResolution::KeepBoth);
            }
            "c" | "cancel" | "" => return Ok(ConflictResolution::Cancel),
            _ => eprintln!("unknown choice: {choice:?}"),
        }
    }
}

fn cmd_history(limit: usize) -> Result<()> {
    let entries = history::recent(limit)?;
    if entries.is_empty() {
        println!("(no history)");
        return Ok(());
    }
    for e in entries {
        let op = match e.operation {
            Operation::Move => "move",
            Operation::Copy => "copy",
        };
        println!(
            "{}\t{}\t{} -> {}",
            format_ts(e.timestamp),
            op,
            e.source,
            e.destination
        );
    }
    Ok(())
}

fn cmd_undo() -> Result<()> {
    let Some(entry) = history::pop_last()? else {
        bail!("no history to undo");
    };
    history::undo(&entry).with_context(|| {
        format!(
            "undo {:?}: {} -> {}",
            entry.operation, entry.source, entry.destination
        )
    })?;
    println!(
        "undone: {:?} {} -> {}",
        entry.operation, entry.source, entry.destination
    );
    Ok(())
}

fn cmd_config(action: ConfigAction) -> Result<()> {
    match action {
        ConfigAction::Show => {
            let cfg = Config::load()?;
            let json = serde_json::to_string_pretty(&cfg)?;
            println!("{json}");
            Ok(())
        }
        ConfigAction::Set { key, value } => {
            let mut cfg = Config::load()?;
            apply_config_set(&mut cfg, key, &value)?;
            cfg.save()?;
            println!("config updated");
            Ok(())
        }
    }
}

fn apply_config_set(cfg: &mut Config, key: ConfigKey, value: &str) -> Result<()> {
    match key {
        ConfigKey::DefaultOp => {
            cfg.default_op = match value.to_ascii_lowercase().as_str() {
                "move" => Operation::Move,
                "copy" => Operation::Copy,
                other => bail!("invalid default_op: {other} (expected move|copy)"),
            };
        }
        ConfigKey::Conflict => {
            cfg.conflict = match value.to_ascii_lowercase().as_str() {
                "ask" => ConflictPolicy::Ask,
                "replace" => ConflictPolicy::Replace,
                "keep_both" | "keepboth" => ConflictPolicy::KeepBoth,
                other => bail!("invalid conflict: {other} (expected ask|replace|keep_both)"),
            };
        }
        ConfigKey::AutoClear => {
            cfg.auto_clear = match value.to_ascii_lowercase().as_str() {
                "true" | "1" | "yes" => true,
                "false" | "0" | "no" => false,
                other => bail!("invalid auto_clear: {other} (expected true|false)"),
            };
        }
        ConfigKey::HistoryLimit => {
            cfg.history_limit = value
                .parse::<u32>()
                .with_context(|| format!("invalid history_limit: {value}"))?;
        }
    }
    Ok(())
}

fn absolutize(p: &Path) -> Result<PathBuf> {
    if p.is_absolute() {
        return Ok(p.to_path_buf());
    }
    let cwd = std::env::current_dir().map_err(|e| anyhow!("cwd: {e}"))?;
    Ok(cwd.join(p))
}

fn format_ts(unix: u64) -> String {
    // Bare ISO-ish timestamp without pulling in chrono — seconds since epoch
    // is enough for chronological ordering. Format with `date -r` only if needed.
    use std::time::{Duration, UNIX_EPOCH};
    let _ = UNIX_EPOCH + Duration::from_secs(unix);
    unix.to_string()
}
