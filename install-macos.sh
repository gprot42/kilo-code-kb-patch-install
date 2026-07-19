#!/usr/bin/env bash
# Install Kilo Code KB Patch on macOS for VSCodium / VS Code / Cursor.
#
# Why: the extension is on the Microsoft Marketplace only (not Open VSX), so
# VSCodium needs a VSIX sideload. This script downloads, validates, and installs
# it, then applies a small post-install fix so "Apply Patches" finds Kilo Code
# outside ~/.vscode/extensions (VSCodium: ~/.vscode-oss/extensions).
#
# Defaults:
#   - editor: auto-detect (codium, then code, then cursor)
#   - kiloCodeKbPatch.addAttachFileButton=true written to user settings
#
# Usage:
#   ./install-macos.sh
#   ./install-macos.sh --editor code
#   ./install-macos.sh --version 1.7.1
#   ./install-macos.sh --no-enable-attach-button
#   ./install-macos.sh --dry-run
#
set -euo pipefail

PUBLISHER="zeyutang"
EXT_NAME="kilo-code-kb-patch"
FULL_ID="${PUBLISHER}.${EXT_NAME}"
MARKETPLACE_ITEM="https://marketplace.visualstudio.com/items?itemName=${FULL_ID}"

# Defaults
EDITOR=""                 # empty => auto-detect (codium | code | cursor)
EDITOR_BIN=""
VERSION=""                # empty => latest from Marketplace API
ENABLE_ATTACH=1           # 1 => set kiloCodeKbPatch.addAttachFileButton=true
DRY_RUN=0
SKIP_KILO_CHECK=0
WORKDIR=""
VSIX_URL=""

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[0;33m'
BLUE=$'\033[0;34m'
BOLD=$'\033[1m'
RESET=$'\033[0m'

log()  { printf '%s\n' "$*"; }
info() { printf '%s>%s %s\n' "$BLUE" "$RESET" "$*"; }
ok()   { printf '%s+%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '%s!%s %s\n' "$YELLOW" "$RESET" "$*" >&2; }
die()  { printf '%sx%s %s\n' "$RED" "$RESET" "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Install Kilo Code KB Patch (VSIX sideload) on macOS.

USAGE:
  ./install-macos.sh [options]

OPTIONS:
  --editor <name>         Target CLI: codium | code | cursor
                          (default: auto-detect; prefers codium)
  --version <x.y.z>       Pin Marketplace version (default: latest)
  --enable-attach-button  Write kiloCodeKbPatch.addAttachFileButton=true
                          into the editor user settings.json (default: on)
  --no-enable-attach-button
                          Do not change the attach-button setting
  --skip-kilo-check       Do not require Kilo Code to already be installed
  --dry-run               Resolve + download only; do not install
  -h, --help              Show this help

EXAMPLES:
  ./install-macos.sh                              # codium preferred, attach on
  ./install-macos.sh --editor code
  ./install-macos.sh --no-enable-attach-button
  ./install-macos.sh --version 1.7.1 --dry-run

AFTER INSTALL (in the target editor):
  1. Command Palette -> "Developer: Reload Window"   (load post-install fix)
  2. Command Palette -> "Kilo Code KB Patch: Apply Patches"
  3. Command Palette -> "Developer: Reload Window"   (load patched Kilo Code)

  After any Kilo Code update, re-run Apply Patches (or re-run this script).
EOF
}

# ---------- arg parse ----------
while [[ $# -gt 0 ]]; do
  case "$1" in
    --editor)
      [[ $# -ge 2 ]] || die "--editor requires a value"
      EDITOR="$2"; shift 2
      ;;
    --version)
      [[ $# -ge 2 ]] || die "--version requires a value"
      VERSION="$2"; shift 2
      ;;
    --enable-attach-button)
      ENABLE_ATTACH=1; shift
      ;;
    --no-enable-attach-button|--disable-attach-button)
      ENABLE_ATTACH=0; shift
      ;;
    --skip-kilo-check)
      SKIP_KILO_CHECK=1; shift
      ;;
    --dry-run)
      DRY_RUN=1; shift
      ;;
    -h|--help)
      usage; exit 0
      ;;
    --no-apply)
      # Accepted for older docs / one-liners; Apply Patches remains a manual step.
      shift
      ;;
    *)
      die "Unknown option: $1 (try --help)"
      ;;
  esac
