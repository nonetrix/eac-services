# easyanticheat-eos

> **AI-generated, not yet human reviewed.** This repository was written by an AI
> coding agent and no human has reviewed it yet — a review is planned but has not
> happened. Treat it as unvetted: read the module before you build it, and note
> that it has only been tested the way described in [Verification](#verification).

The Easy Anti-Cheat (Epic Online Services) systemd service for NixOS. Enable it
and Nix downloads Epic's service binary, pins it by hash, and runs it — no
installer to run, no file to place, no password prompt.

Epic's installer cannot do this job on NixOS: it writes
`/usr/lib/systemd/system/easyanticheat_eos.*` and asks for root through `pkexec`,
which inside a Proton container fails with `Easy Anti-Cheat service installation
failed with 13` (or `4` at the directory it cannot create). This flake installs
the same service the way Epic's installer would, declaratively.

**Scope:** the service, its socket, and the files EAC looks for. Nothing about
the kernel, the bootloader or Secure Boot is here — if your game needs the
CachyOS-signed EAC kernel, that is a separate problem
([nix-cachyos-kernel-eac](https://github.com/nonetrix/nix-cachyos-kernel-eac)).

## Use it

```nix
{
  inputs.easyanticheat-eos.url = "github:nonetrix/eac-services-nix";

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

The binary is unfree, so the host has to allow it once:

```nix
nixpkgs.config.allowUnfreePackages = ["easyanticheat-eos"];
```

Then `nixos-rebuild switch` and launch a protected game.

`services.easyanticheat-eos.package` is set by the module, so pointing it at
something else (your own build of the same binary) is optional.

## What it does

| Path | Purpose |
| --- | --- |
| `easyanticheat_eos.socket` | `ListenSequentialPacket=@easyanticheat_eos`; the game connects, systemd starts the service |
| `easyanticheat_eos.service` | `Type=notify`, `EAC_MODE_SERVICE=1`, runs only while the game runs |
| `/usr/local/bin/easyanticheat_eos` | symlink to the store binary, the path EAC checks before deciding it has to install something |
| `/var/lib/easyanticheat_eos/authorizedusers/<uid>` | one empty marker per authorized user, written at boot by `easyanticheat-eos-authorize` |

`programs.nix-ld.enable` is turned on (EAC re-runs its helper and would otherwise
die with exit 127). The module never touches `nixpkgs.config` — granting an
unfree license stays your decision, because a module that defined
`allowUnfreePredicate` would shadow the host's own (den's unfree battery, for
one) and unrelated unfree packages would be refused.

## Where the binary comes from

Epic publishes the Linux service at a stable endpoint:

```
https://modules-cdn.eac-prod.on.epicgames.com/service/linux_x64/easyanticheat_eos_setup
```

That single file is both Epic's setup program and the service (`systemctl` runs
it with `EAC_MODE_SERVICE=1`). The flake downloads it with `fetchurl`, pinned by
the SRI hash in [`version.json`](version.json), packages it with
`autoPatchelfHook` (it is an FHS binary linked against `libsystemd.so.0`, which
NixOS does not have at `/usr/lib`), and runs it from the store.

Nothing Epic ships is in this repository or in its releases: the store entry is
created on your machine from Epic's own URL, and the derivation reports it as
`unfree`. The URL is a rolling "latest", so the hash is the real pin.

## Updating

`.github/workflows/update.yml` runs daily: it bumps `flake.lock` and re-downloads
the endpoint, rewriting `sha256` when Epic ships a new build (a failed download
keeps the old pin). You get it with `nix flake update`.

Locally, against the same URL or a copy you have:

```shell
python3 scripts/update-source.py
python3 scripts/update-source.py --file ~/EasyAntiCheat_EOS_Setup
```

### When Epic ships a new build

The endpoint is a rolling `latest`, so the pinned hash and Epic's bytes drift
apart the moment they update, and `nixos-rebuild` fails with a `hash mismatch`
for that one derivation even though the rest of your system is fine. That is the
pin doing its job, not a broken flake: until the daily workflow commits a new
`sha256`, repin locally and override the input.

```shell
python3 scripts/update-source.py
sudo nixos-rebuild switch --flake .#desktop \
  --override-input easyanticheat-eos path:/path/to/eac-services-nix
```

If the script refuses ("not an ELF file"), Epic's CDN is serving an error page
or a partial file; the old pin is kept.

## Checking it works

```shell
systemctl status easyanticheat_eos.socket --no-pager
systemctl status easyanticheat_eos.service --no-pager   # active (running) while the game runs
cat ~/.cache/com.epicgames.easyanticheat/service.log
```

If a failed start left the socket at `trigger-limit-hit`:

```shell
sudo systemctl reset-failed easyanticheat_eos.socket easyanticheat_eos.service
sudo systemctl restart easyanticheat_eos.socket
```

## Verification

Checked while building this flake:

- `nix build .#default` downloads the endpoint, verifies the pinned hash, and
  produces `bin/easyanticheat_eos`; `ldd` resolves `libsystemd.so.0` to the
  store's systemd, so the FHS library is gone.
- `autoPatchelfHook` keeps the binary's embedded `EAC_MODE_SERVICE` switch, which
  is what makes it act as the service instead of printing its setup usage.
- Evaluation of the module with the flake's `nixosModules.default`: the socket,
  the `Type=notify` service with `ExecStart` under `/nix/store`, the tmpfiles
  rules for `/usr/local/bin` and the data directory, and the authorize oneshot
  ordered before the service.
- The authorize script was run against real users: it wrote the marker for an
  existing uid and refused one that does not exist.

**Not** checked here: a real game launch on another machine. The socket
activation, the `notify` handshake with the game, and the first-launch
authorization were exercised on the author's system, but not by CI.

## License

The code here — flake, module, derivation, scripts — is MIT, see [LICENSE](LICENSE).
That license covers the code only.

Epic's Easy Anti-Cheat service binary is explicitly not covered: it is
proprietary software owned by Epic Games, licensed to you under their terms. None
of it is in this repository or its releases; the flake fetches it from Epic's own
endpoint on your machine. See [NOTICE](NOTICE).

## Notes

- `x86_64-linux` only — the service has no other architecture.
- The service idles until a protected game connects; nothing runs in the
  background between games.
