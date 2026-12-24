# Each host answers on its tailnet address, so tailnet devices keep DNS when one is down.
{
  networking.firewall.interfaces.tailscale0 = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [ 53 ];
  };
  services.adguardhome = {
    enable = true;
    # The admin page has no login, so only the host itself can open it.
    host = "127.0.0.1";
    port = 3053;
    mutableSettings = false;
    settings = {
      dns = {
        # The tailnet address may not exist yet at boot. The firewall limits access to tailscale0.
        bind_hosts = [ "0.0.0.0" ];
        port = 53;
        upstream_dns = [
          "https://cloudflare-dns.com/dns-query"
          "https://dns.quad9.net/dns-query"
        ];
        bootstrap_dns = [
          "1.1.1.1"
          "9.9.9.9"
        ];
        upstream_mode = "load_balance";
        enable_dnssec = true;
        cache_enabled = true;
        cache_optimistic = true;
        ratelimit = 0;
      };
      filtering = {
        filtering_enabled = true;
        protection_enabled = true;
        filters_update_interval = 24;
      };
      filters = [
        {
          enabled = true;
          id = 1;
          name = "AdGuard DNS filter";
          url = "https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt";
        }
      ];
      querylog = {
        enabled = true;
        interval = "168h";
      };
      statistics = {
        enabled = true;
        interval = "168h";
      };
    };
  };
}
