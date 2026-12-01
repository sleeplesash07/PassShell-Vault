# PassShell-Vault
# PassShell Vault Secure

**An offline, RAM-resident credential management engine for Linux built with GNU Bash, GPG (AES-256), and native GTK dialogs (`Zenity` & `YAD`).**

PassShell Vault Secure eliminates cloud exposure and disk-forensics risks by keeping decrypted vault data strictly inside Linux shared memory (`/dev/shm`), automatically shredding temporary files on exit, and offering a clean graphical desktop workflow with cross-protocol autofill for both **Wayland** and **X11**.

---

##  Key Features

* **RAM-Only Plaintext Isolation (`/dev/shm`):** Decrypted credentials never touch physical disk storage. All runtime files run inside `/dev/shm/pass_vault_<PID>` (`chmod 700`/`600`) and are wiped via multi-pass `shred -u` on exit, `Ctrl+C` (`SIGINT`), or window close (`SIGTERM`).
* **AES-256 Symmetric Storage:** Your vault database (`~/.pass_vault/vault.db.gpg`) is encrypted at rest using GNU Privacy Guard (`gpg`).
* **Cryptographic Password Generator:** Interactive length slider (`6` to `21` characters) pulling entropy from `/dev/urandom`, guaranteeing uppercase, lowercase, numeric, and special (`!@#$%`) characters—paired with a **20-second clipboard auto-wipe**.
* **Manual Entry with Live Mask Toggle:** Add existing credentials via a GTK form with a real-time **Show/Hide Password** button and strict pipe (`|`) delimiter validation.
* **Wayland & X11 Targeted Autofill:** 5-second countdown injector that types passwords directly into active browser/app fields using the **XDG RemoteDesktop Portal** (via D-Bus with a persistent one-time `restore_token`) on Wayland, with automatic fallback to `xdotool` on X11.
* **Searchable Account Browser:** Master-password-protected account list with live case-insensitive search and two-step confirmed deletion.
* **Staged Base64 Backup & Migration:** Export your encrypted database as a single-line Base64 payload with one-click copy, and safely import backups with staged decryption verification before overwriting your active vault.
* **Auto Desktop Integration:** Automatically creates a `.desktop` application entry (`PassShell Vault`) on first launch.

---

##  Prerequisites & Installation

Tested on **Ubuntu 24.04 LTS** (Debian/Ubuntu-based distributions).

### 1. Install System Dependencies
```bash
sudo apt update && sudo apt install gpg xclip xdotool zenity yad python3-gi python3-dbus -y
```

### 2. Clone & Run
```bash
git clone https://github.com/sleeplesash07/PassShell-Vault.git
cd passshell-vault
chmod +x passshell_vault.sh
./passshell_vault.sh
```
*(After the first run, you can also launch **PassShell Vault** directly from your Ubuntu Applications menu or Desktop shortcut.)*

---

## Usage Overview

1. **First Launch:** Create and confirm a strong **Master Password** to initialize `~/.pass_vault/vault.db.gpg`.
2. **PassShell Hub Menu:**
   * **1. Generate New Password:** Pick a length (6–21 chars), save the entry, and paste from clipboard within 20 seconds before auto-wipe.
   * **2. Record Existing Passwords:** Store an existing password with optional plaintext visibility toggle.
   * **3. Automated Targeted Autofill:** Search by Site and Username, then click your browser's password box during the 5-second countdown.
   * **4. View Accounts List:** Re-authenticate with your Master Password to search or delete stored accounts.
   * **5. Backup and Migration:** Export or import your encrypted vault via Base64 strings.
   * **6. Save and Close:** Shreds volatile `/dev/shm` runtime files and unsets session keys.

---

## Security Architecture

| Layer | Implementation |
| :--- | :--- |
| **At-Rest Encryption** | `gpg --symmetric --cipher-algo AES256` (`chmod 600`) |
| **In-Memory Runtime** | `/dev/shm/pass_vault_$$` (`tmpfs` RAM-only filesystem) |
| **Process Cleanup** | `trap safe_exit EXIT INT TERM` executing `shred -u` + `unset master_key` |
| **Clipboard Hygiene** | Background subshell clearing `xclip` buffer after `20s` |
| **Wayland Autofill** | `org.freedesktop.portal.RemoteDesktop` via D-Bus (`persist_mode=2`) |


## 📜 License

This project was developed for academic and educational purposes. Distributed under the **MIT License**.
