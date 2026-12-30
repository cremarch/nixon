# Home Manager module for nixon.
# Configures defaults via a thin wrapper while still letting runtime env vars
# override any setting.
self:
{ config, lib, pkgs, ... }:

let
  cfg = config.programs.nixon;

  wrapped = pkgs.writeShellApplication {
    name = "nixon";
    text = ''
      ${lib.optionalString (cfg.dotfilesDir != null) ''
        if [[ -z "''${NIXON_DOTFILES:-}" ]]; then
          # shellcheck disable=SC2016
          export NIXON_DOTFILES=${lib.escapeShellArg cfg.dotfilesDir}
        fi
      ''}
      ${lib.optionalString (cfg.packagesFile != null) ''
        if [[ -z "''${NIXON_PACKAGES_FILE:-}" ]]; then
          # shellcheck disable=SC2016
          export NIXON_PACKAGES_FILE=${lib.escapeShellArg cfg.packagesFile}
        fi
      ''}
      ${lib.optionalString (cfg.nixpkgsInput != null) ''
        if [[ -z "''${NIXON_NIXPKGS_INPUT:-}" ]]; then
          # shellcheck disable=SC2016
          export NIXON_NIXPKGS_INPUT=${lib.escapeShellArg cfg.nixpkgsInput}
        fi
      ''}
      ${lib.optionalString (cfg.switchCommand != null) ''
        if [[ -z "''${NIXON_SWITCH_CMD:-}" ]]; then
          # shellcheck disable=SC2016
          export NIXON_SWITCH_CMD=${lib.escapeShellArg cfg.switchCommand}
        fi
      ''}
      exec ${lib.escapeShellArg (lib.getExe cfg.package)} "$@"
    '';
  };
in
{
  options.programs.nixon = {
    enable = lib.mkEnableOption "nixon, a CLI for managing declarative Nix package lists";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
      description = "The nixon package to use.";
    };

    dotfilesDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/Users/you/dev/src/github.com/you/dotfiles";
      description = "Default path to the dotfiles flake repository (NIXON_DOTFILES).";
    };

    packagesFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "packages.txt";
      example = "modules/home-manager/packages.txt";
      description = "Path to the package list file, absolute or relative to dotfilesDir (NIXON_PACKAGES_FILE).";
    };

    nixpkgsInput = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "nixpkgs";
      example = "nixpkgs-nixos";
      description = "Flake input name to validate and search packages against (NIXON_NIXPKGS_INPUT).";
    };

    switchCommand = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = ''nix run "$NIXON_DOTFILES#switch"'';
      description = "Shell command to apply changes after editing packagesFile (NIXON_SWITCH_CMD).";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ wrapped ];
  };
}
