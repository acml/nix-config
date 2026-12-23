{
  config,
  flake,
  pkgs,
  lib,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  inherit (flake) inputs;

  DOOMDIR = "${config.xdg.configHome}/doom";
  DOOMLOCALDIR = "${config.xdg.dataHome}/doom";
  EMACSDIR = "${config.xdg.configHome}/emacs";
  ALTERNATE_EDITOR = "emacs";

  # Define the base Emacs package to use
  emacsPackage =
    if isDarwin then
      pkgs.emacs-git-pgtk.overrideAttrs (old: {
        passthru = old.passthru // {
          treeSitter = true;
        };
        patches = (old.patches or [ ]) ++ [
          ./skip_ns_color_initialization_in_batch_mode.patch
          # Refresh x-colors during NS window system initializatio
          (pkgs.fetchpatch {
            url = "https://raw.githubusercontent.com/d12frosted/homebrew-emacs-plus/master/patches/emacs-31/fix-ns-x-colors.patch";
            hash = "sha256-oe3DFgEXwp0cZJl+ufWqTonaeWSliikTRsVDNbcy4Yw=";
          })
          # Enable rounded window with no decoration
          (pkgs.fetchpatch {
            url = "https://raw.githubusercontent.com/d12frosted/homebrew-emacs-plus/master/patches/emacs-31/round-undecorated-frame.patch";
            hash = "sha256-WWLg7xUqSa656JnzyUJTfxqyYB/4MCAiiiZUjMOqjuY=";
          })
          # Make Emacs aware of OS-level light/dark mode
          (pkgs.fetchpatch {
            url = "https://raw.githubusercontent.com/d12frosted/homebrew-emacs-plus/master/patches/emacs-31/system-appearance.patch";
            hash = "sha256-4+2U+4+2tpuaThNJfZOjy1JPnneGcsoge9r+WpgNDko=";
          })
        ];
      })
    else
      pkgs.emacs-git.overrideAttrs (old: {
        passthru = old.passthru // {
          treeSitter = true;
        };
      });
  # Common Emacs packages
  emacsWithPackages = (pkgs.emacsPackagesFor emacsPackage).emacsWithPackages (
    epkgs:
    with epkgs;
    lib.filter (lib.meta.availableOn pkgs.stdenv.hostPlatform) [
      copilot
      djvu
      eca
      emacsql
      # ghostel
      tree-sitter-langs
      # treesit-grammars.with-all-grammars
      (inputs.emacs-treesit-grammars.lib.withGrammars {
        inherit pkgs;
        epkgs = pkgs.emacsPackagesFor emacsPackage;

        # `languages` is optional
        # By default, all pinned grammars are included.

        # Or pins + stock nixpkgs grammars:
        languages = inputs.emacs-treesit-grammars.lib.languages ++ [
          "tree-sitter-nix"
        ];

        # Or a subset:
        # languages = [ "tree-sitter-rust" ];
      })
      vterm
    ]
    ++ [
      (
        let
          zig = pkgs.zig_0_17;
          pname = "ghostel";
          version = "20261222";

          src = pkgs.fetchFromGitHub {
            owner = "dakra";
            repo = "ghostel";
            rev = "8edec53d9efd89bfb0b4f72b4a588bd42d548e76";
            hash = "sha256-HE5UxeYcBZ3iJvh476btKxj6qHF67VK31bsKWovrgQg=";
          };

          module = pkgs.stdenv.mkDerivation (finalAttrs: {
            inherit pname version src;

            deps = zig.fetchDeps {
              inherit (finalAttrs) src pname version;
              fetchAll = true;
              hash = "sha256-3pDE8/KCzHR08VqAHJR6rdMOGARCyH0tc5UTOeCvs14=";
            };
            nativeBuildInputs = [ zig ] ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ xcbuild ];
            env.EMACS_INCLUDE_DIR = "${emacs}/include";
            dontSetZigDefaultFlags = true;
            doCheck = true;
            zigCheckFlags = [
              "-Dcpu=baseline"
              # See https://github.com/ghostty-org/ghostty/blob/main/PACKAGING.md#build-options
              "-Doptimize=ReleaseFast"
            ];
            zigBuildFlags = finalAttrs.zigCheckFlags;

            postConfigure = ''
              cp -rLT ${finalAttrs.deps} "$ZIG_GLOBAL_CACHE_DIR/p"
              chmod -R u+w "$ZIG_GLOBAL_CACHE_DIR/p"
            '';
          });
          libExt = pkgs.stdenv.hostPlatform.extensions.sharedLibrary;
        in
        melpaBuild {
          inherit pname version src;

          files = ''
            (:defaults "etc" "ghostel-module${libExt}" "ghostel-module.version")
          '';

          preBuild = ''
            install ${module}/ghostel-module${libExt} ghostel-module${libExt}
            install --mode=444 ${module}/ghostel-module.version ghostel-module.version
          '';

          passthru = {
            updateScript = nix-update-script { extraArgs = [ "--version=branch=main" ]; };

            inherit module;
          };
        }
      )
    ]
    ++ lib.optionals isDarwin [
      pdf-tools
    ]
    ++ lib.optionals isLinux [
      (melpaBuild {
        ename = "emureader";
        pname = "emureader";
        version = "20261218";
        src = pkgs.fetchFromGitea {
          domain = "codeberg.org";
          owner = "MonadicSheep";
          repo = "emureader";
          rev = "302b500a0b9e8cd8270b655e4713301f8d18236c";
          hash = "sha256-HWnfv15tJpfHIk8wUspD+RQj48NWbAgfMnbMpgbzP18=";
        };
        files = ''(:defaults "emureader-dyn.so")'';
        nativeBuildInputs = with pkgs; [ pkg-config ];
        buildInputs = with pkgs; [
          mupdf-headless
        ];
        preBuild = ''
          export EMACSLOADPATH=".:$EMACSLOADPATH"
          make clean all CC=$CC USE_PKGCONFIG=yes
        '';
      })
    ]
  );

  # Define language servers and tools to include in PATH for Emacs
  extraPackages =
    with pkgs;
    [
      # Language Servers
      gopls
      rust-analyzer
      # go # Go language
      # gopls # Go language server
      # bash-language-server # Bash language server
      # dockerfile-language-server # Docker language server
      # intelephense # PHP language server
      # typescript-language-server # JS/TS language server
      # vscode-langservers-extracted # CSS/LESS/SASS language server
      # nodejs # For copilot.el

      # Other programs
      # gnuplot # For use with org mode
      # phpPackages.php-codesniffer # PHP codestyle checker
      # openscad # For use with scad and scad preview mode

      pkgs.eca

      emacs-lsp-booster

      # Optional dependencies
      dtach
      exiftool # for image-dired
      fd # faster projectile indexing
      graphicsmagick # for image-dired
      libjpeg # for image-dired
      unzip
      zstd # for undo-fu-session/undo-tree compression

      # Module dependencies

      # :checkers grammar
      languagetool

      # :tools editorconfig
      dockfmt

      # :tools editorconfig
      editorconfig-core-c # per-project style config

      # :tools lookup & :lang org +roam
      sqlite
      wordnet
      gnuplot # org-plot/gnuplot
      graphviz # org-roam-graph
      d2 # surveyor
      mermaid-cli # surveyor
      # :lang latex & :lang org (latex previews)
      tectonic

      # :lang cc
      # ccls
      clang-tools
      glslang

      # CMake LSP
      cmake
      cmake-language-server

      #data
      libxml2 # xmllint

      # Nix
      nixfmt
      nil

      # Markdown exporting
      mdl
      pandoc

      # HTML/CSS/JSON language servers
      prettier
      vscode-langservers-extracted

      # Yaml
      yaml-language-server

      # Bash
      bash-language-server
      shellcheck
      shfmt

      # :lang lua
      # (lib.mkIf isLinux sumneko-lua-language-server)
      lua-language-server

      # dirvish previewers
      epub-thumbnailer
      ffmpegthumbnailer
      mediainfo
      p7zip
      poppler-utils
      vips

      zip
    ]
    ++ lib.optionals isLinux [
      maim # org-download-clipboard
    ]
    ++ lib.optionals isDarwin [
      coreutils-prefixed
      pngpaste
    ];

  # Wrap emacs to add language servers to PATH, keeping user environment clean
  wrappedEmacs = pkgs.symlinkJoin {
    name = "${emacsWithPackages.name}-wrapped";
    paths = [ emacsWithPackages ];
    nativeBuildInputs = [ pkgs.makeWrapper ];

    postBuild = ''
      # Wrap all emacs binaries with language servers in PATH
      for bin in $out/bin/*; do
        wrapProgram "$bin" \
          --prefix PATH : ${lib.makeBinPath extraPackages}
      done
    '';

    # Preserve meta attributes from the original package
    inherit (emacsWithPackages) meta;
  };
in
lib.mkMerge [
  {
    fonts.fontconfig.enable = true;

    home = {
      activation = {
        emacs = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          if [ ! -d "${EMACSDIR}" ]; then
            $DRY_RUN_CMD ${pkgs.git}/bin/git clone https://github.com/doomemacs/doomemacs.git ${EMACSDIR} $VERBOSE_ARG
          fi
        '';
      };

      packages =
        with pkgs;
        [
          # fonts
          emacs-all-the-icons-fonts
          hack-font
          iosevka-comfy.comfy
          (lib.mkIf isLinux quivira)
          symbola
          unifont
          nerd-fonts.blex-mono
          nerd-fonts.iosevka
          nerd-fonts.iosevka-term
          nerd-fonts.symbols-only
          nerd-fonts.overpass

          exercism

          ## Doom dependencies

          github-copilot-cli

          # :checkers spell
          (aspellWithDicts (
            dicts: with dicts; [
              en
              tr
            ]
          ))

          # Python LSP setup
          # pyright
          # pipenv
          # (python3.withPackages (ps: with ps; [
          #   black isort pyflakes pytest
          # ]))

          # JavaScript
          # typescript-language-server

          # Rust
          # cargo
          # cargo-audit
          # cargo-edit
          # clippy
          # rust-analyzer
          # rustfmt
          # rustc.out

          # :lang go
          # go_1_18
          # delve # vscode
          # go-outline # vscode
          # go-tools # vscode (staticcheck)
          # golint # vscode
          # gomodifytags # vscode
          # gopkgs # vscode
          # gopls # vscode
          # gotests # vscode
          # impl # vscode
          # gocode
          # golangci-lint
          # gore
          # gotools

          trash-cli
        ]
        ++ lib.optionals stdenv.hostPlatform.isLinux [
          man-pages
          man-pages-posix

          # :app everywhere
          # wl-clipboard
          xclip
          xdotool
          xsel
          xwininfo
          xprop
        ];

      sessionPath = [ "${EMACSDIR}/bin" ];
      sessionVariables = {
        inherit
          DOOMDIR
          DOOMLOCALDIR
          # EDITOR
          ALTERNATE_EDITOR
          ;
      };
      shellAliases = {
        e = "emacs -nw";
      };
    };

    systemd.user.sessionVariables = lib.mkIf isLinux {
      inherit
        DOOMDIR
        DOOMLOCALDIR
        # EDITOR
        ALTERNATE_EDITOR
        ;
    };

    home.sessionVariables.FONTCONFIG_FILE = "${config.xdg.configHome}/fontconfig/fonts.conf";
    xdg.configFile."fontconfig/fonts.conf".text = ''
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
      <fontconfig>
      <include>${pkgs.fontconfig.out}/etc/fonts/fonts.conf</include>
      <include ignore_missing="yes" prefix="xdg">fontconfig/conf.d</include>
      </fontconfig>
    '';

    xdg = {
      configFile."eca/config.json".text = ''
        {
            "providers": {
                "github-copilot": {
                    "auth": {
                        "url": "https://siemens.ghe.com"
                    }
                }
            }
        }
      '';
      configFile."doom" = {
        source = ./doom.d;
        force = true;
      };
      dataFile = {
        "doom/etc/lsp/lua-language-server/main.lua".source =
          "${pkgs.lua-language-server}/share/lua-language-server/bin/main.lua";
        "doom/etc/lsp/lua-language-server/bin/lua-language-server".source =
          "${pkgs.lua-language-server}/bin/lua-language-server";
      };
    };

    programs = {
      emacs = {
        enable = true;
        package = wrappedEmacs;
      };

      jq.enable = true; # cli to extract data out of json input
      man.enable = true;
      man.generateCaches = true;
    };
  }

  # user systemd service for Linux
  (lib.mkIf isLinux {
    services.emacs = {
      enable = false;
      client = {
        enable = true;
        arguments = [
          "--no-wait"
          "--create-frame"
          # "--alternate-editor=\"\""
        ];
      };
      # package = wrappedEmacs;
      socketActivation.enable = true;
    };
  })
]
