#!/usr/bin/env bash
set -euo pipefail

# Download the authenticated .dsc and its tarballs into the current directory.
package=${1:?expected an Ubuntu source package}
mode=${2:?expected --newer-than or --exact}
version=${3:?expected a source version}
snapshot=${4:-}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

options=(
  -o "Dir::Etc::sourcelist=$tmp/resolute.list" -o Dir::Etc::sourceparts=-
  -o "Dir::State::lists=$tmp/lists" -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache=
  -o APT::Update::Error-Mode=any
)

load_indexes() {
  local archive=$1 security=$2 validity=${3:-}
  local trust="signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg"
  mkdir -p "$tmp/lists/partial"
  cat > "$tmp/resolute.list" <<EOF
deb-src [$trust $validity] $archive resolute main
deb-src [$trust $validity] $archive resolute-updates main
deb-src [$trust $validity] $security resolute-security main
EOF
  apt-get "${options[@]}" update
  versions=$(apt-cache "${options[@]}" showsrc --only-source "$package" | sed -n 's/^Version: //p')
}

load_indexes https://archive.ubuntu.com/ubuntu https://security.ubuntu.com/ubuntu
case "$mode" in
  --newer-than)
    [[ -n "$versions" ]] || { echo "Missing $package in Resolute" >&2; exit 1; }
    best=$version
    for candidate in $versions; do
      if dpkg --compare-versions "$candidate" gt "$best"; then best=$candidate; fi
    done
    if [[ "$best" == "$version" ]]; then
      echo "No newer Ubuntu source than $package $version."
      exit 0
    fi
    version=$best
    ;;
  --exact)
    if ! grep -Fxq -- "$version" <<< "$versions"; then
      [[ "$snapshot" =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || { echo "Expected an Ubuntu snapshot timestamp" >&2; exit 1; }
      archive="https://snapshot.ubuntu.com/ubuntu/$snapshot"
      load_indexes "$archive" "$archive" check-valid-until=no
    fi
    ;;
  *) echo "Unknown source selection mode: $mode" >&2; exit 2 ;;
esac

apt-get "${options[@]}" source --only-source --download-only "$package=$version"
test -s "${package}_${version#*:}.dsc"
