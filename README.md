# kilo-code-kb-patch-install

macOS installer for **[Kilo Code KB Patch](https://marketplace.visualstudio.com/items?itemName=zeyutang.kilo-code-kb-patch)** (`zeyutang.kilo-code-kb-patch`) **for VSCodium users**.

Sideloads the extension when VSCodium cannot use the Microsoft Marketplace UI (Open VSX only).

## Top features (what KB Patch gives you)

Upstream extension — [zeyutang.kilo-code-kb-patch](https://marketplace.visualstudio.com/items?itemName=zeyutang.kilo-code-kb-patch). This installer enables the attach-button setting by default.

| Feature | What you get |
|---------|----------------|
| **Chat keyboard** | `Enter` = new line · `Cmd+Enter` = send (native Kilo often sends on bare Enter) |
| **Smarter Escape** | Bare `Escape` aborts only when the chat box is empty; `Shift+Escape` always aborts |
| **Permission prompts** | Keys no longer hijack while you type: bare Enter/Space/Escape go to the chat when it has content; `Cmd+Enter` still approves |
| **`addAttachFileButton`** | Adds a **`+` attach-file button** on the Kilo chat toolbar (opens the file picker without `@` → Browse files…). Setting: `"kiloCodeKbPatch.addAttachFileButton": true` — **this installer turns it on by default** |
| **Optional: rename Open in Tab** | `"kiloCodeKbPatch.renameOpenInTab": true` groups the icon with other AI “Open” actions (off by default) |

## Who this is for

| You use… | Do you need this repo? |
|----------|------------------------|
| **VSCodium** | **Yes.** This is the intended audience. VSCodium only talks to [Open VSX](https://open-vsx.org/); KB Patch is **not** published there. |
| **VS Code** | **No.** Install [Kilo Code KB Patch](https://marketplace.visualstudio.com/items?itemName=zeyutang.kilo-code-kb-patch) from the Marketplace Extensions UI. You do not need this script. |
| **Cursor** | Only if Marketplace install fails. Prefer the editor’s own Extensions UI first. |

> If you are on **stock VS Code**, stop here and use the Marketplace. This project exists because **VSCodium cannot**.

Related discussion: [Kilo-Org/kilocode#8641](https://github.com/Kilo-Org/kilocode/issues/8641)

## Why VSCodium needs a sideload

1. **KB Patch is Marketplace-only** — not on Open VSX, so VSCodium’s Extensions view will not find it.
2. **Upstream path bug on VSCodium** — the extension hardcodes `~/.vscode/extensions` (VS Code). On VSCodium, Kilo Code lives under `~/.vscode-oss/extensions`, so **Apply Patches** can fail with:
   ```text
   Could not find kilocode.kilo-code-* in ~/.vscode/extensions/
   ```
   This installer rewrites path discovery after install so that works on VSCodium.

## Requirements (VSCodium)

- macOS
- `curl`, `python3` (default on modern macOS)
- `codium` on `PATH`  
  (Command Palette → **Shell Command: Install 'codium' command in PATH**)
- **Kilo Code** already installed in VSCodium (`kilocode.kilo-code` from Open VSX)

## Install (VSCodium)

```bash
git clone https://github.com/gprot42/kilo-code-kb-patch-install.git
cd kilo-code-kb-patch-install
chmod +x install-macos.sh
./install-macos.sh
```

Or one-liner:

```bash
curl -fsSL https://raw.githubusercontent.com/gprot42/kilo-code-kb-patch-install/main/install-macos.sh | bash
```

**Defaults (aimed at VSCodium):**

- Editor: auto-detect, **prefers `codium`**, then `code`, then `cursor`
- Attach button: sets `kiloCodeKbPatch.addAttachFileButton: true` in VSCodium user settings

### After install (in VSCodium)

1. `Cmd+Shift+P` → **Developer: Reload Window** (load the post-install path fix)
2. **Kilo Code KB Patch: Apply Patches**
3. **Developer: Reload Window** again (load patched Kilo Code)

### Options

```text
./install-macos.sh [options]

  --editor <codium|code|cursor>   Target CLI (default: auto, prefers codium)
  --version <x.y.z>               Pin Marketplace version (default: latest)
  --enable-attach-button          Set attach-button setting (default: on)
  --no-enable-attach-button       Skip writing the attach-button setting
  --skip-kilo-check               Do not require Kilo Code already installed
  --dry-run                       Download + validate VSIX only; do not install
  -h, --help                      Help
```

### Examples

```bash
# Normal VSCodium install (what this repo is for)
./install-macos.sh

# Pin a known-good release
./install-macos.sh --version 1.7.1

# Download only (CI / inspect)
./install-macos.sh --dry-run

# Not the main use case — only if you really want the script on another editor
./install-macos.sh --editor code
./install-macos.sh --editor cursor
```

## What the script does

1. Confirms macOS + `curl` / `python3`
2. Resolves editor CLI (**prefers `codium`**)
3. Checks that Kilo Code is installed (warns if not)
4. Resolves latest VSIX from the Microsoft Marketplace
5. Downloads and validates the VSIX (zip + `extension/package.json`)
6. Runs `codium --install-extension … --force` (or the chosen editor)
7. **VSCodium path fix** — rewrites KB Patch so it finds Kilo under `~/.vscode-oss/extensions` (API + multi-dir scan)
8. Enables the attach-file setting unless `--no-enable-attach-button`

## Troubleshooting (VSCodium)

### `Could not find kilocode.kilo-code-* in ~/.vscode/extensions/`

You are on VSCodium (or Cursor), not stock VS Code. Upstream KB Patch looked in the wrong folder.

| Editor | Extensions directory |
|--------|----------------------|
| **VSCodium** | `~/.vscode-oss/extensions` |
| VS Code | `~/.vscode/extensions` |
| Cursor | `~/.cursor/extensions` |

**Fix:** re-run this installer, then Reload → **Apply Patches** → Reload.

> Reinstalling the VSIX from the Marketplace overwrites `out/extension.js`. Re-run this installer after any KB Patch update.

### After Kilo Code updates

Kilo Code updates overwrite patched files. In VSCodium:

- **Kilo Code KB Patch: Apply Patches**, or
- re-run `./install-macos.sh`

## Manual fallback (VSCodium)

```bash
# Example for 1.7.1 — get a fresh CDN URL from the Marketplace page / API
curl -L -o kilo-code-kb-patch.vsix \
  "https://zeyutang.gallerycdn.vsassets.io/extensions/zeyutang/kilo-code-kb-patch/1.7.1/1784246208467/Microsoft.VisualStudio.Services.VSIXPackage"

codium --install-extension ./kilo-code-kb-patch.vsix
```

Or: Extensions view → `⋯` → **Install from VSIX…**

Then re-run this installer (or apply the path-discovery fix yourself) so **Apply Patches** works under `~/.vscode-oss/extensions`.

## Disclaimer

- This repo automates **downloading and installing** a third-party Marketplace VSIX for **VSCodium** (and optional other editors).
- The extension itself is maintained by [zeyutang](https://marketplace.visualstudio.com/publishers/zeyutang).
- Patching another extension’s on-disk files may break after Kilo Code updates; re-apply as needed.
- Review the Marketplace extension and this script before running on production machines.

## License

MIT
