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
        auth = {
          type = "htpasswd";
          htpasswd_filename = "/etc/radicale/htpasswd";
          htpasswd_encryption = "bcrypt";
        };
        rights.type = "owner_only";
      };
    };
  };
}
