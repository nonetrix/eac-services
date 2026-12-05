# easyanticheat-eos

> **AI-generated, not yet human reviewed.** This repository was written by an AI
> coding agent and no human has reviewed it yet — a review is planned but has not
> happened. Treat it as unvetted: read the module before you build it, and note
> that it has only been tested the way described in [Verification](#verification).

The Easy Anti-Cheat (Epic Online Services) systemd service for NixOS. Enable it
and Epic's own launcher supplies the service binary the first time a protected
game starts — there is nothing to download, copy or pin by hand.

Epic's installer cannot run from inside Proton on NixOS: it is an FHS binary
that wants `/usr/lib/libsystemd.so.0`, so the install step fails and the game
reports `Easy Anti-Cheat service installation failed with 13`. This flake
installs the same service the way Epic's installer would, once, declaratively.

**Scope:** the service, its socket, and the files EAC looks for. Nothing about
the kernel, the bootloader or Secure Boot is here — if your game needs the
CachyOS-signed EAC kernel, that is a separate problem
([nix-cachyos-kernel-eac](https://github.com/nonetrix/nix-cachyos-kernel-eac)).

## Use it

```nix
{
  inputs.easyanticheat-eos.url = "github:nonetrix/eac-services";

  # in your nixosSystem modules
  modules = [
    easyanticheat-eos.nixosModules.default
    {
      services.easyanticheat-eos.enable = true;
      # optional, defaults to every normal user
      # services.easyanticheat-eos.authorizedUsers = ["you"];
    }
  ];
}
```

`nixos-rebuild switch`, launch a protected game once, done.

## What it does

| Path | Purpose |
| --- | --- |
| `easyanticheat_eos.socket` | `ListenSequentialPacket=@easyanticheat_eos`; the game connects, systemd starts the service |
| `easyanticheat_eos.service` | `Type=notify`, `EAC_MODE_SERVICE=1`, stops when the game exits |
| `/usr/local/bin/easyanticheat_eos` | symlink, the path EAC checks |
| `/var/lib/easyanticheat_eos/authorizedusers/<uid>` | one empty marker per authorized user, written at boot by `easyanticheat-eos-authorize` |

`programs.nix-ld.enable` is turned on (EAC re-runs its helper and would otherwise
die with exit 127). The module never touches `nixpkgs.config` — granting an
unfree license stays your decision.

## Where the helper comes from

Epic ships the Linux helper inside the game instead of at a public download: it
is written to `/tmp/EasyAntiCheat_EOS_Setup.XXXXXX/` while a protected game
launches, then deleted seconds later. So the module captures it there:

- `easyanticheat-eos-capture.path` watches `/tmp/EasyAntiCheat_EOS_Setup.*`.
- When the game drops the directory, the oneshot retries for ten seconds (the
  file is written and removed quickly), accepts it only once it has ELF magic so
  a half-written copy is never installed, puts it at
  `/var/lib/easyanticheat_eos/easyanticheat_eos`, and restarts the socket.

The first protected launch can still report error 13 — the capture usually wins
the race, but the game may check before the copy lands. If so, the helper is
already in place and the next launch works. Nothing Epic ships ends up in this
repository or in the Nix store.

### Pinning a build instead

If you would rather have a hash-checked binary in the store, supply one and the
capture units disappear:

```nix
{
  inputs.eac-src = { url = "path:/home/YOU/.local/share/eac"; flake = false; };
  inputs.easyanticheat-eos = {
    url = "github:nonetrix/eac-services";
    inputs.eac-src.follows = "eac-src";
  };

  modules = [
    easyanticheat-eos.nixosModules.default
    ({ pkgs, ... }: {
      nixpkgs.overlays = [ easyanticheat-eos.overlays.default ];
      services.easyanticheat-eos.enable = true;
      services.easyanticheat-eos.package = pkgs.easyanticheat-eos;
    })
  ];
}
```

Keep that directory **outside a git repository**: Nix filters path inputs through
`.gitignore`, so a binary inside a checkout is invisible to the build. To use a
direct download instead, set `url` and `sha256` in `version.json` and the flake
fetches it rather than reading a directory.

Pinned mode instantiates an unfree package, so **you** have to allow it, e.g.

```nix
nixpkgs.config.allowUnfreePackages = ["easyanticheat-eos"];
```

or your existing `allowUnfree` / `allowUnfreePredicate`. The module deliberately
sets none of those: granting a license exception belongs to the host, and a
module that defines `allowUnfreePredicate` takes the same key a host commonly
already defines (den's unfree battery, for one) — since `nixpkgs.config` merges
per key, the two shadow each other and unrelated unfree packages get refused.
Without the allowance, pinned mode fails with the normal nixpkgs unfree error.

Capture mode — the default — never instantiates the package, so it needs no
allowance at all.

## Grabbing the helper yourself

Only needed for the pinned mode above. During one launch attempt:

```shell
mkdir -p ~/.local/share/eac
( while :; do cp -a /tmp/EasyAntiCheat_EOS_Setup.*/* ~/.local/share/eac/ 2>/dev/null; done ) &
# launch the game, wait for the error dialog, then:
pkill -f 'cp -a /tmp/EasyAntiCheat'
ls -l ~/.local/share/eac/EasyAntiCheat_EOS_Setup   # ~3.8 MB ELF
```

Sanity check — this missing library is why Epic's installer fails on NixOS:

```shell
ldd ~/.local/share/eac/EasyAntiCheat_EOS_Setup | grep -E 'libsystemd|not found'
# libsystemd.so.0 => not found
```

Then pin it so a swapped file fails the build instead of being packaged silently:

```shell
python3 scripts/update-source.py --file ~/.local/share/eac/EasyAntiCheat_EOS_Setup
```

## First launch

In capture mode the helper is already installed, so Epic's installer normally has
nothing to do and no password prompt appears. If it does ask for polkit, let it
run once: EAC is recording the product id and authorizing your user.

## Checking it works

```shell
systemctl status easyanticheat-eos-capture.path --no-pager
ls -l /var/lib/easyanticheat_eos/easyanticheat_eos   # captured helper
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

The capture unit replaces the helper whenever Epic's launcher extracts a newer
one, so capture mode needs no update step. For pinned mode,
`.github/workflows/update.yml` runs daily: it bumps `flake.lock` and refreshes the
hash when a source is pinned, keeping the old pin if the download fails. Locally:

```shell
nix flake update
python3 scripts/update-source.py --file ~/.local/share/eac/EasyAntiCheat_EOS_Setup
```

## Verification

Checked while building this flake:

- `nix flake lock` resolves, and a build without a source stops with instructions.
- A build with a correct pin succeeds; a wrong pin fails with `sha256 mismatch`,
  the expected and actual hash, and how to repin. The pin script is a no-op when
  no source is configured.
- The `url` path was exercised against a local HTTP server: `fetchurl` downloaded
  and built the file, and a wrong hash was refused as a fixed-output mismatch.
- Module evaluation in capture mode produced the path unit for
  `/tmp/EasyAntiCheat_EOS_Setup.*`, the oneshot capture unit, an `ExecStart` under
  `/var/lib/easyanticheat_eos`, and an authorize oneshot ordered before the
  service. Package mode produced a store `ExecStart` and no capture units.
- The authorize script was run against real users: it wrote the marker for an
  existing uid and refused one that does not exist. Uids are resolved at boot
  because users declared without an explicit uid get one only then.
- The capture script was run against a fake `/tmp/EasyAntiCheat_EOS_Setup.*`
  directory: it copied a valid ELF to the data directory and refused a non-ELF.

**Not** checked: a real launch. Epic's helper was never run here, so patchelf
against a genuine `libsystemd.so.0`-linked binary, the service actually starting,
the capture winning the race against a live game, and a game reaching the lobby
are all untested. The polkit prompt on first launch is documented from the
reference project, not observed here.

## License

The code here — flake, module, derivation, scripts — is MIT, see [LICENSE](LICENSE).
That license covers the code only.

Epic's `EasyAntiCheat_EOS_Setup` is explicitly not covered: it is proprietary
software owned by Epic Games, licensed to you under their terms. None of it is
in this repository or its releases; the derivation reports it as `unfree`, and
the file is captured on your machine or fetched from a source you pin. See
[NOTICE](NOTICE).

## Notes

- The binary is Epic's, licensed as such. This repository contains no Epic code;
  in capture mode it never leaves `/var/lib` on your machine.
- `x86_64-linux` only — the helper has no other architecture.
- Epic's public CDN was investigated for an automatic download: the
  `modules-cdn.eac-prod.on.epicgames.com` payloads are per-game and the service
  lives inside encrypted components only the launcher unpacks, so capture is the
  only reliable way to get the file without reverse engineering it.
- AI-generated and not yet human reviewed (see the note at the top).
