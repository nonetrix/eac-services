Place Epic's `EasyAntiCheat_EOS_Setup` here, in this directory.

Epic does not publish the Linux helper at a public URL: the game writes it to
`/tmp/EasyAntiCheat_EOS_Setup.XXXXXX/` during a launch attempt and deletes it
seconds later. Catch it with:

```shell
mkdir -p ~/.local/share/eac
( while :; do cp -a /tmp/EasyAntiCheat_EOS_Setup.*/* ~/.local/share/eac/ 2>/dev/null; done ) &
# launch the game, wait for the error dialog, then:
pkill -f 'cp -a /tmp/EasyAntiCheat'
ls -l ~/.local/share/eac/EasyAntiCheat_EOS_Setup   # ~3.8 MB ELF
```

Point the flake's `eac-src` input at that directory:

```shell
nixos-rebuild switch --flake . --override-input easyanticheat-eos/eac-src path:$HOME/.local/share/eac
```

A file dropped in this directory is only used when the checkout is not treated
as a git repository, because Nix filters path inputs through `.gitignore`.
Everything here except this file and `.gitkeep` is ignored, so nothing Epic
ships is ever committed or redistributed.