done

cleanup() {
  if [[ -n "${WORKDIR}" && -d "${WORKDIR}" ]]; then
    rm -rf "${WORKDIR}"
  fi
}
trap cleanup EXIT

# ---------- checks ----------
check_macos() {
  local os
  os="$(uname -s)"
  [[ "$os" == "Darwin" ]] || die "This script is for macOS only (found: ${os})"
  ok "macOS detected ($(uname -m))"
}

check_tools() {
  command -v curl >/dev/null 2>&1 || die "curl is required but not found"
  command -v python3 >/dev/null 2>&1 || die "python3 is required but not found"
  ok "curl + python3 available"
}

resolve_editor() {
  local candidates=()
  local name path

  if [[ -n "${EDITOR}" ]]; then
    candidates=("${EDITOR}")
  else
    # Prefer VSCodium (primary use case), then VS Code, then Cursor
    candidates=(codium code cursor)
  fi

  for name in "${candidates[@]}"; do
    if path="$(command -v "${name}" 2>/dev/null)"; then
      EDITOR="${name}"
      EDITOR_BIN="${path}"
      ok "Using editor CLI: ${EDITOR} (${EDITOR_BIN})"
      return 0
    fi
  done

  cat >&2 <<EOF
${RED}x${RESET} No supported editor CLI found.
  Looked for: ${candidates[*]}

  Install one of:
    * VSCodium  -- brew install --cask vscodium
    * VS Code   -- brew install --cask visual-studio-code
    * Cursor    -- https://cursor.com

  Then ensure the shell command is installed
  (editor menu: Shell Command: Install '...' command in PATH).
EOF
  exit 1
}

editor_user_dir() {
  case "${EDITOR}" in
    codium) echo "${HOME}/Library/Application Support/VSCodium/User" ;;
    code)   echo "${HOME}/Library/Application Support/Code/User" ;;
    cursor) echo "${HOME}/Library/Application Support/Cursor/User" ;;
    *) die "Unknown editor for settings path: ${EDITOR}" ;;
  esac
}

check_kilo_code() {
  if [[ "${SKIP_KILO_CHECK}" -eq 1 ]]; then
    warn "Skipping Kilo Code presence check (--skip-kilo-check)"
    return 0
  fi

  local list
  if ! list="$("${EDITOR_BIN}" --list-extensions 2>/dev/null)"; then
    warn "Could not list extensions via ${EDITOR}; continuing"
    return 0
  fi

  if printf '%s\n' "${list}" | grep -qiE '^kilocode\.kilo-code$'; then
    ok "Kilo Code extension is installed (kilocode.kilo-code)"
  elif printf '%s\n' "${list}" | grep -qi kilo; then
    warn "Found kilo-related extension(s), but not exact id kilocode.kilo-code:"
    printf '%s\n' "${list}" | grep -i kilo || true
    printf 'Continue anyway? [y/N] '
    read -r ans || true
    case "${ans:-}" in
      y|Y|yes|YES) warn "Continuing" ;;
      *) die "Aborted. Install kilocode.kilo-code, or pass --skip-kilo-check." ;;
    esac
  else
    warn "Kilo Code does not appear to be installed in ${EDITOR}"
    warn "Install it first (Open VSX / Marketplace: kilocode.kilo-code), then re-run."
    printf 'Continue anyway? [y/N] '
    read -r ans || true
    case "${ans:-}" in
      y|Y|yes|YES) warn "Continuing without Kilo Code" ;;
      *) die "Aborted. Install Kilo Code first, or pass --skip-kilo-check." ;;
    esac
  fi
}

