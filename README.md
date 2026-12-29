# nixon

A small CLI and Nix helper for managing declarative package lists (`packages.txt`) in Nix flakes (nix-darwin, NixOS, Home Manager).

`nixon add <pkg>` validates the package against your pinned `nixpkgs`, appends and alphabetically sorts it into your `packages.txt` while preserving comments, and runs your switch command automatically (rolling back on failure).

## Usage

```sh
nixon add bat                 # validate, add to packages.txt, and switch
nixon add bat eza             # add multiple packages at once
nixon add --no-switch bat     # edit packages.txt without switching (-n)
nixon add --no-check bat      # skip nixpkgs validation
nixon rm bat                  # remove from packages.txt and switch
nixon list                    # list managed packages (alias: ls)
nixon search ripgrep          # search pinned nixpkgs
```

## `packages.txt` format

One `nixpkgs` attribute path per line. Leading `#` header lines and inline `# comments` are preserved on sort:

```text
# Shared CLI packages managed by `nixon`
fd
jq # json processor
ripgrep
```

## Using in a dotfiles flake

Add `nixon` as a flake input:

```nix
inputs = {
  nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  nixon = {
    url = "github:cremarch/nixon";
    inputs.nixpkgs.follows = "nixpkgs";
  };
};
```

Load `packages.txt` with `inputs.nixon.lib.parsePackages` and enable the Home Manager module:

```nix
{ config, inputs, pkgs, ... }:
{
  imports = [ inputs.nixon.homeManagerModules.default ];

  home.packages = inputs.nixon.lib.parsePackages pkgs ./packages.txt;

  programs.nixon = {
    enable = true;
    dotfilesDir = "${config.home.homeDirectory}/dev/src/github.com/cremarch/dotfiles";
    packagesFile = "modules/home-manager/packages.txt";
    nixpkgsInput = "nixpkgs";
    switchCommand = ''nix run "$NIXON_DOTFILES#switch"'';
  };
}
```

## Environment variables

Every option can also be configured or overridden at runtime:

| Variable | Default | Description |
|---|---|---|
| `NIXON_DOTFILES` | `$DOTFILES` or `$PWD` | Path to the dotfiles flake repo |
| `NIXON_PACKAGES_FILE` | `packages.txt` | Package list file (absolute or relative to `NIXON_DOTFILES`) |
| `NIXON_NIXPKGS_INPUT` | `nixpkgs` | Flake input name used for `nix eval` / `nix search` |
| `NIXON_SWITCH_CMD` | `nix run "$NIXON_DOTFILES#switch"` | Command invoked to activate changes |

## Development

```sh
nix flake check
nix build
nix run . -- --help
```
