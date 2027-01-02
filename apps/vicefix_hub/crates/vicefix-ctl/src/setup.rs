//! Offline, one-runner preview installer. All managed paths come from the
//! compiled-in archive. The local receipt can only narrow that set.
use clap::{Parser, ValueEnum};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, BTreeSet},
    env, fs,
    io::{self, Cursor, Read, Write},
    os::windows::fs::MetadataExt,
    path::{Component, Path, PathBuf},
};
use vicefix_core::{
    game::{sha256_file, verify_game_dir},
    installer::{backup_port_saves, ensure_no_game_processes_running, HubPaths},
    ports::{discover_ports, inspect_port, DiscoveredPort},
};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
const PAYLOAD: &[u8] = include!(concat!(env!("OUT_DIR"), "/payload.rs"));
const RECEIPT: &str = ".vicefix-beta.json";
const VERSION: &str = "4.0.0-beta.1";

#[derive(Clone, Copy, ValueEnum, PartialEq)]
enum Action {
    Install,
    Verify,
    Remove,
}

#[derive(Parser)]
#[command(name = "VicePlusSetup", version = VERSION)]
struct Args {
    #[arg(value_enum)]
    action: Option<Action>,
    /// Existing runner folder (or its bin folder).
    #[arg(long)]
    runner: Option<PathBuf>,
    /// GTA VI Game folder. Only read during setup.
    #[arg(long)]
    game: Option<PathBuf>,
    /// Skip confirmation. Requires an explicit action and runner.
    #[arg(long)]
    yes: bool,
}

#[derive(Serialize, Deserialize)]
struct Receipt {
    version: String,
    bundle: String,
    game_dir: String,
    created: BTreeSet<String>,
}

fn ask(prompt: &str) -> Result<String> {
    print!("{prompt}");
    io::stdout().flush()?;
    let mut s = String::new();
    if io::stdin().read_line(&mut s)? == 0 {
        return Err("No input. Cancelled.".into());
    }
    Ok(s.trim().trim_matches('"').trim_matches('\'').to_string())
}

fn supported(root: &Path) -> Result<DiscoveredPort> {
    let root = root
        .canonicalize()
        .map_err(|_| "Runner folder not found. Start the game once with your usual launcher.")?;
    let p = inspect_port(&root).ok_or("Choose an existing Windows runner, not the Game folder.")?;
    if ![
        "larp.exe",
        "larp-znver5.exe",
        "victory.exe",
        "vodka.exe",
        "cnf.exe",
        "larp-more-better.exe",
    ]
    .iter()
    .any(|e| p.bin_dir.join(e).is_file() || p.root_dir.join(e).is_file())
    {
        return Err(
            "No compatible runner executable found. Run the original game once first.".into(),
        );
    }
    if [&p.root_dir, &p.bin_dir]
        .iter()
        .any(|d| d.join("game_scarlett_master.exe").exists() || d.join("levels.rpf").exists())
    {
        return Err("The runner must be separate from the game files.".into());
    }
    check_dir(&p.bin_dir)?;
    Ok(p)
}

fn choose_runner(args: &Args) -> Result<DiscoveredPort> {
    if let Some(root) = &args.runner {
        return supported(root);
    }
    let la = env::var_os("LOCALAPPDATA").map(PathBuf::from);
    let ports: Vec<_> = discover_ports(la.as_deref(), &[])
        .into_iter()
        .filter(|p| p.runner_exe.is_some())
        .collect();
    for (i, p) in ports.iter().enumerate() {
        println!("  {}. {}  {}", i + 1, p.display_name, p.root_dir.display());
    }
    let s = ask(if ports.is_empty() {
        "Paste your runner folder (Enter cancels) > "
    } else {
        "Runner number or folder [1] > "
    })?;
    if let Some(p) = ports.get(if s.is_empty() {
        0
    } else {
        s.parse::<usize>().unwrap_or(0).wrapping_sub(1)
    }) {
        supported(&p.root_dir)
    } else if s.is_empty() {
        Err("Cancelled.".into())
    } else {
        supported(Path::new(&s))
    }
}

