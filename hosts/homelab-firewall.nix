{
  networking.firewall = {
    checkReversePath = "loose";
    # Cilium routes packets marked for its transparent proxy to loopback.
    extraCommands = ''
      iptables -t mangle -I nixos-fw-rpfilter -m mark --mark 0x200/0xf00 -j RETURN
    '';
  };
}
