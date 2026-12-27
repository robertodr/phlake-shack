# Nix Configuration
This repository is home to the nix code that builds my systems.

[_The simpler, the better_](https://discourse.nixos.org/t/how-do-i-modularize-configuration-snippets-to-modules/37512/3)

## Hosts and installation runbooks

| Host | Profile | Hardware / role | Runbook |
| --- | --- | --- | --- |
| `kellanved` | `nixosConfigurations.kellanved`, `homes/roberto-at-kellanved` | Framework 13 AMD daily-driver laptop | Existing local workflow |
| `dancer` | `nixosConfigurations.dancer`, `homes/roberto-at-dancer` | ThinkPad X1 Carbon with attended encrypted boot | [Operation and recovery](docs/hosts/dancer.md) |
| `crokus` | `homeConfigurations."robertoeikas@crokus"` | Apple Silicon Mac; standalone Home Manager terminal/development home | [Home Manager adoption and updates](docs/hosts/crokus-home-manager.md) |

Crokus uses standalone Home Manager without sudo, not NixOS/deploy-rs or macOS
system management. Its runbook covers adoption, shell/signing recovery and updates.
The NixOS installation/imperative notes below are not Crokus bootstrap instructions.

Dancer builds deploy-rs upgrades remotely over the LAN. It uses ordinary OpenSSH
over LAN/Tailscale but still needs local disk-passphrase entry after every reboot.
Routine updates never require reinstallation or formatting. See its runbook for
maintenance checks and recovery, and the
[package/cache notes](docs/development/binary-cache.md) for cache selections.

## Mistral Vibe in T3 Code

Kellanved and Dancer install `vibe` and `vibe-acp` through Home Manager's
`programs.mistral-vibe` module. This setup leaves `~/.vibe/config.toml` unmanaged
so Vibe can write its own settings. After switching, run `vibe --setup` as
`roberto` on each host you want to use; over SSH on Dancer, choose device-code
sign-in if prompted. Keep credentials out of Nix settings.

No plugin is needed: T3 Code [supports local ACP agents](https://github.com/pingdotgg/t3code/blob/v0.1.18/docs/user/providers-acp.md).
In the T3 Code environment for that host, go to **Settings → Providers → Add
provider → Set up manually → Run a local command**. Name it **Mistral Vibe** and
use `/etc/profiles/per-user/roberto/bin/vibe-acp` with no arguments. This uses the
Nix-managed binary instead of downloading a separate copy from the ACP Registry.
For Dancer, select the [paired environment](docs/hosts/dancer.md#t3-code-over-ssh)
before adding the provider so Vibe runs and reads its credentials on Dancer.

## imperative actions
* Activate the SSH agent in 1password
* Enable system authentication in 1password
* Copy backed-up ssh keys for sops
* enroll fingerprints `for finger in {left,right}-{index,middle}-finger; fprintd-enroll -f "$finger" "$USER"; end`
* Log in to atuin and sync
* Ferdium: import data, uncheck "Launch Ferdium on start", "Always show Ferdium in system tray", and "Enable updates".
* Import Thunderbird data
* Zoom configuration according to https://github.com/YaLTeR/niri/discussions/1453#discussioncomment-13203310
* `openconnect-sso` (from a fork) installed to a profile `nix profile install github:jacekszymanski/openconnect-sso`

For sops-nix:
* `mkdir -p ~/.config/sops/age`
* generate age private key from SSH key `nix-shell -p ssh-to-age --run "ssh-to-age -private-key -i ~/.ssh/id_ed25519 > ~/.config/sops/age/keys.txt"`
* find corresponding age public key `age-keygen -y ~/.config/sops/age/keys.txt`
* host public key `nix-shell -p ssh-to-age --run 'cat /etc/ssh/ssh_host_ed25519_key.pub | ssh-to-age'`

## Development and testing

From the repository root on `x86_64-linux`, run `nix develop` for `prek`,
`deadnix`, `nixfmt` and `statix` from the flake's pre-commit check. With
nix-direnv, `direnv allow` loads the same shell. Neither installs Git hooks.

Choose a check based on what changed. None of these commands activates or
switches a host:

```sh
# Evaluate the default shell without building it.
nix eval --raw .#devShells.x86_64-linux.default.drvPath

# Run the configured format and lint checks.
nix build --no-link .#checks.x86_64-linux.pre-commit

# Build a host system closure without installing it.
nix build --no-link .#nixosConfigurations.kellanved.config.system.build.toplevel

# Run the fwupd EFI integration test in a NixOS VM (requires a KVM-capable builder).
nix build --no-link -L .#checks.x86_64-linux.fwupd-efi
```

## How to use

You can rebuild the NixOS configuration with:

```
$ sudo nixos-rebuild --flake .#<hostname> ...
```

Here `...` is any of the commands accepted by `nixos-rebuild`.

### Reading material

- ZFS on NixOS: https://openzfs.github.io/openzfs-docs/Getting%20Started/NixOS/index.html#
  Note that you need to run commands to actually *make* the swap:
  * `mkswap -L swap ${DISK}-part4`
  * `swapon /dev/nvme...p4`
- Old wiki page for ZFS on NixOS: https://nixos.wiki/index.php?title=ZFS&oldid=7622
- BorgBackup configuration: https://nixos.wiki/wiki/Borg_backup
- ZFS snapshot to borgbackup: https://github.com/scotte/borgsnap

### Styling

- https://github.com/SenchoPens/base16.nix
- https://github.com/danth/stylix
- https://github.com/lgaboury/Sway-Waybar-Install-Script

### Repos I've looked at for inspiration

- https://github.com/montchr/dotfield
- https://github.com/GTrunSec/nixos-flk
- https://github.com/linyinfeng/dotfiles
- https://git.sr.ht/~jshholland/nixos-configs/tree/master

### Odds and ends

Use `syncthing` to transfer data

#### Backing up GPG

Follow this guide: https://serverfault.com/a/1040984

#### Backing up Thunderbird

Follow: https://support.mozilla.org/en-US/kb/profiles-where-thunderbird-stores-user-data

#### Backing up Brave

Follow: https://community.brave.com/t/linux-how-to-restore-brave-bookmarks-settings-and-passwords-from-backup-of-home-user/162967

To back up open tabs, bookmark them all in a folder. After restoring Brave, you can re-open them all.

#### Backing up Ferdium

1. In Ferdium: Help > Import/Export Configuration Data
2. In the browser window, click on "Export Data" and save it.
3. Sync the file with Syncthing.
4. In Ferdium: Help > Import/Export Configuration Data
5. In the browser window, click on "Import Data". 

You need to re-login on all services...

#### Configuring Joplin

1. Tools > Options > Synchronization.
2. Select "Nextcloud" as sychronization target.
3. Use https://yoshimi.totaltrash.xyz/remote.php/dav/files/robertodr/joplin as WebDAV URL
4. Insert username and password, check configuration.
