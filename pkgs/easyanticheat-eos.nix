{
  lib,
  stdenv,
  autoPatchelfHook,
  systemd,
  # No default: version.json is the only place the version is written down.
  version,
  src,
}:
stdenv.mkDerivation {
  pname = "easyanticheat-eos";
  inherit version src;

  # The source is the binary itself, not an archive around it.
  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;

  nativeBuildInputs = [autoPatchelfHook];

  # An FHS build linked against libsystemd.so.0, which NixOS does not have at
  # /usr/lib; patching the interpreter and that library is the only change.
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
