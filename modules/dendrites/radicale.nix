# Radicale — CalDAV/CardDAV, one collection tree per account.
#
# Selected like any capability: the switch is `habit.dendrites.radicale.enable`,
# the catalogue's generated one. There is deliberately no `dx.radicale.enable`
# — a dendrite applies the moment it is selected, and `dx.*` keeps only the
# knobs that genuinely vary per host (README.md, "Selected = active").
#
# Native: nixpkgs' own services.radicale. No container, no reverse proxy and no
# TLS here — it speaks plain HTTP on 5232 and only the tailnet may reach it, so
# Caddy and cloudflared are not involved.
#
# The htpasswd file sits outside the nix store and is made by hand on the host;
# no credential and no hash is committed. bcrypt + `owner_only` rights means an
# account can only reach its own collections:
#
#   sudo install -d -m 0750 -o radicale -g radicale /etc/radicale
#   sudo htpasswd -cB /etc/radicale/htpasswd <user>   # prompts, writes bcrypt
#   sudo chown radicale:radicale /etc/radicale/htpasswd
#   sudo chmod 0600 /etc/radicale/htpasswd
#
# Owned by the unit's own user, which is what its sandbox (ProtectSystem=strict,
# PrivateUsers) can still read. Repeat `htpasswd -B` without -c per account.
#
# (sops-nix is the fleet's secret store, but a sops entry needs an encrypted
# secrets/radicale.yaml carrying that hash to live in the repo. Until there is
# one, the file is made by hand — and nothing authenticates until it is.)
#
# Storage stays at Radicale's own default, /var/lib/radicale/collections (the
# unit's StateDirectory). That is the path to add to backups.
{
  config,
  ...
}:
{
  config = {
    services.radicale = {
      enable = true;
      settings = {
        # Binding all interfaces is what the tailnet firewall below gates; a
        # host list left unset would make nixpkgs' module bind loopback only
        # and confine the unit with IPAddressAllow = "localhost".
        server.hosts = [ "0.0.0.0:5232" ];
        auth = {
          type = "htpasswd";
          htpasswd_filename = "/etc/radicale/htpasswd";
          htpasswd_encryption = "bcrypt";
        };
        rights.type = "owner_only";
      };
    };

    # tailnet-only, same posture as slskd's admin UI and transmission's RPC:
    # 5232 never enters the global allowedTCPPorts.
    networking.firewall.interfaces."tailscale0".allowedTCPPorts = [ 5232 ];
  };
}
