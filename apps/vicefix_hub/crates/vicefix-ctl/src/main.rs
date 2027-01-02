// ViceFix Headless CLI (`vicefix-ctl.exe`)
//
// Scriptable command-line frontend for `vicefix-core`:
//   scan | install | attach | repair | sync-saves | check-update | rollback | uninstall | pack-release

use std::path::PathBuf;

use clap::{Parser, Subcommand};
use vicefix_core::config::{load_profile, GraphicsPreset, UserProfile};
use vicefix_core::installer::{
    attach_port, repair_port, stage_engine_from_source, sync_saves, uninstall_all, HubPaths,
    VICEFIX_VERSION,
};
use vicefix_core::ports::{discover_ports, inspect_port};
use vicefix_core::scan_system;
use vicefix_core::updater::{check_for_update, pack_release, refresh_signed_manifest, rollback_engine};

#[derive(Parser)]
#[command(name = "vicefix-ctl", version, about = "ViceFix Unified Installer, Multi-Port Manager & Release Packer")]
struct Cli {
    /// Override central hub store (default: %LOCALAPPDATA%\ViceFix)
    #[arg(long)]
    hub_root: Option<PathBuf>,

    /// Emit compact JSON instead of human summary
    #[arg(long)]
    json: bool,

    #[command(subcommand)]
    cmd: Cmd,
}

#[derive(Subcommand)]
enum Cmd {
    /// Scan GPU/VRAM, GTA VI 1.0.2.1 installation, PC ports, saves & VISE status (strictly read-only)
    Scan,

    /// Stage ViceFix engine from a repo or extracted bundle and attach to all (or selected) ports
    Install {
        /// Source repository or extracted ViceFix bundle directory
        #[arg(long)]
        source: PathBuf,
        /// Optional graphics preset: keep | auto | performance | quality | ultra_rt (default: keep per UI-18)
        #[arg(long, default_value = "keep")]
        preset: String,
        /// Specific port IDs to attach (omit to attach all discovered ports)
        #[arg(long)]
        port: Vec<String>,
    },

    /// Repair/heal missing or drifted ViceFix files in one or all attached ports
    Repair {
        #[arg(long)]
        port: Option<String>,
    },

    /// Sync story saves safely from one port to other ports (auto-backups targets first)
    SyncSaves {
        #[arg(long)]
        from: String,
        #[arg(long)]
        to: Vec<String>,
    },

    /// Check GitHub Releases (`AC-Tech-Pro/ViceFix`) for updates
    CheckUpdate,

    /// Roll back to previous staged ViceFix version
    Rollback,

    /// Save-safe uninstall across all attached ports (never touches GTA VI saves!)
    Uninstall {
        /// Also delete %LOCALAPPDATA%\ViceFix\user\ settings (default keeps them for returning players)
        #[arg(long)]
        purge_user_data: bool,
    },

    /// Pack a reproducible GitHub release zip + release-manifest.json + SHA256SUMS.txt
    PackRelease {
        #[arg(long)]
        repo: PathBuf,
        #[arg(long)]
        out: PathBuf,
        #[arg(long, default_value = VICEFIX_VERSION)]
        version: String,
    },

    /// Recompute release-manifest.json (zip_sha256, zip_size, signed binary hashes) & SHA256SUMS.txt after signing
    RefreshSignedManifest {
        #[arg(long)]
        dir: PathBuf,
    },
}

fn local_appdata() -> Option<PathBuf> {
    std::env::var("LOCALAPPDATA").ok().map(PathBuf::from)
}

fn parse_preset(s: &str) -> GraphicsPreset {
    match s.to_lowercase().as_str() {
        "auto" | "auto_recommended" => GraphicsPreset::AutoRecommended,
        "performance" => GraphicsPreset::Performance,
        "quality" => GraphicsPreset::Quality,
        "ultra" | "ultra_rt" => GraphicsPreset::UltraRt,
        _ => GraphicsPreset::KeepExisting,
    }
}

