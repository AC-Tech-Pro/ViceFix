use std::{env, fs, path::PathBuf};

fn main() {
    println!("cargo:rerun-if-env-changed=VICEFIX_SETUP_ZIP");
    println!("cargo:rerun-if-env-changed=VICEFIX_DISPLAY_VERSION");
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("payload.rs");
    let embed = match env::var_os("VICEFIX_SETUP_ZIP") {
        Some(path) if !path.is_empty() => {
            let path = fs::canonicalize(path).expect("VICEFIX_SETUP_ZIP payload file not found");
            println!("cargo:rerun-if-changed={}", path.display());
            format!("include_bytes!({path:?})")
        }
        _ => "&[]".to_string(),
    };
    fs::write(out, embed).unwrap();
    tauri_build::build()
}
