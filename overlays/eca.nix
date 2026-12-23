final: _: {
  eca = final.callPackage (
    {
      lib,
      stdenv,
      fetchurl,
      unzip,
      autoPatchelfHook,
      zlib,
    }:
    let
      sources = {
        x86_64-linux = {
          name = "static-linux-amd64";
          hash = "sha256-KutrGSMGJj8wMKaoCov8COglL5omvvSJYOe+Pti1WEc=";
        };
        aarch64-linux = {
          name = "linux-aarch64";
          hash = "sha256-nESMmlp0zhaQhtna9UTRCOsce/5eieb3ZWqL0uCcds8=";
        };
        x86_64-darwin = {
          name = "macos-amd64";
          hash = "sha256-utCwarRoFxiaPy/klOrxNRxNA4irRg+bMJgToXr8WZ0=";
        };
        aarch64-darwin = {
          name = "macos-aarch64";
          hash = "sha256-a00bxA6JoMtkv8TQu4iyyVlVY9j3a2TtfGJgDOLvgq4=";
        };
      };
      source =
        sources.${stdenv.hostPlatform.system}
          or (throw "eca: unsupported system ${stdenv.hostPlatform.system}");
      # Only the aarch64-linux release is dynamically linked
      needsPatchelf = stdenv.hostPlatform.isLinux && stdenv.hostPlatform.isAarch64;
    in
    stdenv.mkDerivation (finalAttrs: {
      pname = "eca";
      version = "0.183.0";

      src = fetchurl {
        url = "https://github.com/editor-code-assistant/eca/releases/download/${finalAttrs.version}/eca-native-${source.name}.zip";
        inherit (source) hash;
      };

      sourceRoot = ".";
      nativeBuildInputs = [ unzip ] ++ lib.optionals needsPatchelf [ autoPatchelfHook ];
      buildInputs = lib.optionals needsPatchelf [ zlib ];
      dontStrip = true;

      installPhase = ''
        runHook preInstall
        install -Dm755 eca $out/bin/eca
        runHook postInstall
      '';

      meta = {
        description = "Editor Code Assistant server";
        homepage = "https://github.com/editor-code-assistant/eca";
        license = lib.licenses.asl20;
        mainProgram = "eca";
        platforms = builtins.attrNames sources;
        sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      };
    })
  ) { };
}
