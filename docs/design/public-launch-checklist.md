# ViceFix Public v1.0 Launch & Free Windows Code Signing Checklist

> **Current Status:** `AC-Tech-Pro/ViceFix` is now **Public** on GitHub! GitHub Actions on `windows-latest` / `windows-2025` runs with unlimited free minutes.  
> Complete Steps 2 & 3 below when ready to activate free SignPath HSM Authenticode signing and cut the first signed public release!

---

## 1. Public Repository & Pre-Launch Hygiene (Completed)
1. Repository visibility switched to **Public** at `https://github.com/AC-Tech-Pro/ViceFix`.
2. `LICENSE` (`MIT`) and `THIRD_PARTY_NOTICES.md` present at repository root.
3. Verify `pwsh -ExecutionPolicy Bypass -File .\tools\validate.ps1` passes **5/5** and `apps/vicefix_hub` `cargo test --workspace` passes **100%** (enforced automatically on every push/PR by `.github/workflows/validate.yml`).

---

## 2. Activate Free Windows Code Signing (SignPath Foundation OSS)
Eliminates Windows SmartScreen *"Unknown Publisher"* warnings on `ViceFixHub.exe`, `vicefix-ctl.exe`, `vicefix_phone_host.exe`, and all `.asi` plugins for **\$0/year**:

1. Apply at [https://signpath.org/projects/](https://signpath.org/projects/) under the **Free Open-Source Software** tier (requires public repo, OSI-approved license, and builds produced exclusively by CI — already satisfied by `.github/workflows/release.yml`!).
2. Install the **SignPath GitHub App** on `AC-Tech-Pro/ViceFix`.
3. In SignPath, create:
   - Project slug: `vicefix`
   - Signing policy slug: `release-signing`
   - Artifact configuration slug: `vicefix-windows-release` (configured to sign `*.exe`, `*.asi`, and repack `ViceFix-*.zip`)
4. In GitHub Repository Settings → **Secrets and variables → Actions**, add two secrets:
   - `SIGNPATH_API_TOKEN`
   - `SIGNPATH_ORG_ID`
5. **Zero workflow edits needed!** `.github/workflows/release.yml` automatically detects those two secrets and routes every release through SignPath HSM signing before publishing!

---

## 3. Cut the First Public Signed Release
```powershell
git tag v1.0.0
git push origin v1.0.0
```
GitHub Actions will automatically compile all plugins, run all tests & validation gates, sign every binary via SignPath Foundation, generate `release-manifest.json` + `SHA256SUMS.txt` + SLSA Build Provenance Attestations, and publish the release!
