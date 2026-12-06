# The htpasswd file is made by hand on the host, outside the nix store, so no
# credential or hash is committed. Nothing authenticates until it exists:
#
#   sudo install -d -m 0750 -o radicale -g radicale /etc/radicale
#   sudo htpasswd -cB /etc/radicale/htpasswd <user>
#   sudo chown radicale:radicale /etc/radicale/htpasswd
#   sudo chmod 0600 /etc/radicale/htpasswd
{ ... }:
{
  config = {
    services.radicale = {
      enable = true;
      settings = {
        # Unset, nixpkgs binds loopback only and confines the unit with
        # IPAddressAllow = "localhost"; the tailnet firewall below is the gate.
        server.hosts = [ "0.0.0.0:5232" ];
        auth = {
          type = "htpasswd";
          htpasswd_filename = "/etc/radicale/htpasswd";
          htpasswd_encryption = "bcrypt";
        };
        rights.type = "owner_only";
      };
    };

    # Tailnet only: 5232 never enters the global allowedTCPPorts.
    networking.firewall.interfaces."tailscale0".allowedTCPPorts = [ 5232 ];
  };
}