# ---------- marketplace ----------
marketplace_query() {
  curl -fsSL \
    -X POST 'https://marketplace.visualstudio.com/_apis/public/gallery/extensionquery' \
    -H 'Content-Type: application/json' \
    -H 'Accept: application/json;api-version=7.1-preview.1' \
    -d "{\"filters\":[{\"criteria\":[{\"filterType\":7,\"value\":\"${FULL_ID}\"}],\"pageNumber\":1,\"pageSize\":1}],\"flags\":914}"
}

fetch_latest_version() {
  info "Resolving latest version from VS Marketplace..."
  local json
  json="$(marketplace_query)" || die "Marketplace API request failed (network / API down?)"

  VERSION="$(printf '%s' "${json}" | python3 -c '
import json, sys
d = json.load(sys.stdin)
try:
    print(d["results"][0]["extensions"][0]["versions"][0]["version"])
except Exception as e:
    sys.stderr.write(f"Could not parse Marketplace response: {e}\n")
    sys.exit(1)
')" || die "Failed to parse latest version from Marketplace"

  [[ -n "${VERSION}" ]] || die "Empty version from Marketplace"
  ok "Latest version: ${VERSION}"
}

fetch_vsix_url() {
  local ver="$1"
  info "Resolving VSIX asset URL for ${FULL_ID}@${ver}..."

  local json
  json="$(marketplace_query)" || die "Marketplace API request failed"

  VSIX_URL="$(printf '%s' "${json}" | python3 -c '
import json, sys
ver = sys.argv[1]
d = json.load(sys.stdin)
ext = d["results"][0]["extensions"][0]
for v in ext["versions"]:
    if v["version"] == ver:
        for f in v.get("files", []):
            if f.get("assetType") == "Microsoft.VisualStudio.Services.VSIXPackage":
                print(f["source"])
                sys.exit(0)
        sys.stderr.write("Version found but no VSIXPackage asset\n")
        sys.exit(2)
sys.stderr.write(f"Version {ver} not found on Marketplace\n")
sys.exit(3)
' "${ver}")" || die "Could not resolve VSIX URL for version ${ver}"

  [[ -n "${VSIX_URL}" ]] || die "Empty VSIX URL"
  ok "VSIX URL ready"
}

download_vsix() {
  local dest="$1"
  info "Downloading ${FULL_ID}@${VERSION}..."
  curl -fsSL --retry 3 --retry-delay 1 -o "${dest}" "${VSIX_URL}" \
    || die "Download failed: ${VSIX_URL}"

  local size
  size="$(wc -c < "${dest}" | tr -d ' ')"
  [[ "${size}" -gt 1000 ]] || die "Downloaded file too small (${size} bytes) -- corrupt?"

  # VSIX is a zip archive
  if ! python3 -c '
import sys, zipfile
p = sys.argv[1]
if not zipfile.is_zipfile(p):
    sys.exit(1)
with zipfile.ZipFile(p) as z:
    if "extension/package.json" not in z.namelist():
        sys.exit(2)
' "${dest}"; then
    die "Downloaded file is not a valid VSIX (expected zip with extension/package.json)"
  fi

  local pkg_id
  pkg_id="$(python3 -c '
import json, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    d = json.loads(z.read("extension/package.json"))
pub = d.get("publisher", "?")
name = d.get("name", "?")
ver = d.get("version", "?")
print(f"{pub}.{name}@{ver}")
' "${dest}")"
  ok "Downloaded valid VSIX: ${pkg_id} (${size} bytes)"
}

# macOS user extensions root for the selected editor CLI.
editor_extensions_dir() {
  case "${EDITOR}" in
    codium) echo "${HOME}/.vscode-oss/extensions" ;;
    code)   echo "${HOME}/.vscode/extensions" ;;
    cursor) echo "${HOME}/.cursor/extensions" ;;
    *) die "Unknown editor for extensions path: ${EDITOR}" ;;
  esac
}

