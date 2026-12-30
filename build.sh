#!/usr/bin/env bash
set -euo pipefail

WORK=/work
OUT="$WORK/out"
REPO="$WORK/repo"
STATE="$WORK/state"

if [[ ! -f /etc/arch-release ]]; then
  echo "error: build.sh must run inside an Arch Linux container" >&2
  exit 1
fi

echo '==> Updating Arch container'
if ! pacman -Syu --noconfirm --needed; then
  pacman-key --init
  pacman-key --populate archlinux
  pacman -Syu --noconfirm --needed
fi
pacman -S --noconfirm --needed base-devel git sudo gnupg

if ! id builder >/dev/null 2>&1; then
  useradd -m builder
fi
echo 'builder ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/builder
chmod 440 /etc/sudoers.d/builder

cd "$WORK"
mkdir -p "$OUT" "$REPO/x86_64" "$STATE"
chown -R builder:builder "$WORK"

SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
BUILD_HASH="$(sha256sum "$SCRIPT_PATH" | cut -d' ' -f1)"

declare -A FINGERPRINTS=()
declare -A REBUILT=()
UNITS=()

# Fingerprint the package directory as it currently exists. In CI the package
# repositories are checked out cleanly, so the tracked tree hash is sufficient;
# the HEAD diff also catches uncommitted local changes.
source_hash() {
  local dir="$WORK/$1"
  local gitroot rel

  if gitroot="$(git -c safe.directory='*' -C "$dir" rev-parse --show-toplevel 2>/dev/null)"; then
    rel="$(realpath --relative-to="$gitroot" "$dir")"
    {
      git -c safe.directory='*' -C "$gitroot" ls-files -s -z -- "$rel"
      git -c safe.directory='*' -C "$gitroot" diff --binary HEAD -- "$rel"
    } | sha256sum | cut -d' ' -f1
  else
    (
      cd "$dir"
      find . \
        -path ./.git -prune -o \
        -path ./src -prune -o \
        -path ./pkg -prune -o \
        -path ./out -prune -o \
        -type f ! -name '*.pkg.tar.zst' -print0 |
        sort -z | xargs -0 -r sha256sum
    ) | sha256sum | cut -d' ' -f1
  fi
}

pkgbuild_var() {
  local srcinfo="$1" key="$2"
  awk -v key="$key" '$0 ~ "^[[:space:]]*" key " = " {
    sub("^[[:space:]]*" key " = ", "")
    print
    exit
  }' <<<"$srcinfo"
}

