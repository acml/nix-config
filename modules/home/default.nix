# Shared home-manager configuration for all platforms
# External modules (impermanence, nix-index-database, nixvim, stylix) are imported in configurations/
{
  flake,
  lib,
  osConfig ? null,
  pkgs,
  ...
}:
let
  inherit (flake) self;
  # When integrated with NixOS/Darwin, osConfig is the parent system config
  # When standalone, osConfig is null
  isIntegrated = osConfig != null;
in
{
  imports = with self.homeModules; [
    bash
    btop
    dev
    emacs
    fish
    git
    htop
    # neovim
    nixvim
    ssh
    starship
    television
    tmux
    xdg
    yazi
    zsh
  ];

  # XXX: Manually enabled in the graphic module
  dconf.enable = false;

  home = {
    stateVersion = lib.mkDefault "25.11";
    sessionPath = [
      "$HOME/.local/bin"
    ];
    sessionVariables.NIXPKGS_ALLOW_UNFREE = "1";
    packages = lib.filter (lib.meta.availableOn pkgs.stdenv.hostPlatform) (
      with pkgs;
      [
        ccinit
        mosh
        nix-closure-size
        nix-output-monitor
        rsync
        truecolor-check
      ]
    );
    shellAliases = {
      cat = "bat";
      cls = "clear";
      l = "ls";
      la = "ls --all";
      ls = "eza --binary --header --long";
      man = "batman";
    };
  };

  programs = {
    atuin = {
      enable = true;
      flags = [ "--disable-up-arrow" ];
      settings = {
        auto_sync = false;
        enter_accept = true;
        show_help = false;
        update_check = false;
        workspaces = true;
      };
    };
    bat = {
      enable = true;
      extraPackages = with pkgs.bat-extras; [ batman ];
    };
    eza.enable = true;
    fastfetch.enable = true;
    fd.enable = true;
    fzf = {
      enable = true;
      # Leave Ctrl-R to atuin
      historyWidget.command = "";
    };
    gpg.enable = true;
    jq.enable = true;
    nh = {
      enable = true;
      flake = "git+https://github.com/lovesegfault/nix-config";
    };
    nix-index.enable = true;
    ripgrep = {
      enable = true;
      package = pkgs.ripgrep.override { withPCRE2 = true; };
    };
    zoxide = {
      enable = true;
      options = [ "--cmd cd" ];
    };
  };

  stylix.targets = {
    # Only enable GNOME/GTK when integrated with NixOS (not standalone home-manager)
    gnome.enable = isIntegrated && pkgs.stdenv.hostPlatform.isLinux;
    gtk.enable = isIntegrated && pkgs.stdenv.hostPlatform.isLinux;
    kde.enable = lib.mkDefault false;
    xfce.enable = lib.mkDefault false;
    emacs.enable = lib.mkDefault false;
    nixvim.enable = lib.mkDefault false;
    starship.enable = lib.mkDefault false;
    yazi.enable = lib.mkDefault false;
    # Unused, and still sets the renamed wayland.windowManager.river options
    river.enable = false;
  };

  xdg.configFile."nixpkgs/config.nix".text = "{ allowUnfree = true; }";
}
