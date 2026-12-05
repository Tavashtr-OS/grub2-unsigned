#!/usr/bin/env bash
set -euo pipefail

# Run from the Tavashtr package root after fetching origin/ubuntu-resolute.
changelog=debian/changelog
ubuntu_ref=origin/ubuntu-resolute
script_dir=$(dirname "$0")

# shellcheck source=.github/scripts/tavashtr-version.sh
. "$script_dir/tavashtr-version.sh"

fail() {
  printf 'release-tavashtr-changelog: %s\n' "$*" >&2
  exit 1
}

[[ $(git symbolic-ref --quiet --short HEAD) == tavashtr ]] ||
  fail 'expected a checkout of the tavashtr branch'
[[ $(dpkg-parsechangelog --file "$changelog" --show-field Distribution) == UNRELEASED ]] ||
  fail 'the top changelog entry must be UNRELEASED'

source_package=$(dpkg-parsechangelog --file "$changelog" --show-field Source)
previous_version=$(dpkg-parsechangelog --file "$changelog" --offset 1 --count 1 --show-field Version)

entry_commit=HEAD
if [[ -n "$previous_version" ]]; then
  entry_commit=$(git log -1 --first-parent --format=%H \
    -S "$source_package ($previous_version) " -- "$changelog")
  [[ -n "$entry_commit" ]] || fail "cannot find the commit for $previous_version"
fi

# Use the upstream snapshot integrated into this release, even if sync has advanced.
ubuntu_commit=$(git merge-base "$entry_commit" "$ubuntu_ref")

tmpdir=$(mktemp -d debian/.release-tavashtr.XXXXXX)
trap 'rm -rf -- "$tmpdir"' EXIT

git show "$ubuntu_commit:$changelog" > "$tmpdir/ubuntu-changelog"
ubuntu_package=$(dpkg-parsechangelog --file "$tmpdir/ubuntu-changelog" --show-field Source)
[[ "$ubuntu_package" == "$source_package" ]] ||
  fail "package mismatch: Ubuntu has '$ubuntu_package', Tavashtr has '$source_package'"
ubuntu_version=$(dpkg-parsechangelog --file "$tmpdir/ubuntu-changelog" --show-field Version)
[[ ! "$ubuntu_version" =~ \+0tavashtr[0-9]+$ ]] ||
  fail "Ubuntu version already has a Tavashtr suffix: $ubuntu_version"

bash "$script_dir/lookup-ubuntu-binaries.sh" "$source_package" "$ubuntu_version" amd64 \
  --allow-empty > "$tmpdir/ubuntu-binaries.tsv"
binary_base=$(latest_ubuntu_binary_version "$ubuntu_version" "$tmpdir/ubuntu-binaries.tsv")

suffix=+0tavashtr1
if [[ "$previous_version" =~ ^(.+)\+0tavashtr([0-9]+)$ ]]; then
  suffix=+0tavashtr$((10#${BASH_REMATCH[2]} + 1))
fi

new_version="${ubuntu_version}${suffix}"

dpkg --compare-versions "$new_version" gt "$binary_base" ||
  fail "generated version $new_version must be higher than Ubuntu version $binary_base"
if [[ -n "$previous_version" ]]; then
  dpkg --compare-versions "$new_version" gt "$previous_version" ||
    fail "generated version $new_version must be higher than previous version $previous_version"
fi

edited="$tmpdir/tavashtr-changelog"
perl - "$new_version" "$changelog" > "$edited" <<'PERL'
my $version = shift;
my $header = <>;
$header =~ s/\([^()]*\)([ \t]+)UNRELEASED(?=;)/($version)${1}tavashtr/
    or die "Cannot update the UNRELEASED changelog header\n";
print $header;

my $body = <>;
while (defined $body && $body =~ /^\s*$/) {
    print $body;
    $body = <>;
}
die "The UNRELEASED entry has no change text\n" if !defined $body || $body =~ /^ -- /;
print "  [ From Tavashtr ]\n" unless $body =~ /^\s+\[ From Tavashtr \]\s*$/;
print $body;
print while <>;
PERL

[[ $(dpkg-parsechangelog --file "$edited" --show-field Version) == "$new_version" &&
   $(dpkg-parsechangelog --file "$edited" --show-field Distribution) == tavashtr ]] ||
  fail 'the edited changelog did not parse as the expected release'
chmod --reference="$changelog" "$edited"
mv -- "$edited" "$changelog"
printf 'Prepared Tavashtr release %s from Ubuntu source %s.\n' "$new_version" "$ubuntu_version"