# Post-install fix for upstream KB Patch.
#
# Upstream hardcodes ~/.vscode/extensions, so on VSCodium/Cursor "Apply Patches"
# fails with: Could not find kilocode.kilo-code-* in ~/.vscode/extensions/
#
# After install we rewrite out/extension.js so discovery uses:
#   1) vscode.extensions.getExtension("kilocode.kilo-code")  (host API)
#   2) scan of sibling dir + ~/.vscode-oss|/.vscode|/.cursor/extensions
#
# Re-run this installer (or re-apply this step) after every KB Patch update;
# Marketplace reinstalls overwrite extension.js.
patch_kb_extension_ext_dir() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    warn "Dry-run: would patch KB Patch Kilo path discovery (API + multi-dir)"
    return 0
  fi

  local ext_root installed js
  ext_root="$(editor_extensions_dir)"
  [[ -d "${ext_root}" ]] || {
    warn "Extensions dir not found (${ext_root}); skip path-discovery patch"
    return 0
  }

  # Highest installed folder matching publisher.name-<version>
  installed="$(
    ls -1d "${ext_root}/${FULL_ID}-"* 2>/dev/null \
      | sort -V \
      | tail -1
  )"
  if [[ -z "${installed}" || ! -d "${installed}" ]]; then
    warn "Could not locate installed ${FULL_ID} under ${ext_root}; skip path-discovery patch"
    return 0
  fi

  js="${installed}/out/extension.js"
  [[ -f "${js}" ]] || {
    warn "Missing ${js}; skip path-discovery patch"
    return 0
  }

  if grep -q 'function resolveKiloExtPath' "${js}" 2>/dev/null; then
    ok "KB Patch already has API-based Kilo path resolution (${installed})"
    return 0
  fi

  info "Patching KB Patch path discovery (API + VSCodium/Cursor/VS Code dirs)..."
  if ! python3 - "${js}" <<'PY'
import re
import sys
from pathlib import Path

p = Path(sys.argv[1])
text = p.read_text(encoding="utf-8")

# Injected into out/extension.js: host API first, then filesystem scan.
NEW_RESOLVER = r'''// kilo-code-kb-patch-install: multi-editor Kilo path discovery
// Prefer vscode.extensions.getExtension (works for VSCodium/Cursor/VS Code and
// custom --extensions-dir). Fall back to scanning common user extensions dirs.
function extensionDirCandidates() {
    const home = os.homedir();
    const out = [
        path.join(home, ".vscode-oss/extensions"), // VSCodium
        path.join(home, ".vscode/extensions"), // VS Code
        path.join(home, ".cursor/extensions"), // Cursor
    ];
    // Sibling of this extension (custom extensions-dir / portable installs)
    try {
        const self = vscode.extensions.getExtension("zeyutang.kilo-code-kb-patch");
        if (self?.extensionPath) {
            const parent = path.dirname(self.extensionPath);
            if (!out.includes(parent))
                out.unshift(parent);
        }
    }
    catch {
        // vscode may not be ready during early load; ignore
    }
    return out;
}
function findLatestKiloExtFromDir(extDir) {
    if (!extDir || !fs.existsSync(extDir))
        return undefined;
    const dirs = fs
        .readdirSync(extDir)
        .filter((d) => d.startsWith("kilocode.kilo-code-"));
    if (dirs.length === 0)
        return undefined;
    dirs.sort((a, b) => compareKiloVersions(parseKiloVersion(a), parseKiloVersion(b)));
    return path.join(extDir, dirs[dirs.length - 1]);
}
function resolveKiloExtPath() {
    // 1) Host API path for installed Kilo Code
    try {
        const ext = vscode.extensions.getExtension("kilocode.kilo-code");
        if (ext?.extensionPath && fs.existsSync(ext.extensionPath))
            return ext.extensionPath;
    }
    catch {
        // ignore
    }
    // 2) Scan common (and sibling) extensions directories
    for (const dir of extensionDirCandidates()) {
        const hit = findLatestKiloExtFromDir(dir);
        if (hit)
            return hit;
    }
    return undefined;
}
// Leftover symbol for any remaining EXT_DIR references; prefer resolveKiloExtPath().
const EXT_DIR = path.join(os.homedir(), ".vscode-oss/extensions");
'''

NEW_FIND = '''function findLatestKiloExt() {
    return resolveKiloExtPath();
}
'''

