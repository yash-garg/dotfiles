{ fetchFromGitHub, python3, runCommand }:
let
  src = fetchFromGitHub {
    owner = "ndoo";
    repo = "wireless-regdb";
    rev = "19e4b983c18b3c64103b329000a3d32b7d2c75a2";
    hash = "sha256-YKzrKTX28K9kaRND9A2o7KuIV7cryhTIRpvUAD9jjCs=";
  };

  # Same India frequency/power limits as upstream, but with the DFS region
  # filled in as ETSI so hostapd can run CAC and bring up 160 MHz channel 100.
  files = runCommand "openwrt-regdb-files" { nativeBuildInputs = [ python3 ]; } ''
    mkdir -p $out/lib/firmware
    cp -r ${src} source
    chmod -R u+w source
    sed -i 's/^country IN:$/country IN: DFS-ETSI/' source/db.txt
    (cd source && python3 db2fw.py regulatory.db db.txt)
    cp source/regulatory.db $out/lib/firmware/regulatory.db
    chmod 0644 $out/lib/firmware/regulatory.db
  '';
in
{
  inherit files;
}
