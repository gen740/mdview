{
  description = "A stateless native macOS Markdown viewer with local MCP tools";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "aarch64-darwin" "x86_64-darwin" ];
      forDarwin = nixpkgs.lib.genAttrs systems;
    in {
      packages = forDarwin (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          mdview = pkgs.callPackage ./packaging/mdview.nix { };
        in {
          inherit mdview;
          default = mdview;
        });
      apps = forDarwin (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/mdview";
        };
      });
    };
}
