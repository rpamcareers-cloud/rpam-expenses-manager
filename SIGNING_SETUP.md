# Persistent Android Release Signing Setup (Fix Update Conflicts)

## Why users had to uninstall the old app before updating
Previously, GitHub Actions built every APK on a fresh Ubuntu runner using an auto-generated ephemeral Android debug keystore. Because every build was signed with a **different certificate**, Android rejected in-place updates with a package conflict error.

With persistent release signing configured below, every future APK is signed with the **same certificate** and a strictly increasing `versionCode` (`github.run_number`), allowing seamless in-place updates without uninstalling or losing app data.

> **Note:** Users with an older debug-signed APK installed will need to uninstall that old build **one final time** when installing the first release-signed APK. Every update after that will install cleanly over the previous version.

---

## One-Time Setup (5 Minutes)

### 1. Generate a Release Keystore Locally (Windows PowerShell)
Keep the generated `upload-keystore.jks` file and passwords in a safe backup (do **not** commit them to Git):

```powershell
keytool -genkeypair -v -keystore upload-keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias rpam_release
```

### 2. Convert the Keystore to Base64
```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks")) | Set-Clipboard
```
*(This copies the single-line Base64 string directly to your clipboard.)*

### 3. Add 4 GitHub Repository Secrets
Go to your GitHub repo → **Settings → Secrets and variables → Actions → New repository secret** and add:

| Secret Name | Value |
| --- | --- |
| `KEYSTORE_BASE64` | Paste the Base64 string from Step 2 |
| `KEYSTORE_PASSWORD` | The keystore password you chose in Step 1 |
| `KEY_PASSWORD` | The key password you chose in Step 1 (same as keystore password if unchanged) |
| `KEY_ALIAS` | `rpam_release` |

### 4. Merge & Trigger a Release Build
Once the 4 secrets are added, merge `upconflict` into `main` (or trigger the workflow via **Actions → Build RPAM Expenses Manager Release → Run workflow**). The workflow automatically verifies that the built APK is signed with your persistent release certificate and not an Android Debug key.
