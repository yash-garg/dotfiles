{ lib, runCommand }:
{
  name,
  sources,
  modes ? { },
}:
runCommand name { } ''
  mkdir -p $out
  ${lib.concatMapStringsSep "\n" (src: ''
    cp -r ${src}/. $out/
    chmod -R u+w $out
  '') sources}
  ${lib.concatStringsSep "\n" (
    lib.mapAttrsToList (path: mode: "chmod ${mode} $out/${path}") modes
  )}
''
