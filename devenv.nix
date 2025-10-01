{ pkgs, lib, config, inputs, ... }:
let
  pkgs-unstable = import inputs.nixpkgs-unstable { system = pkgs.stdenv.system; };
in
{
  packages = [
    # Required by ruby-lsp (psych)
    pkgs-unstable.libyaml
  ];

  languages.ruby.enable = true;
  languages.ruby.package = pkgs-unstable.ruby_3_4;
  languages.ruby.bundler.package = pkgs-unstable.bundler;
}
