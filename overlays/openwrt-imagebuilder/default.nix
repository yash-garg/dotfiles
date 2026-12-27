{ openwrt-imagebuilder, ... }:
final: _prev: {
  openwrtImagebuilder = openwrt-imagebuilder;
  openwrtImagebuilderPkgs = final;
}
