# Security Policy — ViceFix (AC Tech)

## Supported Scope
ViceFix is a local, offline single-player mod suite for GTA VI (`1.0.2.1` via VISE `1.2.0`), architected for future **SixM** custom multiplayer servers.

### Privacy & Security Principles
- **Zero telemetry & zero hidden network calls:** ViceFix single-player scripts and native plugins do not phone home, collect analytics, or transmit personal or hardware identifiers.
- **Zero secrets in source:** API keys (such as optional offline voice generation credentials), personal paths, story save files, and compiled binaries are strictly prohibited from this repository and blocked by `.githooks/pre-commit` and `tools/validate.ps1`.
- **Local-only persistence:** All single-player progression and settings stay strictly in local files inside the user's VISE runner folder (`plugins/*.ini`, `scripts/.data/*.json`).
- **Future SixM server boundary:** When ViceFix moves into SixM multiplayer, all currency, inventory, property ownership, hotel leases, and administrative permissions MUST be strictly server-authoritative and authenticated; client NUI/scripts will hold zero trust for economy or permission writes.

## Reporting a Vulnerability
To report a security issue, unsafe native memory access, or privacy defect in ViceFix, please contact AC Tech privately at:

- **Email:** `contact@ac-tech.dev`
- **Repository:** `https://github.com/AC-Tech-Pro/ViceFix`

Please include reproduction steps, affected component/commit hash, and impact assessment. Do not publish unpatched exploit details publicly before coordination.
