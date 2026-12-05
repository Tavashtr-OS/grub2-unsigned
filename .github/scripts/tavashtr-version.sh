# The lookup already selects binaries from the exact Ubuntu source version.
latest_ubuntu_binary_version() (
  binary_base=$1
  tab=$(printf '\t')
  while IFS="$tab" read -r _binary _arch version _suite; do
    if dpkg --compare-versions "$version" gt "$binary_base"; then
      binary_base=$version
    fi
  done < "$2"
  printf '%s\n' "$binary_base"
)
