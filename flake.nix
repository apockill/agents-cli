{
  description = "Coding agents' sessions over the Agent Client Protocol: one service, one CLI, any harness";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      forEach =
        f:
        lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system: f nixpkgs.legacyPackages.${system} system);
    in
    {
      # The command `agent`. Its build runs the type check and the tests.
      packages = forEach (
        pkgs: _: {
          default = pkgs.callPackage ./package.nix { };
        }
      );

      # `nix flake check`: the package (types, tests) and the lint.
      checks = forEach (
        pkgs: system: {
          package = self.packages.${system}.default;
          lint =
            pkgs.runCommand "lint"
              {
                nativeBuildInputs = [
                  pkgs.ruff
                  pkgs.black
                ];
              }
              ''
                cd ${self.packages.${system}.default.src}
                export HOME=$TMPDIR
                ruff check --no-cache .
                black --check .
                touch $out
              '';
        }
      );

      devShells = forEach (
        pkgs: system: {
          default = pkgs.mkShell {
            inputsFrom = [ self.packages.${system}.default ];
            packages = [
              pkgs.ruff
              pkgs.black
            ];
          };
        }
      );

      formatter = forEach (pkgs: _: pkgs.nixfmt);
    };
}
