# nixon CLI body (packaged via pkgs.writeShellApplication, which supplies the
# bash shebang and `set -o errexit -o nounset -o pipefail`).
VERSION="0.1.0"

NIXON_DOTFILES="${NIXON_DOTFILES:-${DOTFILES:-$PWD}}"
NIXON_PACKAGES_FILE="${NIXON_PACKAGES_FILE:-packages.txt}"
NIXON_NIXPKGS_INPUT="${NIXON_NIXPKGS_INPUT:-nixpkgs}"
NIXON_SWITCH_CMD="${NIXON_SWITCH_CMD:-}"

resolve_pkg_file() {
  if [[ "$NIXON_PACKAGES_FILE" == /* ]]; then
    printf '%s\n' "$NIXON_PACKAGES_FILE"
  else
    printf '%s/%s\n' "$NIXON_DOTFILES" "$NIXON_PACKAGES_FILE"
  fi
}

usage() {
  cat <<'EOF'
Usage:
  nixon add [--no-switch] [--no-check] <pkg...>   Add package(s) and switch
  nixon rm [--no-switch] <pkg...>                 Remove package(s) and switch
  nixon list                                      List managed packages
  nixon search <query...>                         Search packages in pinned nixpkgs
  nixon --version                                 Show version

Options:
  -n, --no-switch   Edit packages file without running the switch command
  --no-check        Skip nixpkgs existence check on add
  -h, --help        Show this help message

Environment:
  NIXON_DOTFILES        Path to dotfiles flake repo (fallback: DOTFILES, then $PWD)
  NIXON_PACKAGES_FILE   Packages list file (default: packages.txt, relative to NIXON_DOTFILES)
  NIXON_NIXPKGS_INPUT   Flake input name to check/search against (default: nixpkgs)
  NIXON_SWITCH_CMD      Command to apply changes (default: nix run "$NIXON_DOTFILES#switch")
EOF
}

die() {
  printf 'nixon: %s\n' "$*" >&2
  exit 1
}

require_pkg_file() {
  local pkg_file=$1
  [[ -f "$pkg_file" ]] || die "packages file not found: $pkg_file"
}

validate_name() {
  local pkg=$1
  [[ "$pkg" =~ ^[A-Za-z0-9_+.-]+$ ]] || die "invalid package name: $pkg"
}

# Check whether target package name (first token before `#`) exists in pkg_file.
has_pkg() {
  local pkg_file=$1 target=$2 line name
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    name="${line%"${line##*[![:space:]]}"}"
    [[ "$name" == "$target" ]] && return 0
  done < "$pkg_file"
  return 1
}

# Preserve leading `#` header comments, then sort package lines alphabetically.
rewrite_sorted() {
  local pkg_file=$1 tmp_header tmp_body in_header=1 line
  tmp_header=$(mktemp)
  tmp_body=$(mktemp)

  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$in_header" -eq 1 && "$line" == \#* ]]; then
      printf '%s\n' "$line" >> "$tmp_header"
    else
      in_header=0
      [[ -n "${line//[[:space:]]/}" ]] && printf '%s\n' "$line" >> "$tmp_body"
    fi
  done < "$pkg_file"

  {
    cat "$tmp_header"
    LC_ALL=C sort "$tmp_body"
  } > "$pkg_file"

  rm -f "$tmp_header" "$tmp_body"
}

backup_file=""
active_pkg_file=""

rollback() {
  if [[ -n "$backup_file" && -f "$backup_file" && -n "$active_pkg_file" ]]; then
    cp "$backup_file" "$active_pkg_file"
    printf 'nixon: restored %s\n' "$active_pkg_file" >&2
  fi
  rm -f "$backup_file"
}

begin_tx() {
  active_pkg_file=$1
  backup_file=$(mktemp)
  cp "$active_pkg_file" "$backup_file"
  trap rollback EXIT INT TERM
}

commit_tx() {
  rm -f "$backup_file"
  backup_file=""
  active_pkg_file=""
  trap - EXIT INT TERM
}

run_switch() {
  if [[ -n "$NIXON_SWITCH_CMD" ]]; then
    NIXON_DOTFILES="$NIXON_DOTFILES" sh -c "$NIXON_SWITCH_CMD"
  else
    nix run "$NIXON_DOTFILES#switch"
  fi
}

cmd_add() {
  local pkg_file
  pkg_file=$(resolve_pkg_file)
  require_pkg_file "$pkg_file"

  local do_switch=1 do_check=1
  local -a pkgs=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --no-switch|-n) do_switch=0 ;;
      --no-check) do_check=0 ;;
      -h|--help) usage; return 0 ;;
      -*) die "unknown option: $1" ;;
      *) pkgs+=("$1") ;;
    esac
    shift
  done
  [[ ${#pkgs[@]} -gt 0 ]] || die "usage: nixon add [--no-switch] [--no-check] <pkg...>"

  local -a to_add=()
  local pkg seen existing
  for pkg in "${pkgs[@]}"; do
    validate_name "$pkg"
    seen=0
    for existing in "${to_add[@]}"; do
      [[ "$existing" == "$pkg" ]] && seen=1 && break
    done
    [[ "$seen" -eq 1 ]] && continue
    if has_pkg "$pkg_file" "$pkg"; then
      printf 'nixon: already present: %s\n' "$pkg"
      continue
    fi
    if [[ "$do_check" -eq 1 ]]; then
      printf 'nixon: checking %s#%s...\n' "$NIXON_NIXPKGS_INPUT" "$pkg"
      if ! nix eval --inputs-from "$NIXON_DOTFILES" "$NIXON_NIXPKGS_INPUT#$pkg.drvPath" >/dev/null; then
        die "package not found or not allowed in $NIXON_NIXPKGS_INPUT: $pkg"
      fi
    fi
    to_add+=("$pkg")
  done

  if [[ ${#to_add[@]} -eq 0 ]]; then
    printf 'nixon: nothing to add\n'
    return 0
  fi

  begin_tx "$pkg_file"
  for pkg in "${to_add[@]}"; do
    printf '%s\n' "$pkg" >> "$pkg_file"
  done
  rewrite_sorted "$pkg_file"
  printf 'nixon: added %s\n' "${to_add[*]}"

  if [[ "$do_switch" -eq 1 ]]; then
    run_switch
  fi
  commit_tx
}

cmd_rm() {
  local pkg_file
  pkg_file=$(resolve_pkg_file)
  require_pkg_file "$pkg_file"

  local do_switch=1
  local -a pkgs=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --no-switch|-n) do_switch=0 ;;
      -h|--help) usage; return 0 ;;
      -*) die "unknown option: $1" ;;
      *) pkgs+=("$1") ;;
    esac
    shift
  done
  [[ ${#pkgs[@]} -gt 0 ]] || die "usage: nixon rm [--no-switch] <pkg...>"

  local pkg
  for pkg in "${pkgs[@]}"; do
    validate_name "$pkg"
    has_pkg "$pkg_file" "$pkg" || die "package not in $(basename "$pkg_file"): $pkg"
  done

  begin_tx "$pkg_file"
  local tmp_out line trimmed name drop
  tmp_out=$(mktemp)
  while IFS= read -r line || [[ -n "$line" ]]; do
    trimmed="${line%%#*}"
    trimmed="${trimmed#"${trimmed%%[![:space:]]*}"}"
    name="${trimmed%"${trimmed##*[![:space:]]}"}"
    drop=0
    for pkg in "${pkgs[@]}"; do
      if [[ "$name" == "$pkg" ]]; then
        drop=1
        break
      fi
    done
    [[ "$drop" -eq 0 ]] && printf '%s\n' "$line" >> "$tmp_out"
  done < "$pkg_file"
  mv "$tmp_out" "$pkg_file"
  rewrite_sorted "$pkg_file"
  printf 'nixon: removed %s\n' "${pkgs[*]}"

  if [[ "$do_switch" -eq 1 ]]; then
    run_switch
  fi
  commit_tx
}

cmd_list() {
  local pkg_file
  pkg_file=$(resolve_pkg_file)
  require_pkg_file "$pkg_file"

  local line
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" == \#* || -z "${line//[[:space:]]/}" ]] && continue
    printf '%s\n' "$line"
  done < "$pkg_file"
}

cmd_search() {
  [[ $# -gt 0 ]] || die "usage: nixon search <query...>"
  nix search --inputs-from "$NIXON_DOTFILES" "$NIXON_NIXPKGS_INPUT" "$@"
}

subcmd="${1:-}"
shift || true
case "$subcmd" in
  add) cmd_add "$@" ;;
  rm|remove) cmd_rm "$@" ;;
  list|ls) cmd_list "$@" ;;
  search) cmd_search "$@" ;;
  -V|--version) printf 'nixon %s\n' "$VERSION" ;;
  -h|--help|"") usage ;;
  *) die "unknown command: $subcmd (try 'nixon --help')" ;;
esac