fn main() {
    let cli = Cli::parse();
    let hub = match cli.hub_root {
        Some(r) => HubPaths::from_root(r),
        None => HubPaths::default_windows().expect("LOCALAPPDATA not set"),
    };
    let la = local_appdata();

    match cli.cmd {
        Cmd::Scan => {
            let scan = scan_system(&hub, la.as_deref());
            if cli.json {
                println!("{}", serde_json::to_string_pretty(&scan).unwrap());
            } else {
                println!("ViceFix v{} — System Scan", scan.vicefix_version);
                println!("  Hub Store : {}", scan.hub_root.display());
                println!(
                    "  GPU       : {} ({} MB VRAM, recommended: {})",
                    scan.hardware.gpu_name,
                    scan.hardware.dedicated_vram_mb,
                    scan.hardware.recommended_preset
                );
                match &scan.game {
                    Some(g) => println!(
                        "  GTA VI    : {} ({}) [DLSS 5 FP16: {}]",
                        g.build_label,
                        g.game_dir.display(),
                        if g.dlss5_available { "Verified" } else { "No" }
                    ),
                    None => println!("  GTA VI    : Not auto-detected (select Game\\ folder in Hub)"),
                }
                println!(
                    "  VISE Dep  : {} (donor port: {:?})",
                    if scan.vise.ready_for_offline_attach { "Ready" } else { "Will auto-download" },
                    scan.vise.available_in_port
                );
                println!("  Ports ({}):", scan.ports.len());
                for p in &scan.ports {
                    println!(
                        "    - {} [{}] | VISE: {} | Saves: {} | Health: {:?}",
                        p.display_name,
                        p.bin_dir.display(),
                        if p.has_vise { p.vise_version.as_deref().unwrap_or("yes") } else { "missing" },
                        p.save_file_count,
                        p.health
                    );
                }
            }
        }
        Cmd::Install { source, preset, port } => {
            let manifest = stage_engine_from_source(&hub, &source, VICEFIX_VERSION)
                .expect("Failed to stage VicePlus engine");
            let scan = scan_system(&hub, la.as_deref());
            let mut profile = UserProfile {
                graphics_preset: parse_preset(&preset),
                ..scan.profile
            };
            let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
            let targets: Vec<_> = scan
                .ports
                .iter()
                .filter(|p| port.is_empty() || port.iter().any(|want| want.eq_ignore_ascii_case(&p.id)))
                .cloned()
                .collect();
            profile.selected_port_ids = targets.iter().map(|p| p.id.clone()).collect();
            let mut summaries = Vec::new();
            for p in &targets {
                let s = attach_port(&hub, p, &profile, &scan.hardware, dlss5, &scan.ports)
                    .expect("Attach failed");
                summaries.push(s);
            }
            if cli.json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&serde_json::json!({
                        "version": manifest.version,
                        "staged_files": manifest.files.len(),
                        "attached": summaries
                    }))
                    .unwrap()
                );
            } else {
                println!(
                    "Staged VicePlus v{} ({} files) and attached to {} port(s).",
                    manifest.version,
                    manifest.files.len(),
                    summaries.len()
                );
            }
        }
        Cmd::Repair { port } => {
            let scan = scan_system(&hub, la.as_deref());
            let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
            let mut repaired = Vec::new();
            for p in &scan.ports {
                if let Some(ref want) = port {
                    if !p.id.eq_ignore_ascii_case(want) {
                        continue;
                    }
                } else if !p.bin_dir.join(".vicefix-attached.json").is_file() {
                    continue;
                }
                let sum = repair_port(&hub, p, &scan.profile, &scan.hardware, dlss5, &scan.ports)
                    .expect("Repair failed");
                repaired.push(sum);
            }
            println!("{}", serde_json::to_string_pretty(&repaired).unwrap());
        }
        Cmd::SyncSaves { from, to } => {
            let profile = load_profile(&hub.user_dir);
            let ports = discover_ports(la.as_deref(), &profile.custom_port_dirs);
            let src = ports
                .iter()
                .find(|p| p.id.eq_ignore_ascii_case(&from))
                .expect("Source port not found");
            let dsts: Vec<_> = ports
                .iter()
                .filter(|p| {
                    p.id != src.id
                        && (to.is_empty() || to.iter().any(|t| t.eq_ignore_ascii_case(&p.id)))
                })
                .cloned()
                .collect();
            let res = sync_saves(&hub, src, &dsts).expect("Save sync failed");
            println!("{}", serde_json::to_string_pretty(&res).unwrap());
        }
        Cmd::CheckUpdate => {
            let res = check_for_update(&hub, VICEFIX_VERSION);
            println!("{}", serde_json::to_string_pretty(&res).unwrap());
        }
        Cmd::Rollback => {
            let scan = scan_system(&hub, la.as_deref());
            let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
            let m = rollback_engine(&hub, &scan.ports, &scan.profile, &scan.hardware, dlss5)
                .expect("Rollback failed");
            println!("Rolled back cleanly to VicePlus v{}.", m.version);
        }
        Cmd::Uninstall { purge_user_data } => {
            let profile = load_profile(&hub.user_dir);
            let ports: Vec<_> = discover_ports(la.as_deref(), &profile.custom_port_dirs)
                .into_iter()
                .filter_map(|p| inspect_port(&p.root_dir))
                .collect();
            let res = uninstall_all(&hub, &ports, !purge_user_data, true).expect("Uninstall failed");
            println!("{}", serde_json::to_string_pretty(&res).unwrap());
        }
        Cmd::PackRelease { repo, out, version } => {
            let sum = pack_release(&repo, &out, &version).expect("Pack release failed");
            if cli.json {
                println!("{}", serde_json::to_string_pretty(&sum).unwrap());
            } else {
                println!(
                    "Packed VicePlus v{} ({} files)\n  ZIP      : {}\n  SHA-256  : {}\n  Manifest : {}\n  Checksums: {}",
                    sum.version,
                    sum.file_count,
                    sum.zip_path.display(),
                    sum.zip_sha256,
                    sum.manifest_path.display(),
                    sum.checksums_path.display()
                );
            }
        }
        Cmd::RefreshSignedManifest { dir } => {
            let sum = refresh_signed_manifest(&dir).expect("Refresh signed manifest failed");
            if cli.json {
                println!("{}", serde_json::to_string_pretty(&sum).unwrap());
            } else {
                println!(
                    "Refreshed signed manifest for VicePlus v{} ({} files)\n  ZIP      : {}\n  SHA-256  : {}\n  Manifest : {}\n  Checksums: {}",
                    sum.version,
                    sum.file_count,
                    sum.zip_path.display(),
                    sum.zip_sha256,
                    sum.manifest_path.display(),
                    sum.checksums_path.display()
                );
            }
        }
    }
}
