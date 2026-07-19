# kilo-code-kb-patch-install

macOS installer for **[Kilo Code KB Patch](https://marketplace.visualstudio.com/items?itemName=zeyutang.kilo-code-kb-patch)** (`zeyutang.kilo-code-kb-patch`).

## Why this exists

That extension is published only on the **Microsoft VS Code Marketplace**, not on [Open VSX](https://open-vsx.org/).

| Editor | Can install from Extensions UI? | This script |
|--------|----------------------------------|-------------|
| **VSCodium** | No (Open VSX only) | **Yes — VSIX sideload** |
| VS Code | Yes (Marketplace) | Yes (optional) |
| Cursor | Often yes | Yes (optional) |

Related discussion: [Kilo-Org/kilocode#8641](https://github.com/Kilo-Org/kilocode/issues/8641)

## What the extension does

- Keyboard patch for Kilo Code (`Enter` = newline, `Cmd+Enter` = send, smarter permission keys)
- Optional **attach-file (`+`) button** on the chat toolbar (`kiloCodeKbPatch.addAttachFileButton`)

## Requirements

- macOS
- `curl`, `python3` (both available by default on modern macOS)
- One of: `codium`, `code`, or `cursor` on `PATH`
- **Kilo Code** installed in that editor (`kilocode.kilo-code`)

## Install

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

**Defaults:** prefers **VSCodium** (`codium` on `PATH`, then `code`, then `cursor`) and enables **`kiloCodeKbPatch.addAttachFileButton`** automatically.

### Options

```text
./install-macos.sh [options]

  --editor <codium|code|cursor>   Target editor CLI (default: auto, prefers codium)
  --version <x.y.z>               Pin Marketplace version (default: latest)
  --enable-attach-button          Set kiloCodeKbPatch.addAttachFileButton=true (default)
  --no-enable-attach-button       Skip writing the attach-button setting
  --no-apply                      (reserved) skip post-install patch reminder flow
  --skip-kilo-check               Do not require Kilo Code to already be installed
  --dry-run                       Download + validate VSIX only; do not install
  -h, --help                      Help
```

### Examples

```bash
# Defaults: prefer codium, enable attach button
./install-macos.sh

# Target VS Code instead
./install-macos.sh --editor code

# Pin a known-good release
./install-macos.sh --version 1.7.1

# Download only (CI / inspect)
./install-macos.sh --dry-run
```

## What the script checks

1. **OS** — must be macOS (`Darwin`)
2. **Tools** — `curl` and `python3` present
3. **Editor CLI** — finds `codium` / `code` / `cursor`
4. **Kilo Code** — warns if `kilocode.kilo-code` is missing (prompt to continue)
5. **Marketplace** — resolves latest version + VSIX asset URL
6. **Download** — retries, size check, validates VSIX is a zip with `extension/package.json`
7. **Install** — `codium|code|cursor --install-extension … --force` and re-lists extensions
8. **EXT_DIR fix** — upstream hardcodes `~/.vscode/extensions`; on VSCodium/Cursor the script rewrites path discovery so **Apply Patches** finds `kilocode.kilo-code-*` under `~/.vscode-oss/extensions` or `~/.cursor/extensions`

### Error: `Could not find kilocode.kilo-code-* in ~/.vscode/extensions/`

You are almost certainly on **VSCodium** (or Cursor). Kilo Code is installed, but the patch extension only looked at the VS Code folder.

| Editor | Extensions directory |
|--------|----------------------|
| VS Code | `~/.vscode/extensions` |
| VSCodium | `~/.vscode-oss/extensions` |
| Cursor | `~/.cursor/extensions` |

**Fix:** re-run this installer (it applies the multi-editor path patch after install), then:

1. Command Palette → **Developer: Reload Window**
2. Command Palette → **Kilo Code KB Patch: Apply Patches**
3. **Developer: Reload Window** again

## After install

In the editor:

1. Command Palette (`Cmd+Shift+P`) → **Kilo Code KB Patch: Apply Patches**
2. **Developer: Reload Window**

The installer enables the attach-file (`+`) button by default (`kiloCodeKbPatch.addAttachFileButton: true`). Pass `--no-enable-attach-button` to skip that settings write.

### After Kilo Code updates

Kilo Code updates overwrite patched files. Re-run:

- **Kilo Code KB Patch: Apply Patches**, or
- this installer again

## Manual fallback

```bash
# Example for 1.7.1 — get a fresh CDN URL from the Marketplace page / API
curl -L -o kilo-code-kb-patch.vsix \
  "https://zeyutang.gallerycdn.vsassets.io/extensions/zeyutang/kilo-code-kb-patch/1.7.1/1784246208467/Microsoft.VisualStudio.Services.VSIXPackage"

codium --install-extension ./kilo-code-kb-patch.vsix
```

Or: Extensions view → `⋯` → **Install from VSIX…**

## Disclaimer

- This repo only automates **downloading and installing** a third-party Marketplace VSIX.
- The extension itself is maintained by [zeyutang](https://marketplace.visualstudio.com/publishers/zeyutang).
- Patching another extension’s on-disk files may break after Kilo Code updates; re-apply as needed.
- Review the Marketplace extension and this script before running on production machines.

## License

MIT
