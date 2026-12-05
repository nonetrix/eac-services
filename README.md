# easyanticheat-eos

> **AI-generated, not yet human reviewed.** This repository was written by an AI
> coding agent and no human has reviewed it yet — a review is planned but has not
> happened. Treat it as unvetted: read the module before you build it, and note
> that it has only been tested the way described in [Verification](#verification).

The Easy Anti-Cheat (Epic Online Services) systemd service for NixOS, packaged
from the copy of `EasyAntiCheat_EOS_Setup` you already have.

Epic's installer cannot run from inside Proton on NixOS: it is an FHS binary
that wants `/usr/lib/libsystemd.so.0`, so the install step fails and the game
reports `Easy Anti-Cheat service installation failed with 13`. This flake
installs the same service the way Epic's installer would, once, declaratively.

**Scope:** the service, its socket, and the files EAC looks for. Nothing about
the kernel, the bootloader or Secure Boot is here — if your game needs the
CachyOS-signed EAC kernel, that is a separate problem
([nix-cachyos-kernel-eac](https://github.com/nonetrix/nix-cachyos-kernel-eac)).

## What it does

| Path | Purpose |
| --- | --- |
| `easyanticheat_eos.socket` | `ListenSequentialPacket=@easyanticheat_eos`; the game connects, systemd starts the service |
| `easyanticheat_eos.service` | `Type=notify`, `EAC_MODE_SERVICE=1`, stops when the game exits |
| `/usr/local/bin/easyanticheat_eos` | symlink to the packaged binary, the path EAC checks |
| `/var/lib/easyanticheat_eos/authorizedusers/<uid>` | one empty marker file per authorized user |

`programs.nix-ld.enable` is turned on by the module (EAC re-runs its helper and
would otherwise die with exit 127), and the one unfree package is allowed by
predicate instead of opening up all unfree packages.

## Use it

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Your own copy of Epic's helper. Not in git, not redistributed.
    eac-src = {
      url = "path:/home/YOU/.local/share/eac";
      flake = false;
    };

    easyanticheat-eos = {
      url = "github:YOU/easyanticheat-eos";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.eac-src.follows = "eac-src";
    };
  };

  outputs = {nixpkgs, easyanticheat-eos, ...}: {
    nixosConfigurations.machine = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        easyanticheat-eos.nixosModules.default
        {
          services.easyanticheat-eos.enable = true;
          # optional, defaults to every user with a uid
          # services.easyanticheat-eos.authorizedUsers = ["you"];
        }
      ];
    };
  };
}
```

Without touching your flake you can override the input on the command line:

```shell
nixos-rebuild switch --flake . \
  --override-input easyanticheat-eos/eac-src path:$HOME/.local/share/eac
```

Keep that directory **outside a git repository**. Nix filters path inputs
through `.gitignore`, so a binary dropped inside this (or any) git checkout is
invisible to the build, however it is ignored.

Alternatively, pin a direct download: set `url` and `sha256` in `version.json`
and the flake fetches the helper instead of reading a local directory.

## Getting the helper

Epic does not publish it at a public URL. A launch attempt writes it to
`/tmp/EasyAntiCheat_EOS_Setup.XXXXXX/` and removes it seconds later:

```shell
mkdir -p ~/.local/share/eac
( while :; do cp -a /tmp/EasyAntiCheat_EOS_Setup.*/* ~/.local/share/eac/ 2>/dev/null; done ) &
# launch the game, wait for the error dialog, then:
pkill -f 'cp -a /tmp/EasyAntiCheat'
ls -l ~/.local/share/eac/EasyAntiCheat_EOS_Setup   # ~3.8 MB ELF
```

Sanity check — this missing library is the reason the installer fails on NixOS:

```shell
ldd ~/.local/share/eac/EasyAntiCheat_EOS_Setup | grep -E 'libsystemd|not found'
# libsystemd.so.0 => not found
```

## First launch

The very first protected launch still asks for a polkit password: EAC has not
recorded the product yet and re-runs `install <product>` through `pkexec`. Let
it run once. It records the product id, writes the authorized-user marker and
starts the socket.

Optionally pin the exact file first, so the build fails loudly if the helper is
swapped under a stale pin:

```shell
python3 scripts/update-source.py --file ~/.local/share/eac/EasyAntiCheat_EOS_Setup
```

## Checking it works

```shell
systemctl status easyanticheat_eos.socket --no-pager
systemctl status easyanticheat_eos.service --no-pager   # active (running) while the game runs
cat ~/.cache/com.epicgames.easyanticheat/service.log
```

If the service ran but exited 1 having printed its usage text, `EAC_MODE_SERVICE`
was lost — that one variable is the difference between "service" and "mistyped
setup command". If a failed start left the socket at `trigger-limit-hit`:

```shell
sudo systemctl reset-failed easyanticheat_eos.socket easyanticheat_eos.service
sudo systemctl restart easyanticheat_eos.socket
```

## Updating

`.github/workflows/update.yml` runs daily: it bumps `flake.lock` and, when a
source is pinned, refreshes the hash (a failed download keeps the old pin rather
than writing an unverified one). Locally:

```shell
nix flake update
python3 scripts/update-source.py
```

When Epic ships a new helper the hash changes; update `version` in
`version.json` by hand if you want it recorded.

## Verification

Checked while building this flake:

- `nix flake lock` resolves, and a build without a source stops with instructions.
- A build with a correct pin succeeds; a wrong pin fails with `sha256 mismatch`,
  the expected and actual hash, and how to repin. The pin script is a no-op when
  no source is configured.
- The `url` path was exercised against a local HTTP server: `fetchurl` downloaded
  and built the file, and a wrong hash was refused as a fixed-output mismatch.
- Module evaluation produced the expected unit settings (`Type=notify`,
  `EAC_MODE_SERVICE=1`, `ListenSequentialPacket=@easyanticheat_eos`, requires the
  socket, start limit 10/20) and the four tmpfiles entries plus one marker per
  normal user.

**Not** checked: the real Epic helper was never packaged here, so patchelf
against a genuine `libsystemd.so.0`-linked binary, the service actually starting,
and a game launch are all untested. The one-time polkit prompt on first launch is
documented from the reference project, not observed here.

## Notes

- The binary is Epic's, licensed as such. This repository contains no Epic code;
  you supply the file and it stays on your machine.
- `x86_64-linux` only — the helper has no other architecture.
- AI-generated and not yet human reviewed (see the note at the top).
