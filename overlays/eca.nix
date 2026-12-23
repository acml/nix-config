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
          hash = "sha256-SpbDh3JQbt7TKyyZClJs1DXPVGTUgAbgbiGjqJtoJRE=";
        };
        aarch64-linux = {
          name = "linux-aarch64";
          hash = "sha256-t6ZmdLd5C1mGXFgOavqOtN4vWeX5io5nc5v5P0a90tI=";
        };
        x86_64-darwin = {
          name = "macos-amd64";
          hash = "sha256-TxVWlInRA8OyhGyXpHR6M7eYIUT2TCDkH/02Ki+KgRg=";
        };
        aarch64-darwin = {
          name = "macos-aarch64";
          hash = "sha256-1LfUmRIQ8kXfBvsFLWGgiVrhqwtgl/8qskfVm9SW7rE=";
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
      version = "0.184.2";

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