fn display_path(path: &Path) -> String {
    let s = path.to_string_lossy();
    s.strip_prefix(r"\\?\").unwrap_or(&s).to_owned()
}

fn check_game(args: &Args, port: &DiscoveredPort) -> Result<String> {
    let mut dirs = vec![];
    if let Some(p) = &args.game {
        dirs.push(p.clone())
    } else {
        for d in [&port.root_dir, &port.bin_dir] {
            if let Ok(t) = fs::read_to_string(d.join("lmb.toml")) {
                for line in t.lines() {
                    if let Some((k, v)) = line.split_once('=') {
                        if matches!(k.trim(), "game_dir" | "game_exe") {
                            let mut path = PathBuf::from(
                                v.trim()
                                    .trim_matches('"')
                                    .trim_matches('\'')
                                    .replace("\\\\", "\\"),
                            );
                            if path.is_file() {
                                path.pop();
                            }
                            dirs.push(path);
                        }
                    }
                }
            }
            if let Ok(t) = fs::read_to_string(d.join("game-dir.txt")) {
                dirs.push(t.trim().trim_matches('"').into())
            }
        }
        if dirs.is_empty() && !args.yes {
            dirs.push(ask("Paste the GTA VI Game folder > ")?.into())
        }
    }
    for d in dirs {
        let v = verify_game_dir(&d);
        if v.valid
            && v.game_dir.join("levels.rpf").is_file()
            && v.game_dir
                .join("data/ttdb/props/ttdb_props_3_3.ttpf")
                .is_file()
        {
            let game = v.game_dir.canonicalize()?;
            if port.bin_dir.starts_with(&game) || game.starts_with(&port.bin_dir) {
                return Err("Use a separate runner outside the game directory.".into());
            }
            println!("  GTA VI 1.0.2.1 verified (read-only)");
            return Ok(display_path(&game));
        }
    }
    Err(
        "Could not verify GTA VI 1.0.2.1. Check the runner's game path or specify --game <folder>."
            .into(),
    )
}

fn check_dir(p: &Path) -> Result<()> {
    let m = fs::symlink_metadata(p)?;
    if !m.is_dir() || m.file_attributes() & 0x400 != 0 {
        return Err(format!("Refusing redirected or invalid folder {}", p.display()).into());
    }
    Ok(())
}

fn target(root: &Path, name: &str) -> Result<PathBuf> {
    let mut p = root.to_owned();
    for part in Path::new(name).components() {
        let Component::Normal(normal) = part else {
            return Err("Unsafe package path".into());
        };
        p.push(normal);
        match fs::symlink_metadata(&p) {
            Ok(m) if m.file_attributes() & 0x400 != 0 => {
                return Err(format!("Refusing redirected path {name}").into())
            }
            Ok(_) => (),
            Err(e) if e.kind() == io::ErrorKind::NotFound => (),
            Err(e) => return Err(e.into()),
        }
    }
    Ok(p)
}

fn digest(bytes: &[u8]) -> String {
    hex::encode(Sha256::digest(bytes))
}
fn read_payload() -> Result<BTreeMap<String, Vec<u8>>> {
    if PAYLOAD.is_empty() {
        return Err("Build the release with tools/beta/package.py first.".into());
    }
    let mut zip = zip::ZipArchive::new(Cursor::new(PAYLOAD))?;
    let mut files = BTreeMap::new();
    for i in 0..zip.len() {
        let mut f = zip.by_index(i)?;
        let name = f.name()?.into_owned();
        if f.enclosed_name().is_none() || f.is_dir() || name.contains(['\\', ':']) {
            return Err("Invalid payload".into());
        }
        let mut bytes = vec![];
        f.read_to_end(&mut bytes)?;
        if files.insert(name, bytes).is_some() {
            return Err("Repeated payload entry".into());
        }
    }
    Ok(files)
}

fn backup(port: &DiscoveredPort) -> Result<()> {
    if !port.saves_dir.try_exists()? {
        return Ok(());
    }
    for d in [
        port.root_dir.join("data"),
        port.data_dir.clone(),
        port.saves_dir.clone(),
    ] {
        check_dir(&d)?;
    }
    if let Some(path) = backup_port_saves(&HubPaths::default_windows()?, port)? {
        let mut zip = zip::ZipArchive::new(fs::File::open(&path)?)?;
        for i in 0..zip.len() {
            let mut f = zip.by_index(i)?;
            let original = port
                .saves_dir
                .join(f.enclosed_name().ok_or("Invalid backup path")?);
            let mut bytes = vec![];
            f.read_to_end(&mut bytes)?;
            if digest(&bytes) != sha256_file(&original)? {
                return Err("Save backup verification failed".into());
            }
        }
        println!("  Verified save backup at {}", path.display());
    }
    Ok(())
}

fn add_file(path: &Path, data: &[u8]) -> Result<()> {
    let parent = path.parent().ok_or("Missing parent folder")?;
    fs::create_dir_all(parent)?;
    let mut tmp = tempfile::NamedTempFile::new_in(parent)?;
    tmp.write_all(data)?;
    tmp.as_file().sync_all()?;
    tmp.persist_noclobber(path)?;
    Ok(())
}

fn run(args: &Args) -> Result<()> {
    println!("\n  VICEPLUS    /    Windows x64    /    {VERSION}\n");
    println!("  Unsigned preview for offline Story Mode. Close the game and launcher.");
    println!("  Before installing, run the original game once and finish first-run setup.\n");
    if args.yes && (args.runner.is_none() || args.action.is_none()) {
        return Err("--yes requires both an action and --runner".into());
    }
    ensure_no_game_processes_running()?;
    let port = choose_runner(args)?;
    let root = &port.bin_dir;
    println!("  Selected {}", display_path(root));
    let stamp = target(root, RECEIPT)?;
    let mut files = read_payload()?;
    let bundle = digest(PAYLOAD);
    let installed = stamp.try_exists()?;
    let mut receipt = if installed {
        let r: Receipt = serde_json::from_slice(&fs::read(&stamp)?)?;
        if r.bundle != bundle
            || r.version != VERSION
            || !r
                .created
                .iter()
                .all(|k| k == "game-dir.txt" || files.contains_key(k))
        {
            return Err("Receipt mismatch. Use the exact installer used for this beta.".into());
        }
        r
    } else {
        Receipt {
            version: VERSION.to_owned(),
            bundle,
            game_dir: String::new(),
            created: BTreeSet::new(),
        }
    };
    let action = if let Some(a) = args.action {
        a
    } else if installed {
        match ask("Already installed. [V]erify, [R]epair missing files or [U]ninstall > ")?
            .to_ascii_lowercase()
            .as_str()
        {
            "r" => Action::Install,
            "u" => Action::Remove,
            "v" | "" => Action::Verify,
            _ => return Ok(()),
        }
    } else {
        Action::Install
    };
    if !installed && action != Action::Install {
        return Err("No beta receipt in this runner.".into());
    }
    if action == Action::Install {
        let game_dir = check_game(args, &port)?;
        if installed && !game_dir.eq_ignore_ascii_case(&receipt.game_dir) {
            return Err("Game moved. Remove this beta first, then reinstall.".into());
        }
        receipt.game_dir = game_dir;
        if root.join(".vicefix-attached.json").try_exists()? || port.has_rgvi_phone {
            return Err("A Hub installation or Real Garages VI owns this runner. Choose a clean runner for the standalone beta.".into());
        }
    }
    // VISE's texture loader does not read lmb.toml. This is a local pointer,
    // never a path embedded by the developer. Keep other installers' files.
    let pointer = target(root, "game-dir.txt")?;
    if receipt.created.contains("game-dir.txt") || (!installed && !pointer.try_exists()?) {
        files.insert(
            "game-dir.txt".to_owned(),
            receipt.game_dir.as_bytes().to_vec(),
        );
    } else if action != Action::Remove {
        let saved = fs::read_to_string(&pointer)?;
        let saved = Path::new(saved.trim().trim_matches('"')).canonicalize()?;
        if !display_path(&saved).eq_ignore_ascii_case(&receipt.game_dir) {
            return Err(
                "Existing game-dir.txt points elsewhere. Check the launcher configuration.".into(),
            );
        }
    }
    let mut change = vec![];
    let mut conflicts = vec![];
    let mut kept = 0usize;
    for (name, data) in &files {
        if action == Action::Remove && !receipt.created.contains(name) {
            continue;
        }
        let dest = target(root, name)?;
        if !dest.try_exists()? {
            match action {
                Action::Install if !installed || receipt.created.contains(name) => {
                    change.push(name.clone())
                }
                Action::Remove => (),
                _ => conflicts.push(format!("Missing {name}")),
            }
        } else if !dest.is_file() {
            conflicts.push(format!("Expected a file at {name}"))
        } else if sha256_file(&dest)? == digest(data) {
            if action == Action::Remove {
                change.push(name.clone())
            }
        } else if name == "vise.ini"
            && !receipt.created.contains(name)
            && data.strip_suffix(b"\r\n[luau]\r\nmax_scripts = 64\r\n")
                == Some(fs::read(&dest)?.as_slice())
        {
            // The stock VISE configuration is compatible. Leave it in place.
            continue;
        } else if action == Action::Remove || (name.ends_with(".ini") && installed) {
            kept += 1;
            println!("  Keeping edited file {name}");
        } else {
            conflicts.push(format!("Different file at {name}"));
        }
    }
    if !conflicts.is_empty() {
        for msg in conflicts.iter().take(6) {
            println!("  {msg}")
        }
        return Err(format!("{} missing or conflicting files. Nothing changed. Use a clean runner or restore the originals first.",conflicts.len()).into());
    }
    if action == Action::Verify || (installed && action == Action::Install && change.is_empty()) {
        println!(
            "  Verified {} files. {} edited settings kept.",
            files.len() - kept,
            kept
        );
        return Ok(());
    }
    let removing = action == Action::Remove;
    let label = if removing { "Remove" } else { "Install" };
    println!(
        "  {label} {} files in this runner. No other runner is selected.",
        change.len()
    );
    if !removing {
        println!("  Includes VISE 1.3.0. Save syncing and automatic VicePlus updates start off.")
    }
    if !args.yes
        && !matches!(
            ask("Continue? [y/N] > ")?.to_ascii_lowercase().as_str(),
            "y" | "yes"
        )
    {
        println!("  Cancelled. No changes.");
        return Ok(());
    }
    ensure_no_game_processes_running()?;
    if removing {
        // Move unchanged, owned files to temporary storage first. Restore on error.
        let trash = tempfile::Builder::new()
            .prefix(".vf-remove-")
            .tempdir_in(root)?;
        let mut moved: Vec<String> = vec![];
        let result = (|| -> Result<()> {
            for name in &change {
                let from = target(root, name)?;
                if sha256_file(&from)? != digest(&files[name]) {
                    return Err(format!("Changed during removal: {name}").into());
                }
                let to = trash.path().join(name);
                fs::create_dir_all(to.parent().unwrap())?;
                fs::rename(from, to)?;
                moved.push(name.clone());
            }
            fs::remove_file(&stamp)?;
            Ok(())
        })();
        if let Err(e) = result {
            let mut failed = false;
            for name in moved.iter().rev() {
                if fs::rename(trash.path().join(name), root.join(name)).is_err() {
                    failed = true
                }
            }
            if failed {
                return Err(format!("{e}. Recovery files at {}", trash.keep().display()).into());
            }
            return Err(e);
        }
        trash.close()?;
        println!("  Removed the beta. Kept saves, backups, user data and {kept} edited files.");
    } else {
        if !installed {
            backup(&port)?;
        }
        ensure_no_game_processes_running()?;
        // Record ownership before the first write. After interruption, a second
        // run can finish the installation or undo just these files.
        if !installed {
            receipt.created.extend(change.iter().cloned());
            add_file(&stamp, &serde_json::to_vec_pretty(&receipt)?)?;
        }
        let mut written: Vec<String> = vec![];
        let result = (|| -> Result<()> {
            for name in &change {
                let path = target(root, name)?;
                add_file(&path, &files[name])?;
                written.push(name.clone());
                if sha256_file(&path)? != digest(&files[name]) {
                    return Err(format!("Verification failed for {name}").into());
                }
            }
            Ok(())
        })();
        if let Err(e) = result {
            let mut failed = false;
            for name in written.iter().rev() {
                let path = root.join(name);
                if sha256_file(&path).ok() != Some(digest(&files[name]))
                    || fs::remove_file(&path).is_err()
                {
                    failed = true
                }
            }
            if failed {
                return Err(
                    format!("{e}. Cleanup incomplete. Reopen setup and choose Uninstall.").into(),
                );
            }
            if !installed {
                fs::remove_file(&stamp)?;
            }
            return Err(e);
        }
        println!(
            "  Installed and verified {} files. Start Story Mode from your normal launcher.",
            files.len() - kept
        );
        println!("  Check Pause > Mods. Run this same setup again to verify, repair or remove.");
    }
    Ok(())
}

fn main() {
    let args = Args::parse();
    let result = run(&args);
    if let Err(e) = &result {
        eprintln!("\n  Setup stopped. {e}")
    }
    if args.action.is_none() {
        let _ = ask("\nPress Enter to close. ");
    }
    if result.is_err() {
        std::process::exit(1)
    }
}
