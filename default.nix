{ pkgs ? import <nixpkgs> {}, ... }: (import ./flake.nix).outputs {
  inherit pkgs;
}