build_pkg() {
  local dir="$1"
  echo "==> Building $dir"
  ( cd "$WORK/$dir" && \
    if compgen -G 'keys/pgp/*.asc' >/dev/null; then
      sudo -u builder -H gpg --batch --quiet --import keys/pgp/*.asc
    fi && \
    rm -f "$OUT"/*.pkg.tar.zst && \
    sudo -u builder -H env PKGDEST="$OUT" \
      makepkg -f -s --noconfirm --noprogressbar )
}

install_unit_files() {
  local unit="$1"
  local packages_file="$STATE/$unit.packages"
  local files=()
  local f

  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    files+=("$REPO/x86_64/$f")
  done < "$packages_file"

  if ((${#files[@]} == 0)); then
    echo "error: no packages recorded for $unit" >&2
    exit 1
  fi
  pacman -U --noconfirm "${files[@]}"
}

# process_unit UNIT SOURCE_DIR INSTALL DEPS
#
# A unit is rebuilt when its source packaging tree, build script, or any local
# dependency fingerprint changes. On a cold cache, an existing package from the
# published repository is reused if its version matches the local PKGBUILD, so
# the first differential run does not rebuild unchanged packages.
process_unit() {
  local unit="$1"
  local dir="$2"
  local install="$3"
  local deps="$4"

  UNITS+=("$unit")

  local srcinfo pkgname pkgver pkgrel arch expected
  srcinfo="$(cd "$WORK/$dir" && sudo -u builder -H makepkg --printsrcinfo)"
  pkgname="$(pkgbuild_var "$srcinfo" pkgname)"
  pkgver="$(pkgbuild_var "$srcinfo" pkgver)"
  pkgrel="$(pkgbuild_var "$srcinfo" pkgrel)"
  arch="$(uname -m)"
  expected="${pkgname}-${pkgver}-${pkgrel}-${arch}.pkg.tar.zst"

  local dep d dep_fp=''
  for d in $deps; do
    dep_fp+="|dep:$d=${FINGERPRINTS[$d]}"
  done

  local fingerprint
  fingerprint="$(printf 'v1\nunit:%s\nsource:%s\nbuild:%s%s\n' \
    "$unit" "$(source_hash "$dir")" "$BUILD_HASH" "$dep_fp" \
    | sha256sum | cut -d' ' -f1)"
  FINGERPRINTS[$unit]="$fingerprint"

  local fp_file="$STATE/$unit.fingerprint"
  local packages_file="$STATE/$unit.packages"
  local old_fp=''
  [[ -f "$fp_file" ]] && old_fp="$(<"$fp_file")"

  local reuse=false reason=''
  if [[ -n "$old_fp" && "$old_fp" == "$fingerprint" && -s "$packages_file" ]]; then
    local all_present=true
    local f
    while IFS= read -r f; do
      [[ -z "$f" || -f "$REPO/x86_64/$f" ]] || all_present=false
    done < "$packages_file"
    if [[ "$all_present" == true ]]; then
      reuse=true
      reason='unchanged'
    else
      reason='cached package is missing'
    fi
  elif [[ -z "$old_fp" && -f "$REPO/x86_64/$expected" ]]; then
    local dep_rebuilt=false
    for d in $deps; do
      if [[ "${REBUILT[$d]:-0}" == 1 ]]; then
        dep_rebuilt=true
      fi
    done
    if [[ "$dep_rebuilt" == false ]]; then
      reuse=true
      reason='matches existing package version'
      printf '%s\n' "$expected" > "$packages_file"
    else
      reason='local dependency changed'
    fi
  else
    reason='source, build script or dependency changed'
  fi

  if [[ "$reuse" == true ]]; then
    printf '%s\n' "$fingerprint" > "$fp_file"
    echo "==> Keeping $unit $pkgver-$pkgrel ($reason)"
    REBUILT[$unit]=0
    if [[ "$install" == yes ]]; then
      install_unit_files "$unit"
    fi
    return
  fi

  echo "==> Building $unit $pkgver-$pkgrel ($reason)"

  # Remove artifacts from earlier versions of this unit. The version in a
  # package filename always starts with a digit; matching that avoids treating
  # e.g. seafile-client as an old copy of seafile.
  find "$REPO/x86_64" -maxdepth 1 -type f \
    -name "${pkgname}-[0-9]*.pkg.tar.zst" -delete
  if [[ -f "$packages_file" ]]; then
    while IFS= read -r f; do
      [[ -n "$f" ]] && rm -f "$REPO/x86_64/$f"
    done < "$packages_file"
  fi

  build_pkg "$dir"

  local new_files=()
  local f base clean
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    base="$(basename "$f")"
    # makepkg includes an epoch in the filename, but ':' is not allowed on
    # GitHub Pages/artifacts. The epoch stays in the package metadata.
    clean="$(printf '%s' "$base" | sed -E 's/-[0-9]+:/-/')"
    mv -f "$f" "$REPO/x86_64/$clean"
    new_files+=("$clean")
  done < <(find "$OUT" -maxdepth 1 -type f \
             -name "${pkgname}-*.pkg.tar.zst" ! -name '*-debug-*' | sort)

  if ((${#new_files[@]} == 0)); then
    echo "error: no built package matched $pkgname" >&2
    exit 1
  fi

  printf '%s\n' "${new_files[@]}" > "$packages_file"
  printf '%s\n' "$fingerprint" > "$fp_file"
  REBUILT[$unit]=1

  if [[ "$install" == yes ]]; then
    install_unit_files "$unit"
  fi
}

# Dependency order matters: libsearpc and libwebsockets must be installed
# before seafile, seafile-client needs local seafile, brscan-skey needs local
# brscan5, mattermost-desktop needs the local electron45-bin provider, and
# pa-dlna needs the local python-libpulse package.
process_unit libwebsockets       src/libwebsockets                   yes ''
process_unit libsearpc           src/libsearpc                       yes ''
process_unit seafile             src/seafile                         yes 'libwebsockets libsearpc'
process_unit seafile-client      src/seafile-client                  no  'seafile'
process_unit brother-mfc-l3760cdw src/brother/printer               no  ''
process_unit brscan5             src/brother/scanner                 yes ''
process_unit brscan-skey         src/brother/scanner/brscan-skey     no  'brscan5'
process_unit electron45-bin      src/electron45-bin                  yes ''
process_unit mattermost-desktop  src/mattermost-desktop              no  'electron45-bin'
process_unit viber               src/viber                           no  ''
process_unit signed              src/signed                          no  ''
process_unit strongswan          src/strongswan                      no  ''
process_unit python-libpulse     src/pa-dlna/python-libpulse         yes ''
process_unit pa-dlna             src/pa-dlna/pa-dlna                 yes 'python-libpulse'
process_unit pulseaudio-dlna     src/pa-dlna/pulseaudio-dlna         no  'pa-dlna python-libpulse'
process_unit pipewire-raop       src/pipewire-raop                   no  ''
process_unit wazuh-agent         src/wazuh-agent                     no  ''

echo '==> Pruning stale packages'
declare -A KEEP=()
shopt -s nullglob
for unit in "${UNITS[@]}"; do
  packages_file="$STATE/$unit.packages"
  [[ -f "$packages_file" ]] || continue
  while IFS= read -r f; do
    [[ -n "$f" ]] && KEEP["$f"]=1
  done < "$packages_file"
done

for pkg in "$REPO"/x86_64/*.pkg.tar.zst; do
  name="$(basename "$pkg")"
  if [[ -z "${KEEP[$name]:-}" ]]; then
    echo "    removing stale $name"
    rm -f "$pkg" "$pkg.sig"
  fi
done

echo '==> Staging packages'
touch "$REPO/.nojekyll"
chmod -R a+rX "$REPO"

echo '==> Done'
find "$REPO" -maxdepth 2 -type f -printf '%P\n' | sort
