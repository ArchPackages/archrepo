# ArchPackages pacman repository

A small, signed pacman repository for Arch Linux (x86_64), built from the
ArchPackages package forks (Seafile, Brother, Mattermost Desktop, the Electron
45 runtime, Viber, Signed, strongSwan, Wazuh Agent, the pa-dlna/PipeWire DLNA
stack and the standalone PipeWire RAOP/AirPlay modules) by GitHub Actions and
published on GitHub Pages.

- **Repository URL:** `https://archpackages.github.io/archrepo/$arch`
- **Source:** <https://github.com/ArchPackages/archrepo>
- **Builds:** <https://github.com/ArchPackages/archrepo/actions>

## Installation

### 1. Add the repository

Pacman does not auto-load files from `/etc/pacman.d`, so it needs one `Include`
line in `/etc/pacman.conf`. Keep the repository definition itself in
`/etc/pacman.d/archpackages.conf`:

```ini
[archpackages]
Server = https://archpackages.github.io/archrepo/$arch
SigLevel = Required DatabaseOptional
```

Then add this line to `/etc/pacman.conf`, **above `[omarchy]` and `[extra]`**:

```ini
Include = /etc/pacman.d/archpackages.conf
```

The order matters: pacman uses the first repository that contains a package,
not the one with the highest version. This repository provides
`libwebsockets` 5.1.0, which must take precedence over the 4.5.8 package in
Arch's `[extra]`, `strongswan` 6.2.0-2, which must take precedence over the
6.2.0-1 package in `[extra]` to keep IKEv1 enabled, and `signed` 0.4.0, which
must take precedence over the 0.3.2 package in Omarchy's `[omarchy]`. Put the
`Include` line above both.

`/etc/pacman.conf` is owned by the `pacman` package and may be replaced or
produce a `.pacnew` on updates. Keeping the repository in
`/etc/pacman.d/archpackages.conf` means only the one-line `Include` ever needs
merging; the `[omarchy]`, `[core]`, `[extra]` and `[multilib]` sections remain
untouched.

### 2. Import and trust the signing key

```bash
curl -O https://archpackages.github.io/archrepo/archpackages.asc

sudo pacman-key --add archpackages.asc

FPR=$(gpg --show-keys --with-colons archpackages.asc |
      awk -F: '/^fpr:/ {print $10; exit}')
sudo pacman-key --lsign-key "$FPR"
```

The fingerprint is also shown on
<https://archpackages.github.io/archrepo/>. `gpg` is provided by the `gnupg`
package, which is normally installed on Arch.

### 3. Update and install

```bash
sudo pacman -Syu
sudo pacman -S seafile seafile-client
```

`libsearpc`, a dependency of Seafile, is also provided by this repository and
is installed automatically.

For the Brother printer and scanner:

```bash
sudo pacman -S brother-mfc-l3760cdw brscan5 brscan-skey
```

For Mattermost Desktop:

```bash
sudo pacman -S mattermost-desktop
```

Mattermost Desktop 6.4.x uses Electron 45. Arch does not package `electron45`
yet, so this repository provides the prebuilt `electron45-bin` runtime, which
is installed automatically as `mattermost-desktop`'s dependency.

For Viber:

```bash
sudo pacman -S viber
```

Viber is repackaged from the vendor's official Debian build. It is proprietary
software; review Viber's terms before redistributing it.

For Signed:

```bash
sudo pacman -S signed
```

Signed's recipe comes from Omarchy's package repository but builds the
<https://github.com/MPavleski/signed> fork rather than `omacom/signed`.

For strongSwan with IKEv1 support:

```bash
sudo pacman -S strongswan
```

This build enables IKEv1, which Arch's package disables; it is still needed by
L2TP/IPsec VPN servers and clients that have not moved to IKEv2.

For the Wazuh agent:

```bash
sudo pacman -S wazuh-agent
```

