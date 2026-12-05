{
  lib,
  stdenv,
  autoPatchelfHook,
  systemd,
  version ? "0.1.7",
  src,
}:
stdenv.mkDerivation {
  pname = "easyanticheat-eos";
  inherit version src;

  # The source is the binary itself, not an archive around it.
  dontUnpack = true;

  nativeBuildInputs = [autoPatchelfHook];

  # Epic's binary is an FHS build linked against libsystemd.so.0, which does not
  # exist on NixOS; autoPatchelfHook is the only change made to it.
  buildInputs = [systemd stdenv.cc.cc.lib];

  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/bin/easyanticheat_eos"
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