NEW_ERR = (
    "vscode.window.showErrorMessage("
    "`Kilo Code KB Patch: Could not find kilocode.kilo-code "
    "(API + dirs: ${extensionDirCandidates().join(\", \")})`);"
)

# Replace stock EXT_DIR (or an older multi-dir helper from a previous install).
replaced_ext = False
patterns = [
    r'function resolveKiloExtensionsDir\(\) \{.*?\nconst EXT_DIR = resolveKiloExtensionsDir\(\);',
    r'const EXT_DIR = path\.join\(os\.homedir\(\), "\.vscode/extensions"\);',
]
for pat in patterns:
    m = re.search(pat, text, flags=re.DOTALL)
    if m:
        text = text[: m.start()] + NEW_RESOLVER + text[m.end() :]
        replaced_ext = True
        break

if not replaced_ext:
    print("missing-ext-dir", file=sys.stderr)
    sys.exit(1)

# Point findLatestKiloExt() at resolveKiloExtPath() (skip FromDir helper if present).
find_pat = r'function findLatestKiloExt\(\) \{.*?\n\}'
if not re.search(find_pat, text, flags=re.DOTALL):
    print("missing-find-latest", file=sys.stderr)
    sys.exit(1)
for m in re.finditer(find_pat, text, flags=re.DOTALL):
    block = m.group(0)
    if "findLatestKiloExtFromDir" in block:
        continue
    if "resolveKiloExtPath" in block:
        break
    text = text[: m.start()] + NEW_FIND + text[m.end() :]
    break

# Clarify the not-found error (stock + intermediate install-script variants).
for old_err in (
    'vscode.window.showErrorMessage("Kilo Code KB Patch: Could not find kilocode.kilo-code-* in ~/.vscode/extensions/");',
    "vscode.window.showErrorMessage(`Kilo Code KB Patch: Could not find kilocode.kilo-code-* in ${EXT_DIR}`);",
):
    if old_err in text:
        text = text.replace(old_err, NEW_ERR, 1)
        break

p.write_text(text, encoding="utf-8")
print("ok")
PY
  then
    warn "Path-discovery auto-patch failed; see README troubleshooting"
    return 0
  fi

  if ! node --check "${js}" 2>/dev/null; then
    warn "Patched ${js} failed syntax check; reinstall the VSIX and re-run"
    return 0
  fi

  ok "Patched API-based Kilo path discovery in ${js}"
}

install_vsix() {
  local vsix="$1"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    warn "Dry-run: skipping install"
    info "Would run: ${EDITOR_BIN} --install-extension \"${vsix}\" --force"
    patch_kb_extension_ext_dir
    return 0
  fi

  info "Installing into ${EDITOR}..."
  "${EDITOR_BIN}" --install-extension "${vsix}" --force \
    || die "Install failed. Try: Extensions -> ... -> Install from VSIX..."
  ok "Extension installed: ${FULL_ID}"

  if "${EDITOR_BIN}" --list-extensions 2>/dev/null | grep -qi "^${FULL_ID}$"; then
    ok "Verified: ${FULL_ID} is listed in ${EDITOR} extensions"
  else
    warn "Install finished but ${FULL_ID} not found in --list-extensions (may need restart)"
  fi

  patch_kb_extension_ext_dir
}

