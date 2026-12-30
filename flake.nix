{
  description = "nixon: manage declarative Nix package lists from the CLI";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs = inputs:
    let
      systems = [
        "aarch64-darwin"
        "x86_64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: inputs.nixpkgs.lib.genAttrs systems (system: f inputs.nixpkgs.legacyPackages.${system});
      parsePackages = import ./lib/parse-packages.nix { lib = inputs.nixpkgs.lib; };
    in
    {
      lib = {
        inherit parsePackages;
      };

      packages = forAllSystems (pkgs:
        let
          nixon = pkgs.writeShellApplication {
            name = "nixon";
            runtimeInputs = [ pkgs.coreutils ];
            text = builtins.readFile ./src/nixon.sh;
          };
        in
        {
          inherit nixon;
          default = nixon;
        }
      );

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = pkgs.lib.getExe inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
      });

      overlays.default = final: prev: {
        nixon = inputs.self.packages.${prev.stdenv.hostPlatform.system}.default;
      };

      homeManagerModules = {
        default = import ./modules/home-manager.nix inputs.self;
        nixon = import ./modules/home-manager.nix inputs.self;
      };

      checks = forAllSystems (pkgs: {
        cli = pkgs.runCommand "nixon-cli-test" {
          nativeBuildInputs = [
            inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.default
            pkgs.diffutils
          ];
        } ''
          bash ${./tests/run.sh}
          touch "$out"
        '';

        parse-packages =
          let
            sample = builtins.toFile "sample-packages.txt" ''
              # header comment
              fd
              jq # inline comment

              ripgrep
            '';
            resolved = parsePackages pkgs sample;
            expected = [ pkgs.fd pkgs.jq pkgs.ripgrep ];
          in
          assert resolved == expected;
          pkgs.runCommand "nixon-parse-packages-test" { } ''
            touch "$out"
          '';

        home-manager-module =
          let
            evaled = pkgs.lib.evalModules {
              modules = [
                inputs.self.homeManagerModules.default
                ({ lib, ... }: {
                  options.home.packages = lib.mkOption {
                    type = lib.types.listOf lib.types.package;
                    default = [ ];
                  };
                  config = {
                    _module.args = { inherit pkgs; };
                    programs.nixon = {
                      enable = true;
                      dotfilesDir = "/tmp/dotfiles";
                      packagesFile = "modules/home-manager/packages.txt";
                      nixpkgsInput = "nixpkgs";
                      switchCommand = ''nix run "$NIXON_DOTFILES#switch"'';
                    };
                  };
                })
              ];
            };
            wrapped = builtins.head evaled.config.home.packages;
          in
          pkgs.runCommand "nixon-hm-module-test" { } ''
            ${pkgs.lib.getExe wrapped} --version | grep -q '^nixon '
            touch "$out"
          '';
      });
    };
}
