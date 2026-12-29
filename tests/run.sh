#!/usr/bin/env bash
set -euo pipefail

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

pkg_file="$tmp/packages.txt"
cat > "$pkg_file" <<'EOF'
# Managed CLI packages
# Inline comments stay attached on sort.
fd
jq # json processor
ripgrep
EOF
cp "$pkg_file" "$tmp/orig.txt"

export NIXON_DOTFILES="$tmp"
export NIXON_PACKAGES_FILE="packages.txt"

echo "1. help and version"
nixon --help >/dev/null
nixon --version | grep -q '^nixon '

echo "2. list"
list_out=$(nixon list)
expected_list=$'fd\njq # json processor\nripgrep'
[[ "$list_out" == "$expected_list" ]]

echo "3. add with --no-check and custom switch command"
marker="$tmp/switched"
NIXON_SWITCH_CMD="touch '$marker'" nixon add --no-check bat eza bat
[[ -f "$marker" ]]

expected_after_add=$(cat <<'EOF'
# Managed CLI packages
# Inline comments stay attached on sort.
bat
eza
fd
jq # json processor
ripgrep
EOF
)
diff -u <(printf '%s\n' "$expected_after_add") "$pkg_file"

echo "4. duplicate add does not run switch"
rm -f "$marker"
NIXON_SWITCH_CMD="touch '$marker'" nixon add --no-check bat
[[ ! -f "$marker" ]]

echo "5. rollback on failed switch during add"
cp "$pkg_file" "$tmp/before-fail.txt"
if NIXON_SWITCH_CMD="exit 1" nixon add --no-check tree 2>/dev/null; then
  echo "FAIL: expected add to fail when switch fails" >&2
  exit 1
fi
diff -u "$tmp/before-fail.txt" "$pkg_file"

echo "6. reject invalid package name"
if nixon add --no-check --no-switch "bad/name" 2>/dev/null; then
  echo "FAIL: expected invalid package name to fail" >&2
  exit 1
fi

echo "7. rm restores original list"
rm -f "$marker"
NIXON_SWITCH_CMD="touch '$marker'" nixon rm bat eza
[[ -f "$marker" ]]
diff -u "$tmp/orig.txt" "$pkg_file"

echo "8. rollback on failed switch during rm"
if NIXON_SWITCH_CMD="exit 1" nixon rm fd 2>/dev/null; then
  echo "FAIL: expected rm to fail when switch fails" >&2
  exit 1
fi
diff -u "$tmp/orig.txt" "$pkg_file"

echo "9. rm missing package fails"
if nixon rm --no-switch nonexistent 2>/dev/null; then
  echo "FAIL: expected missing package rm to fail" >&2
  exit 1
fi

echo "ALL TESTS PASSED"
