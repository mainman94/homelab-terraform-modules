#!/usr/bin/env bash
# Renovate postUpgradeTasks hook (see renovate.json).
#
# A provider bump in modules/<m> also has to refresh that module's README docs
# and bump its VERSION, or the terraform_docs and version-bump checks fail and
# someone pushes to the Renovate branch by hand, after which Renovate stops
# rebasing it.
#
# Renovate leaves its edits uncommitted, so `git diff HEAD` shows them. It
# rebuilds the branch from main on every update, so this runs against a clean
# base each time and bumps VERSION exactly once.
set -euo pipefail

# Same filter as changed-modules.sh, but against the working tree.
modules=$(git diff --name-only HEAD -- 'modules/*/*.tf' 'modules/*/**/*.tf' | awk -F/ '{print $2}' | sort -u)
[ -z "$modules" ] && exit 0

# Renovate's slim image has no terraform-docs: fetch the version mise.toml
# pins (so it matches CI) and verify it against the release checksums.
version=$(sed -nE 's/^terraform-docs = "(.*)"/\1/p' mise.toml)
os=$(uname -s | tr '[:upper:]' '[:lower:]')
arch=$(uname -m)
case $arch in x86_64) arch=amd64 ;; aarch64) arch=arm64 ;; esac
tarball="terraform-docs-v$version-$os-$arch.tar.gz"
url="https://github.com/terraform-docs/terraform-docs/releases/download/v$version"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/$tarball" "$url/$tarball"
curl -fsSL -o "$tmp/sums" "$url/terraform-docs-v$version.sha256sum"
(cd "$tmp" && grep " $tarball\$" sums | sha256sum -c -)
tar -xzf "$tmp/$tarball" -C "$tmp" terraform-docs

for m in $modules; do
  "$tmp/terraform-docs" markdown table --output-file README.md --output-mode inject "modules/$m"
  if git diff --quiet HEAD -- "modules/$m/VERSION"; then
    # shortcut: always a minor bump (what #26 did for a provider bump); a breaking provider major still needs a hand-set VERSION.
    IFS=. read -r major minor _ <"modules/$m/VERSION"
    echo "$major.$((minor + 1)).0" >"modules/$m/VERSION"
  fi
done
