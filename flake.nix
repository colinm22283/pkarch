{
  description = "PKArch Developement Flake";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-26.05";
    utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, utils }:
    utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; };

        surfer =
          if pkgs.stdenv.hostPlatform.isLinux then
            pkgs.symlinkJoin {
              name = "surfer-with-mesa";
              paths = [ pkgs.surfer ];
              nativeBuildInputs = [ pkgs.makeWrapper ];
              postBuild = ''
                wrapProgram $out/bin/surfer \
                  --set __EGL_VENDOR_LIBRARY_FILENAMES ${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json \
                  --set __GLX_VENDOR_LIBRARY_NAME mesa \
                  --set LIBGL_DRIVERS_PATH ${pkgs.mesa}/lib/dri \
                  --set GBM_BACKENDS_PATH ${pkgs.mesa}/lib/gbm \
                  --prefix LD_LIBRARY_PATH : ${pkgs.mesa}/lib
              '';
            }
          else
            pkgs.surfer;
        
        riscvPkgs = pkgs.pkgsCross.riscv32-embedded;
      in
      {
        devShells.default = pkgs.mkShell {
          buildInputs = [
            pkgs.verilator
            pkgs.gtkwave
            surfer
            pkgs.zlib
            pkgs.graphviz

            riscvPkgs.buildPackages.binutils
            riscvPkgs.buildPackages.gcc
          ];
        };
      });
}

