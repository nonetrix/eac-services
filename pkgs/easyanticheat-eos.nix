{
  lib,
  stdenv,
  autoPatchelfHook,
  systemd,
  version ? "0.1.7",
  # Hex sha256 of the helper, checked in the build so a helper swapped under a
  # stale pin fails loudly instead of being packaged silently.
  expectedHash ? null,
  src,
}:
stdenv.mkDerivation {
  pname = "easyanticheat-eos";
  inherit version src;

  # The source is the helper itself, not an archive around it.
  dontUnpack = true;

  nativeBuildInputs = [autoPatchelfHook];

  # Epic's helper is an FHS binary linked against libsystemd.so.0, which does
  # not exist on NixOS; this is the only change made to it.
  buildInputs = [systemd stdenv.cc.cc.lib];

  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/bin/easyanticheat_eos"
  ''
  + lib.optionalString (expectedHash != null) ''
    actual=$(sha256sum "$out/bin/easyanticheat_eos" | cut -d' ' -f1)
    if [ "$actual" != ${lib.escapeShellArg expectedHash} ]; then
      echo "easyanticheat-eos: sha256 mismatch" >&2
      echo "  expected ${expectedHash}" >&2
      echo "  actual   $actual" >&2
      echo "run scripts/update-source.py to repin version.json" >&2
      exit 1
    fi
  ''
  + ''
    runHook postInstall
  '';

  meta = {
    description = "Easy Anti-Cheat service helper (Epic Online Services)";
    homepage = "https://easy.ac";
    license = lib.licenses.unfree;
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    platforms = ["x86_64-linux"];
    mainProgram = "easyanticheat_eos";
  };
}