enable_attach_button() {
  if [[ "${ENABLE_ATTACH}" -ne 1 ]]; then
    return 0
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    warn "Dry-run: would set kiloCodeKbPatch.addAttachFileButton=true"
    return 0
  fi

  local user_dir settings result
  user_dir="$(editor_user_dir)"
  settings="${user_dir}/settings.json"
  mkdir -p "${user_dir}"

  if [[ ! -f "${settings}" ]]; then
    printf '{\n  "kiloCodeKbPatch.addAttachFileButton": true\n}\n' > "${settings}"
    ok "Created ${settings} with attach-button enabled"
    return 0
  fi

  result="$(python3 - "${settings}" <<'PY'
import json, sys
path = sys.argv[1]
raw = open(path, "r", encoding="utf-8").read()

def strip_jsonc(s: str) -> str:
    """Strip // and /* */ comments and trailing commas (JSONC-ish)."""
    out = []
    i, n = 0, len(s)
    in_str = False
    esc = False
    while i < n:
        c = s[i]
        if in_str:
            out.append(c)
            if esc:
                esc = False
            elif c == "\\":
                esc = True
            elif c == '"':
                in_str = False
            i += 1
            continue
        if c == '"':
            in_str = True
            out.append(c)
            i += 1
            continue
        if c == "/" and i + 1 < n and s[i + 1] == "/":
            i += 2
            while i < n and s[i] not in "\r\n":
                i += 1
            continue
        if c == "/" and i + 1 < n and s[i + 1] == "*":
            i += 2
            while i + 1 < n and not (s[i] == "*" and s[i + 1] == "/"):
                i += 1
            i = min(i + 2, n)
            continue
        if c == ",":
            j = i + 1
            while j < n and s[j] in " \t\r\n":
                j += 1
            if j < n and s[j] in "}]":
                i += 1
                continue
        out.append(c)
        i += 1
    return "".join(out)

try:
    data = json.loads(strip_jsonc(raw))
except Exception as e:
    print(f"parse-error:{e}")
    sys.exit(0)

if not isinstance(data, dict):
    print("not-object")
    sys.exit(0)

if data.get("kiloCodeKbPatch.addAttachFileButton") is True:
    print("already-set")
    sys.exit(0)

data["kiloCodeKbPatch.addAttachFileButton"] = True
# Comments in the original file are not preserved.
open(path, "w", encoding="utf-8").write(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
print("updated")
PY
)" || true

  case "${result}" in
    already-set)
      ok "settings.json already has attach-button enabled (${settings})"
      ;;
    updated)
      ok "settings.json: kiloCodeKbPatch.addAttachFileButton=true (${settings})"
      warn "If settings.json had comments, they were stripped on write"
      ;;
    parse-error:*|not-object)
      warn "Could not update settings.json automatically (${result})"
      info "Add manually: \"kiloCodeKbPatch.addAttachFileButton\": true"
      ;;
    *)
      warn "Unexpected settings update result: ${result:-empty}"
      info "Add manually: \"kiloCodeKbPatch.addAttachFileButton\": true"
      ;;
  esac
}

print_next_steps() {
  cat <<EOF

${BOLD}${GREEN}Done.${RESET} Next steps in ${EDITOR}:

  1. Command Palette (${BOLD}Cmd+Shift+P${RESET}) -> ${BOLD}Developer: Reload Window${RESET}
     (loads the post-install path-discovery fix)
  2. Command Palette -> ${BOLD}Kilo Code KB Patch: Apply Patches${RESET}
  3. Command Palette -> ${BOLD}Developer: Reload Window${RESET}
     (loads the patched Kilo Code files)
EOF
  if [[ "${ENABLE_ATTACH}" -eq 1 ]]; then
    cat <<EOF
  4. Attach-file (+) setting enabled:
       ${BOLD}"kiloCodeKbPatch.addAttachFileButton": true${RESET}
EOF
  else
    cat <<EOF
  4. Optional: set ${BOLD}"kiloCodeKbPatch.addAttachFileButton": true${RESET}
EOF
  fi
  cat <<EOF

Marketplace: ${MARKETPLACE_ITEM}

After any Kilo Code (or KB Patch) update, re-run Apply Patches / this script.
EOF
}

# ---------- main ----------
main() {
  printf '%s\n' "${BOLD}Kilo Code KB Patch -- macOS installer${RESET}"
  printf '%s\n\n' "Target: ${FULL_ID}  |  ${MARKETPLACE_ITEM}"

  check_macos
  check_tools
  resolve_editor
  check_kilo_code

  if [[ -z "${VERSION}" ]]; then
    fetch_latest_version
  else
    info "Using pinned version: ${VERSION}"
  fi

  fetch_vsix_url "${VERSION}"

  WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/kilo-kb-patch.XXXXXX")"
  local vsix="${WORKDIR}/${EXT_NAME}-${VERSION}.vsix"
  download_vsix "${vsix}"
  install_vsix "${vsix}"
  enable_attach_button
  print_next_steps
}

main
