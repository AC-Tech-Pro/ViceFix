use std::{env, fs, path::PathBuf};

fn main() {
    println!("cargo:rerun-if-env-changed=VICEFIX_SETUP_ZIP");
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("payload.rs");
    let embed = match env::var_os("VICEFIX_SETUP_ZIP") {
        Some(path) => {
            let path = fs::canonicalize(path).expect("setup payload");
            println!("cargo:rerun-if-changed={}", path.display());
            format!("include_bytes!({path:?})")
        }
        None => "&[]".to_string(),
    };
    fs::write(out, embed).unwrap();
}
