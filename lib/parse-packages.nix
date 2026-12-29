# Parse a plain-text package list (one nixpkgs attr per line, `#` comments
# ignored) into a list of derivations from `pkgs`.
{ lib }:
pkgs: path:
let
  lines = lib.splitString "\n" (builtins.readFile path);
  stripComment = line: lib.trim (builtins.head (lib.splitString "#" line));
  names = builtins.filter (s: s != "") (map stripComment lines);
in
map (name: lib.getAttrFromPath (lib.splitString "." name) pkgs) names
