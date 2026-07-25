{
  description = "VimBeBetter packaged as a runnable Neovim game";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
        plugin = pkgs.vimUtils.buildVimPlugin {
          pname = "vim-be-better";
          version = "0.1.0";
          src = self;
        };
        neovim = pkgs.neovim.override {
          configure = {
            packages.vim-be-better = {
              start = [
                pkgs.vimPlugins.vim-plug
                pkgs.vimPlugins.gruvbox-community
                plugin
              ];
            };
          };
        };
        vim-be-better = pkgs.writeShellApplication {
          name = "vim-be-better";
          runtimeInputs = [ neovim ];
          text = ''
            exec nvim -u ${./nix/init.vim} -c 'VimBeBetter' "$@"
          '';
        };
      in
      {
        packages = {
          default = vim-be-better;
          inherit plugin neovim vim-be-better;
        };

        apps.default = {
          type = "app";
          program = "${vim-be-better}/bin/vim-be-better";
        };

        devShells.default = pkgs.mkShell {
          packages = with pkgs; [
            git
            lua-language-server
            luajitPackages.luacheck
            neovim
            nixpkgs-fmt
            stylua
          ];
        };
      }
    );
}