`wazuh-agent` 5.0.0 is repackaged from the official Wazuh RPM, adapted for
systemd and Arch Linux using the AUR `wazuh-agent-5` packaging (see
<https://github.com/ArchPackages/wazuh-agent>). It conflicts with
`wazuh-manager`, and a 5.0 agent requires a Wazuh 5.0 manager. After
installing, set the manager endpoint in `/var/ossec/etc/ossec.conf` and put an
enrollment token in `/var/ossec/etc/enrollment_token` (root:root, `0600`)
before the first start, then enable `wazuh-agent.service`.

For AirPlay and DLNA receivers (for example the Yamaha R-N303D):

```bash
sudo pacman -S python-libpulse pa-dlna pulseaudio-dlna pipewire-raop
```

`python-libpulse`, `pa-dlna` and `pulseaudio-dlna` forward PipeWire/PulseAudio
streams to DLNA renderers and ship the `pulseaudio-dlna.service` user unit
(see <https://github.com/ArchPackages/pa-dlna>). `pipewire-raop` provides the
`libpipewire-module-raop-discover` and `libpipewire-module-raop-sink` AirPlay
modules built for PipeWire 1:1.6.12-1 (see
<https://github.com/ArchPackages/pipewire-raop>). `pipewire-raop` conflicts
with Arch's `pipewire-zeroconf`, which ships the same modules; install only one
of them. When Arch updates PipeWire, the pinned `pipewire-raop` package must be
rebuilt for the new version or `pipewire-zeroconf` used instead.

If Omarchy's `[omarchy]` repository is also enabled, `[archpackages]` must be
listed first in `/etc/pacman.conf`. Pacman uses the first repository that
contains a package, so with `[omarchy]` first it keeps `signed 0.3.2-4` and
never offers `0.4.0-2` from this repository.

If pacman cannot find the `archpackages` database, refresh the sync databases
once:

```bash
sudo pacman -Syy
```

### 4. Verify

```bash
pacman -Q seafile seafile-client libwebsockets libsearpc
pacman -Q mattermost-desktop electron45-bin viber signed strongswan wazuh-agent
pacman -Q python-libpulse pa-dlna pulseaudio-dlna pipewire-raop
```

Expected versions:

```
libwebsockets 5.1.0-1
libsearpc 2:3.3.0-5
seafile 9.0.22-3
seafile-client 9.0.22-1
mattermost-desktop 6.4.3-1
electron45-bin 45.3.4-1
viber 29.7.0.15-1
signed 0.4.0-2
strongswan 6.2.0-2
wazuh-agent 5.0.0-1
python-libpulse 0.7.1-2
pa-dlna 1.2.1-2
pulseaudio-dlna 1-3
pipewire-raop 1.6.12-1
```

Restart the Seafile applet after installing or upgrading it.

## Available packages

| Package | Version | Notes |
|---|---|---|
| `libwebsockets` | 5.1.0-1 | Required by Seafile; shadows Arch's 4.5.8 |
| `libsearpc` | 2:3.3.0-5 | Seafile RPC dependency; ArchPackages fork |
| `seafile` | 9.0.22-3 | Sync daemon |
| `seafile-client` | 9.0.22-1 | Qt 6 desktop applet |
| `brother-mfc-l3760cdw` | 3.5.1-4 | LPR/CUPS printer drivers |
| `brscan5` | 1.7.0_0-1 | SANE scanner driver |
| `brscan-skey` | 0.3.5_0-1 | Scanner S-KEY tool |
| `electron45-bin` | 45.3.4-1 | Electron 45 runtime for Mattermost; provides `electron45` |
| `mattermost-desktop` | 6.4.3-1 | Mattermost Desktop client |
| `viber` | 29.7.0.15-1 | Proprietary Viber desktop client |
| `signed` | 0.4.0-2 | PDF signing app; built from the `MPavleski/signed` fork |
| `strongswan` | 6.2.0-2 | IPsec; IKEv1 enabled, shadows Arch's 6.2.0-1 |
| `wazuh-agent` | 5.0.0-1 | Wazuh 5.0 agent repackaged from the official RPM; conflicts with `wazuh-manager` |
| `python-libpulse` | 0.7.1-2 | Asyncio/ctypes `libpulse` binding used by `pa-dlna` |
| `pa-dlna` | 1.2.1-2 | PipeWire/PulseAudio to DLNA renderer bridge |
| `pulseaudio-dlna` | 1-3 | Metapackage shipping `pulseaudio-dlna.service` |
| `pipewire-raop` | 1.6.12-1 | RAOP/AirPlay modules for PipeWire 1:1.6.12-1; conflicts with `pipewire-zeroconf` |

The repository is x86_64 only.

## Signing

Packages and the pacman database are signed by a dedicated Ed25519 repository
key. The public key is published as
<https://archpackages.github.io/archrepo/archpackages.asc>, and its fingerprint
is shown on the repository index page.

The repository snippet uses `SigLevel = Required DatabaseOptional`, so package
signatures are required and the database signature is verified when present.
Do not replace this with `Optional TrustAll`.

The signing key is kept in the GitHub `signing` environment. If the key is ever
compromised or rotated, the old key will be revoked and a new public key
published.

## Updating the repository

The repository is built manually or by the weekly schedule. To rebuild it now:

```bash
gh workflow run build.yml -R ArchPackages/archrepo
```

or use **Actions → build-pacman-repo → Run workflow** on GitHub. Pushing to
`archrepo/main` also triggers a build.

## How it works

- `.github/workflows/build.yml` has three stages:
  - `build`: checks out the package repos and runs `build.sh` inside an
    `archlinux:base-devel` Docker container, producing unsigned packages.
  - Packaging PGP keys in each package's `keys/pgp/` directory are imported
    into the builder keyring before `makepkg`, so signed upstream tarballs are
    verified rather than skipped.
  - `sign`: runs in the GitHub `signing` environment, imports the private key
    in a throwaway container, signs every package and the pacman database,
    exports the public key, and generates the index page.
  - `deploy`: publishes `repo/` through GitHub Pages.
- Build order is `libwebsockets` → `libsearpc` → `seafile` →
  `seafile-client` → Brother packages → `electron45-bin` →
  `mattermost-desktop` → `viber` → `signed` → `strongswan` →
  `python-libpulse` → `pa-dlna` → `pulseaudio-dlna` → `pipewire-raop` →
  `wazuh-agent`, installing local packages before their dependents.
- `pipewire-raop` is built from the upstream PipeWire tag matching the
  container's `pipewire=1:1.6.12-1` and pins that exact dependency; it must be
  bumped together with PipeWire (or replaced by `pipewire-zeroconf`).
- Builds are differential. Package outputs and per-package fingerprints are
  cached across workflow runs (`repo/x86_64` and `state` in the Actions cache).
  A package is rebuilt only when its packaging source tree, `build.sh`, or a
  local dependency changes; unchanged packages are reused, including on a cold
  cache where matching versions are seeded from the currently published
  repository. Local dependents are rebuilt when their dependency changes.
- Debug packages are excluded from the published repository.

Package sources:

- <https://github.com/ArchPackages/libwebsockets>
- <https://github.com/ArchPackages/seafile>
- <https://github.com/ArchPackages/seafile-client>
- <https://github.com/ArchPackages/brother>
- <https://github.com/ArchPackages/libsearpc>
  (forked from <https://aur.archlinux.org/packages/libsearpc>)
- <https://github.com/ArchPackages/electron45-bin>
  (forked from <https://aur.archlinux.org/packages/electron45-bin>)
- <https://github.com/ArchPackages/mattermost-desktop>
  (forked from <https://archlinux.org/packages/extra/x86_64/mattermost-desktop/>)
- <https://github.com/ArchPackages/viber>
  (forked from <https://aur.archlinux.org/packages/viber>)
- <https://github.com/ArchPackages/signed>
  (recipe forked from
  <https://github.com/omacom/omarchy-pkgs/tree/master/pkgbuilds/signed>;
  source is <https://github.com/MPavleski/signed>)
- <https://github.com/ArchPackages/strongswan>
  (forked from
  <https://gitlab.archlinux.org/archlinux/packaging/packages/strongswan>;
  IKEv1 enabled)
- <https://github.com/ArchPackages/pa-dlna>
  (AUR packaging forks of `python-libpulse`, `pa-dlna` and `pulseaudio-dlna`)
- <https://github.com/ArchPackages/pipewire-raop>
  (standalone RAOP/AirPlay modules built from the upstream PipeWire 1.6.12
  tag; conflicts with `pipewire-zeroconf`)
- <https://github.com/ArchPackages/wazuh-agent>
  (repackaged from the official Wazuh 5.x RPM; packaging based on AUR
  `wazuh-agent-5`)

## Troubleshooting

### `Maximum file size exceeded`

Pacman limits a download to the package size recorded in the synced database.
Immediately after a repository rebuild, GitHub Pages can briefly serve a cached
database and a package file from different builds. If the package file is
larger than the size in the database, libcurl stops with:

```
Maximum file size exceeded
```

Refresh the sync database and retry:

```bash
sudo rm -f /var/lib/pacman/sync/archpackages.db*
sudo pacman -Syy
sudo pacman -Syu
```

If it persists, wait a few minutes for the Pages CDN cache to expire and repeat.
Removing the sync database is safe; installed packages and the trusted key are
unaffected.
