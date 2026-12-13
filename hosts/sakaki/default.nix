# sakaki — the server. Headless: Aoide runs here with no paint lanes and nothing
# paints, so no desktop or shell aggregation and no graphical dendrite.
{ pkgs, inputs, habitGuest, ... }:
let
  # One mneme instance as a NixOS container: its sops env, the container, its tunnel hostname and its Caddy vhost.
  # `name` gives mneme-<name>; `net` picks the container's /24, 10.233.<net>.0.
  mnemeVariant =
    name: net:
    let
      id = "mneme-${name}";
      guest = "10.233.${toString net}.2";
      g = habitGuest id ./guests/mneme.nix;
    in
    {
      sops.secrets."${id}.env" = {
        sopsFile = ../../secrets + "/${id}.yaml";
        key = "env";
      };
      containers.${id} = {
        autoStart = true;
        inherit (g) specialArgs;
        # snowglobe's container module: the host's snowglobed lists it and reaches agent@<guest> (ssh, exec, aoide link).
        config.imports = g.modules ++ [ inputs.snowglobe.nixosModules.container { snowglobe.container.aoide = pkgs.aoide; } ];
        privateNetwork = true;
        hostAddress = "10.233.${toString net}.1";
        localAddress = guest;
        # Decrypted by sops on the host; the container's systemd reads it as root.
        bindMounts."/run/secrets/mneme.env".hostPath = "/run/secrets/${id}.env";
        bindMounts."/run/snowglobe".hostPath = "/run/snowglobe-keys/khoa";
      };
      dx.cloudflared.hostnames = [ "${id}.necoconeco.net" ];
      services.caddy.virtualHosts."http://${id}.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1
        reverse_proxy http://${guest}:8000


      '';
    };

  # The Lam Obsidian plugin's calendar, as Radicale names it under khoa's
  # collection root -- the same id modules/dendrites/radicale.nix calls
  # `lamCalendar`, minus the principal. The plugin writes it and the vault holds
  # those events' originals, so magi-events makes neither an .ics nor a note per
  # occurrence from it: both would be second copies of what the vault has.
  lamCalendar = "417e4ef0-9adf-41b0-8e8c-dc281ebf2ef6";

  # The Canvas calendar, as Radicale names it: principal first, then the
  # collection id -- the path modules/dendrites/radicale.nix calls
  # `canvasCalendar`. magi-events mirrors the feed into this collection over
  # CalDAV (it is the one collection that generator writes), and the vault's
  # `02 ◇ BALTHASAR/Calendar/canvas.ics` is its export, named for the
  # collection's displayname. The collection carries the displayname "Canvas";
  # creating it, if it is ever missing, is how the generator gets that name.
  canvasCalendar = "khoa/d030ee43-e05a-4c2e-bef7-9146cfc2cd39";
in
{
  # mneme variants: one line each (add secrets/mneme-<name>.yaml first).
  imports = [
    ./hardware.nix
    (mnemeVariant "a" 1)
  ];

  habit.aggregation.nucleus.enable = true;
  habit.aggregation.aoide.enable = true;
  habit.aggregation.network.enable = true;

  habit.dendrites = {
    aoide.enable = true;
    autologin.enable = true;
    claude-code.enable = true;
    cloudflared.enable = true;
    eidolon.enable = true;
    immich.enable = true;
    jellyfin.enable = true;
    kimi-cli.enable = true;
    melete.enable = true;
    mneme.enable = true;
    nas-mounts.enable = true;
    comin.enable = true;
    postgresql.enable = true;
    radicale.enable = true;
    slskd.enable = true;
    syncthing.enable = true;
    tmux.enable = true;
    transmission.enable = true;
    snowglobe.enable = true;
  };

  habit.users.khoa = {
    definition = ../../users/khoa.nix;
    home.enable = true;
    dendrites.pi-coding-agent.enable = true;
  };

  # snowglobe: half of the 13 GB left after the services, so VMs never starve mneme or Aoide.
  home-manager.users.khoa.snowglobe = {
    enable = true;
    budget.mem = 8192;
  };

  # sakaki is headless: the shared syncthing dendrite (devices + the Magi
  # folder) is taken as-is, with the host making Nix authoritative and
  # opening the GUI on the tailnet instead of localhost/LAN.
  services.syncthing = {
    guiAddress = "0.0.0.0:8384"; # binds on tailscale0; the firewall below gates reach
    overrideDevices = true;
    overrideFolders = true;
    settings.gui.insecureSkipHostcheck = true; # reach the GUI via tailnet IP/MagicDNS name
  };
  # Syncthing GUI + sync + discovery, reachable only over the tailnet.
  networking.firewall.interfaces."tailscale0" = {
    allowedTCPPorts = [
      8384
      22000
    ];
    allowedUDPPorts = [
      22000
      21027
    ];
  };
  dx.nas-mounts = {
    mounts."/mnt/kaori-media" = {
      export = "/volume1/media";
      requiredBy = [
        "jellyfin"
        "slskd"
        "transmission"
      ];
    };
    # Đồng (dxcently/dong): direct photo uploads only. Photos already in
    # Immich are referenced in place on /mnt/immich and never copied here.
    # No requiredBy: the app starts without it and autofs mounts on first
    # write, so a missing export cannot take melete down with it.
    mounts."/mnt/dong".export = "/volume1/dong";
  };

  # Public face: Cloudflare Tunnel -> Caddy on loopback :8080. Media stays on
  # the tailnet; only the lightweight web UIs are exposed for now.
  dx.cloudflared = {
    tunnelId = "304afa6f-0ac6-4d0e-abf1-206cde260bd3";
    hostnames = [
      "jellyfin.necoconeco.net"
      "syncthing.necoconeco.net"
      "status.necoconeco.net"
      "melete.necoconeco.net"
      # MCP endpoint for the claude.ai connector. The tailscale funnel
      # (sakaki.tailc27b51.ts.net -> 127.0.0.1:8787) is degraded by the
      # Tailscale 1.102.x peerapi-ingress bug (tailscale#20746), so the
      # connector rides the Cloudflare tunnel instead. Cloudflare owns TLS;
      # melete's MCP server does its own OAuth (RFC 9728 challenge).
      "mcp.necoconeco.net"
      # Same for mneme's MCP server: its own tailscale funnel
      # (mneme.tailc27b51.ts.net -> 127.0.0.1:8000) is on the same buggy
      # tailscale path, so give it a Cloudflare route too.
      "mneme.necoconeco.net"
      # weedaq, read-only to the public, on its own registered domain rather
      # than a fold under the melete gateway: the gateway is all-or-nothing
      # (one apps/gate_token for every app it fronts; app.toml has no per-app
      # auth field), and this is the one app meant to be readable without a
      # login. The gated admin copy still lives at
      # melete.necoconeco.net/weedaq/ via apps.gateway_apps.
      "weedaq.com"
      "www.weedaq.com"
      # Đồng (dxcently/dong), shared with a few people under ONE shared
      # password of its own, so it cannot sit behind the gateway's single
      # login. Same shape as weedaq: an ungated loopback bind (:8111, the
      # dong-public user unit) fronted by Caddy; the app's own /login is the
      # door. The daemon-hosted copy on :8107 stays token-gated as the agent
      # door (run_app_tool) and is also folded at melete.necoconeco.net/dong/.
      "dong.necoconeco.net"

      # FAU Cyber Security Club wiki (Hugo + relearn), test hostname. Static
      # build output only: `hugo server` is a development server -- livereload
      # websocket, in-memory render, no cache headers -- and never faces the
      # tunnel. The repo lives at ~/projects/fau-cyber-security-club-wiki and
      # `hugo` writes public/, which is copied to the /var/www root below.
      "fau-cyber-wiki-test.necoconeco.net"
      # Scratch static hosting for one-off mockups/demos. Files land in
      # /var/www/tmp by hand; nothing deploys here automatically.
      "tmp.necoconeco.net"
      # The personal site itself. Static Astro build copied into
      # /var/www/necoconeco by hand until the site has its own deploy.
      "necoconeco.net"
      "www.necoconeco.net"
      # The HTTPS relay of Aoide's mesh: a node with no route home but 443
      # reaches the mail adapter here (aoide-mail-adapter, 127.0.0.1:8712).
      # Cloudflare owns TLS; the adapter signs and verifies each request
      # itself, so Caddy adds nothing. It fronts the adapter, never the A2A
      # door (8710, bearer-gated below).
      "aoide.necoconeco.net"
      # Radicale (CalDAV/CardDAV). Public rather than tailnet-only so a phone
      # syncs from any network without tailscale. Radicale now binds loopback
      # only, and its own htpasswd login is the door; Caddy only forwards.
      "cal.necoconeco.net"
    ];
    # ssh to this box from anywhere, for a node that leaves the LAN (yomi-strix
    # rides it as its Aoide `via`). Straight to sshd, no Caddy; key-only by
    # the openssh rule for loopback-borne logins (modules/dendrites/openssh.nix).
    sshHostnames = [ "sakaki-ssh.necoconeco.net" ];
    # Raw TCP, not HTTP: syncthing's sync port, so a box on wifi that only lets
    # 443 out (chiyo, most days) still reaches 22000. cloudflared hands the
    # bytes straight to syncthing's own TLS — nothing here terminates or
    # inspects them, and there is no Caddy virtualHost to keep in sync. The
    # dialing side runs `cloudflared access tcp --hostname
    # syncthing-sync.necoconeco.net --url 127.0.0.1:22001`; needs a CNAME to
    # the tunnel (`cloudflared tunnel route dns <tunnelId> <hostname>`).
    tcpHostnames."syncthing-sync.necoconeco.net" = "tcp://localhost:22000";
  };
  # Site keys carry the explicit http:// scheme and :8080 port: without them Caddy
  # would treat each hostname as an automatic-HTTPS :443 site and try to obtain
  # certificates. Cloudflare's edge owns TLS; the origin is plain HTTP on loopback,
  # every site bound to 127.0.0.1 only.
  services.caddy = {
    enable = true;
    virtualHosts = {
      "http://jellyfin.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1
        reverse_proxy http://127.0.0.1:8096


      '';
      "http://syncthing.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1
        reverse_proxy http://127.0.0.1:8384


      '';

      # Radicale, bare proxy: its own htpasswd auth is the door, and it binds
      # loopback only (5232 is on no firewall). A phone's CalDAV client talks
      # to it through Cloudflare, which owns TLS.
      "http://cal.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1
        reverse_proxy http://127.0.0.1:5232


      '';

      # Melete's own app gateway -- native /login + session cookie, one
      # login for every app it fronts (scheduler-graph today; more of
      # Melete's built-in apps can join apps.gateway_apps later, folded
      # under /<app>/), named after the harness itself, not any one app
      # behind it. No cookie<->Bearer translation needed: unlike
      # sakaki-panel, the gateway is Rust-side and handles cookies itself,
      # so a bare proxy is enough (same shape as jellyfin/syncthing above,
      # which also front their own auth).
      "http://melete.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1

        # weedaq's published price files, for the paper redesign test page
        # folded at /weedaq/paper: it reads same-origin /data/ and a Rune
        # app cannot serve files off disk. Same directory and handler as
        # weedaq.com's /data/ below (already public there), so this sits
        # in front of the gateway login on purpose. Remove with the test page.
        handle /data/* {
          root * /var/www/weedaq
          file_server {
            precompressed zstd gzip
          }
          encode zstd gzip
          header Cache-Control "public, max-age=300, stale-while-revalidate=3600"
        }

        handle {
          reverse_proxy http://127.0.0.1:8090
        }


      '';

      # sakaki-panel now lives behind the melete gateway (folded at
      # /sakaki-panel/, same apps.gateway_apps as scheduler-graph) -- one
      # shared login for both instead of this hostname's own cookie/Bearer
      # translation. Plain path-preserving redirect keeps old bookmarks and
      # API calls working ({uri} carries /, /api/pins, etc. straight
      # through to the folded equivalent).
      # Melete's MCP server (OAuth + RFC 9728 challenge handled by melete
      # itself, so a bare proxy is enough). The claude.ai connector points
      # here because the tailscale funnel it used to ride is degraded by
      # tailscale#20746 (peerapi ingress drops).
      "http://mcp.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1
        reverse_proxy http://127.0.0.1:8787


      '';

      # Mneme's MCP server -- same reasoning, same bare-proxy shape (mneme
      # also does its own OAuth, issuer derived from the request host).
      "http://mneme.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1
        reverse_proxy http://127.0.0.1:8000


      '';

      # Aoide's mail adapter, bare proxy: requests carry their own signature.
      "http://aoide.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1
        reverse_proxy http://127.0.0.1:8712


      '';

      "http://status.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1


        redir https://melete.necoconeco.net/sakaki-panel{uri} 302

      '';

      # weedaq, public READ ONLY.
      #
      # Port 8110, not the daemon's 8105: melete decides app auth by BIND
      # ADDRESS, not by config -- a 127.0.0.1 bind serves without auth
      # ("loopback dev bind"), while the daemon-hosted copy on 8105 stays
      # gated behind apps/gate_token (that gated copy is the admin site,
      # folded at melete.necoconeco.net/weedaq/). 8110 is the ungated
      # loopback bind this hostname proxies.
      #
      # Which makes Caddy the ONLY thing between the open internet and
      # /api/snapshot + /api/tiers, both of which WRITE. The method guard
      # below is therefore load-bearing, not defence in depth: anything that
      # is not GET/HEAD is refused at the edge before it reaches Rune. The
      # scraper is unaffected -- it POSTs to 127.0.0.1:8110 on the box, where
      # Caddy never sees the request.
      "http://weedaq.com:8080".extraConfig = ''
        bind 127.0.0.1


        @writes not method GET HEAD
        respond @writes "weedaq is read-only over the public hostname" 405

        # Prebuilt JSON, written by the post-scrape publish step into
        # /var/www/weedaq (the /home/khoa 0700 reason the wiki lives there
        # too). Data only changes at scrape time, so visitors read files
        # instead of the app recomputing per request. A missing file 404s
        # and the page falls back to the live /api/ route.
        handle /data/* {
          root * /var/www/weedaq
          # publish.py writes .zst/.gz beside every .json; serve those
          # directly instead of compressing each response on the fly.
          file_server {
            precompressed zstd gzip
          }
          encode zstd gzip
          header Cache-Control "public, max-age=300, stale-while-revalidate=3600"
        }

        handle {
          reverse_proxy http://127.0.0.1:8110
        }

      '';

      "http://www.weedaq.com:8080".extraConfig = ''
        bind 127.0.0.1


        redir https://weedaq.com{uri} 301

      '';

      # Đồng, public with its own login. Port 8111 is the ungated loopback
      # bind (dong-public user unit, ~/.config/systemd/user), the same trick
      # as weedaq's 8110. Unlike weedaq there is no method guard: writes are
      # the point, and the app refuses every page and every /api/* route
      # without its session cookie. Caddy forwards X-Forwarded-Proto so the
      # app marks its cookie Secure.
      #
      # Three paths go to the photo server (dong-photos user unit, 8203)
      # instead of the app, because Melete's app host cannot serve image
      # bytes: it has no filesystem capability and every reply is one 200
      # text/html body. Every photograph now lives in Immich (the worker
      # moves uploads there and drops the SQLite copy), so without this
      # block every card is a grey box -- the app answers those paths with an
      # HTML session shim that an <img> cannot render. The share paths are
      # the worker's for a different reason: the host hands an app its body
      # as from_utf8_lossy, which destroys a multipart JPEG before the app
      # sees it. `handle` (not handle_path) for those: the worker matches the
      # full path. NOT /api/share/* -- /api/share/token is the app's own.
      #
      # sw.js: a service worker may only claim a scope at or below its own
      # directory, and this one lives under /static/ but needs the app root;
      # the host cannot send the header that allows it, so Caddy does.
      #
      # Caddy evaluates handle/handle_path before a bare reverse_proxy
      # regardless of textual order, so the bare `reverse_proxy` stays the catch-all.
      # See deploy/dong-workers.md §5 in dxcently/dong.
      "http://dong.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1
        reverse_proxy http://127.0.0.1:8111

        handle_path /immich-photos/* {
          reverse_proxy 127.0.0.1:8203
        }
        handle /api/share/upload    { reverse_proxy 127.0.0.1:8203 }
        handle /api/share/parked/*  { reverse_proxy 127.0.0.1:8203 }
        handle /static/sw.js {
          header Service-Worker-Allowed "/"
          reverse_proxy 127.0.0.1:8111
        }

      '';

      # Scratch mockups, hand-copied into /var/www/tmp. no-cache on HTML for
      # the same reason as the wiki: edits must show on the next reload.
      "http://tmp.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1

        root * /var/www/tmp
        file_server
        encode zstd gzip
        @html path *.html /
        header @html Cache-Control "no-cache"

      '';

      # The personal site, same shape as tmp. Astro builds directory
      # indexes (/me/index.html), so file_server alone resolves /me/.
      "http://necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1

        # The card is the front page until the piano startpage exists;
        # 302 so browsers don't cache it past that.
        redir / /me/ 302

        root * /var/www/necoconeco
        file_server
        encode zstd gzip
        @html path *.html */
        header @html Cache-Control "no-cache"

      '';

      "http://www.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1

        redir https://necoconeco.net{uri} 301

      '';

      # file_server, not a proxy: 90 prerendered pages, no runtime behind
      # them. The webRoot is a quoted STRING rather than a path literal -- a
      # literal is copied into the nix store at eval, which would put 7.6M of
      # build output in a store path and turn every content edit into a full
      # nixos-rebuild. Served out of /var/www because /home/khoa is 0700 and
      # caddy (uid 239) cannot traverse it.
      # HTML went out with no Cache-Control, so browsers heuristically cached
      # it and a redeploy showed up late -- a stale sidebar/title lingered on
      # pages visited before the change. no-cache keeps ETag revalidation but
      # forces a conditional request every load: cheap 304s, edits visible on
      # the next navigation. Assets carry a content hash in their URL, so they
      # are left to cache normally and only HTML is matched.
      "http://fau-cyber-wiki-test.necoconeco.net:8080".extraConfig = ''
        bind 127.0.0.1

        root * /var/www/fau-cyber-wiki-test
        file_server
        # Compress text at the origin. Cloudflare compresses at its edge for
        # visitors, but Caddy was sending raw bytes to it and to anything that
        # reaches the box directly; ~4x on CSS/JS/HTML either way.
        encode zstd gzip

        @html path_regexp (\.html$|/$)
        header @html Cache-Control "no-cache"

        # Every CSS/JS link carries a build stamp in its query string that
        # changes whenever the file does, so a cached copy can never go stale
        # (a changed file is a new URL). Mark them immutable for a year. Fonts
        # and images are not busted and keep the default.
        @static path *.css *.js
        header @static Cache-Control "public, max-age=31536000, immutable"

      '';
    };
  };

  # The wiki's served root: owned by khoa so `hugo` output copies in without
  # sudo, 0755 so caddy can read it.
  systemd.tmpfiles.rules = [
    "d /var/www                     0755 root root - -"
    "d /var/www/tmp                 0755 khoa users - -"
    "d /var/www/necoconeco          0755 khoa users - -"
    "d /var/www/fau-cyber-wiki-test 0755 khoa users - -"
    "d /var/www/weedaq              0755 khoa users - -"
    "d /var/lib/fau-cyber-wiki      0755 khoa users - -"
    "d /var/lib/magi-docs-mirror     0755 khoa users - -"
  ];

  # Continuous deployment for the wiki. sakaki is outbound-only behind
  # cloudflared, so GitHub cannot push in -- the box polls instead. A cycle
  # that finds the hash unchanged exits before doing any work, so the
  # steady-state cost is one fetch every five minutes.
  #
  # The deploy checkout is NOT ~/projects/fau-cyber-security-club-wiki. That
  # is khoa's working copy and gets edited by hand; a deploy sharing it would
  # either publish half-finished local work or wedge on a dirty tree. This
  # one is `reset --hard` to origin/main every cycle, which is only safe
  # because nothing ever edits it.
  systemd.services.fau-cyber-wiki-deploy = {
    description = "Build and publish the FAU Cyber Security Club wiki from origin/main";
    path = [
      pkgs.git
      pkgs.hugo
      pkgs.rsync
    ];
    serviceConfig = {
      Type = "oneshot";
      User = "khoa";
      Group = "users";
      WorkingDirectory = "/var/lib/fau-cyber-wiki";
    };
    script = ''
      set -euo pipefail
      # First cycle after a rebuild finds the tmpfiles dir empty and seeds it,
      # then falls through and publishes. Every later cycle takes the else arm.
      if [ ! -d .git ]; then
        git clone --quiet --recurse-submodules \
          https://github.com/dxcently/fau-cyber-security-club-wiki.git .
      else
        git fetch --quiet --prune origin main
        if [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ]; then
          exit 0
        fi
        git reset --hard --quiet origin/main
        # relearn is a submodule: without this hugo builds a layout-less site
        # rather than failing, which would publish a broken wiki silently.
        git submodule update --init --recursive --depth 1
      fi
      # baseURL is passed here, never committed -- hugo.toml keeps its
      # placeholder so the repo is not pinned to one deployment hostname.
      hugo --quiet --baseURL https://fau-cyber-wiki-test.necoconeco.net/
      rsync -a --delete public/ /var/www/fau-cyber-wiki-test/
    '';
  };

  systemd.timers.fau-cyber-wiki-deploy = {
    description = "Poll origin/main for FAU Cyber Security Club wiki changes";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
    };
  };

  # Read-only docs mirror into the Magi vault. The repo is the authority: this
  # copies necoconeco's and Aoide's docs/ in ONE direction, so their docs are
  # readable from Magi. Anything edited in the Magi copy is overwritten on the
  # next cycle -- edit the repo instead. .obsidian/ is excluded so a repo's own
  # Obsidian config does not nest inside the vault.
  #
  # The checkouts live here, not in ~/projects: like the wiki deploy they are
  # `reset --hard` to origin every cycle, which is only safe because nothing
  # ever edits them.
  systemd.services.magi-docs-mirror = {
    description = "Copy necoconeco's and Aoide's docs/ into the Magi vault";
    path = [
      pkgs.git
      pkgs.rsync
    ];
    serviceConfig = {
      Type = "oneshot";
      User = "khoa";
      Group = "users";
      WorkingDirectory = "/var/lib/magi-docs-mirror";
    };
    script = ''
      set -euo pipefail
      # One repo's docs/ into its own Magi folder. The first cycle finds the
      # tmpfiles dir empty and shallow-clones; every later cycle follows origin's
      # default branch and resets to it, so the checkout is never stale.
      mirror() {
        name="$1"
        url="$2"
        if [ ! -d "$name/.git" ]; then
          git clone --quiet --depth 1 "$url" "$name"
        else
          git -C "$name" fetch --quiet --depth 1 origin HEAD
          git -C "$name" reset --hard --quiet FETCH_HEAD
        fi
        mkdir -p "/home/khoa/Magi/11 ⧉ SHARES/$name"
        rsync -a --delete --exclude .obsidian/ --exclude .mneme/ \
          "$name/docs/" "/home/khoa/Magi/11 ⧉ SHARES/$name/"
      }
      mirror necoconeco https://github.com/dxcently/necoconeco.git
      mirror Aoide https://github.com/dxcently/Aoide.git
    '';
  };

  systemd.timers.magi-docs-mirror = {
    description = "Refresh the Magi docs mirror from both repos";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
    };
  };

  # Calendar events as notes in the Magi vault, one note per occurrence from
  # today through today+14, from two read-only sources.
  #
  # Radicale's own collection folders, instead of logging in: they are group
  # radicale and umasked 0027, so the unit joins that group for this run only
  # (khoa is not a member) and a read needs no credential to store or expire,
  # while nothing here ever writes back.
  #
  # The user's private Canvas calendar feed, whose URL is one line of a 0600
  # file at ~/.config/magi-events/canvas.url: a credential, read by this unit as
  # khoa and never logged. The last good copy is cached at
  # ~/.cache/magi-events/canvas.ics and reused for an hour, so the feed is asked
  # once an hour rather than on every tick, and a failed fetch falls back to it.
  # The unit declares no network restriction today, so nothing was needed to
  # reach it; a missing URL file just means Canvas is skipped.
  #
  # That feed is also mirrored into its own Radicale calendar, `canvasCalendar`
  # above, over CalDAV on loopback as the login in ~/.config/magi-events/magi.auth
  # -- one `user:password` line, 0600, on the box, never in this repo -- so a
  # phone and the Lam plugin's server source see the course dates the vault
  # writes notes for. A resource per event, written only when the feed changed:
  # the hashes live in ~/.cache/magi-events/radicale-canvas.json, which is also
  # the list of what this mirror may delete, and a fetch that failed or arrived
  # empty deletes nothing. That idempotence is what the storage hook below needs:
  # it reruns this unit after every Radicale write, and a run that writes nothing
  # fires no hook.
  #
  # The rules that keep the vault safe: a day with no event gets no note at all
  # rather than an empty one, a note is deleted only while today is inside its
  # day's range, only if it carries the generated marker, and only if the source
  # it names loaded this run -- so a source that failed never deletes, and
  # yesterday's notes stay as history. An unreadable or unparseable Radicale
  # aborts the run before anything is written or deleted; a Canvas that loads
  # nothing leaves its notes exactly as they are while Radicale still syncs. A
  # file without the marker is never overwritten, so a collision moves to the
  # next free " (2)", " (3)" name.
  #
  # The same sources are exported beside the notes as plain calendar files,
  # `02 ◇ BALTHASAR/Calendar/`: one `.ics` per Radicale collection, named for its
  # displayname and holding every VEVENT it stores (a series and its overrides
  # together) with the VTIMEZONEs they name. Canvas is one of those collections,
  # so `canvas.ics` is that export and nothing else writes it -- a single path
  # from the mirror to the vault. A VTODO-only calendar writes no file, a file is
  # rewritten only when its bytes changed, and only a file carrying this
  # generator's PRODID is ever removed -- so nothing else in that folder is
  # touched. The Lam calendar is skipped by both halves (see `lamCalendar` at the
  # top of this file): its events are originals in this very vault, so an .ics or
  # a note per occurrence would duplicate them, and a file an earlier run wrote
  # for it is removed by that same PRODID rule. Canvas notes come from the feed
  # alone -- the collection the mirror writes contributes none -- so one
  # assignment is one note.
  systemd.services.magi-events = {
    description = "Write calendar events into the Magi vault, as notes and as .ics files";
    # A sync writes many items, and each one triggers the path unit below;
    # systemd's default start limit is 5 starts per 10s, and a service that
    # hits it takes its path unit down with it (systemd.path(5)), so the limit
    # is off here. The path unit's own trigger limit stays as the guard.
    startLimitIntervalSec = 0;
    # The program is pkgs/magi-events now, not a file beside this host.
    serviceConfig = {
      Type = "oneshot";
      User = "khoa";
      Group = "users";
      SupplementaryGroups = [ "radicale" ];
    };
    script = "${pkgs.callPackage ../../pkgs/magi-events { }}/bin/magi-events";
    environment = {
      # Collection ids the generator leaves alone entirely; it knows nothing
      # about any of them beyond this line, so the list is the host's to state.
      MAGI_EVENTS_SKIP_COLLECTIONS = lamCalendar;
      # The collection the feed is mirrored into, path and all. It is the only
      # thing the generator writes, and the only place its name for the vault's
      # canvas.ics comes from.
      MAGI_EVENTS_CANVAS_COLLECTION = canvasCalendar;
    };
  };

  systemd.timers.magi-events = {
    description = "Refresh the Magi events notes";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
    };
  };

  # Radicale's storage hook rewrites a trigger file after every change to a
  # calendar, and this reruns the generator the moment that write closes -- on
  # the write that first creates the file too, since systemd fires a
  # PathChanged watch when the watched path comes into existence. The timer
  # above stays as the safety net and the Canvas refresher.
  systemd.paths.magi-events = {
    description = "Refresh the Magi events notes when Radicale writes";
    wantedBy = [ "paths.target" ];
    pathConfig = {
      PathChanged = "/var/lib/radicale/collections/magi-trigger";
      Unit = "magi-events.service";
    };
  };

  # hugo builds the wiki. Nothing else on this box uses it, and no other host
  # selects it. It is a catalogue entry generated from modules/dendrites/packages.nix.
  habit.dendrites.hugo.enable = true;

  # Aoide, headless: the CLI + aoided runtime, the A2A door and the mesh's
  # HTTPS relay. No paint lanes, no rice -- nothing paints on this box. The
  # core baseline (aoide.enable, the A2A door, the secrets broker) comes from
  # the shared dendrite (modules/dendrites/aoide.nix), chiyo and osaka's
  # same one; everything below is what varies on THIS box. The door binds
  # loopback:8710; osaka delivers mail into it over an ssh tunnel (a signed
  # request, which the bearer does not gate). spawnAgent is claude, with
  # spawnPath carrying its package onto the unit's PATH so the door can
  # actually exec it.
  #
  # aoide.necoconeco.net is public ingress, and a caller behind cloudflared
  # reaches loopback services as loopback. bearerSecret names a broker
  # secret the door resolves per connection; once set, loopback stops being
  # a trust signal for unsigned callers and a failed resolve refuses them
  # all (CONTRACTS.md §6, the bearer-token amendment). The secret's value is
  # created on the box as the broker user (`sudo -u aoide-secrets aoide secrets
  # add a2a-door --consumers a2a-door`, then `… secrets put a2a-door`), never in
  # this repo; broker membership (khoa, just below) reads secrets, never writes them.
  aoide.a2a = {
    spawnAgent = "claude";
    spawnPath = [ pkgs.claude-code ];
    discoveryAdvertise = true;
    bearerSecret = "a2a-door";
  };
  aoide.mail.adapter.enable = true;
  # Secrets broker (Aoide workstream #58, deployed P-V4): own uid behind a
  # socket-only door, TOTP-gated. The operator joins the access group;
  # enrollment is a separate, User-initiated act — never part of the switch.
  aoide.secrets.members = [ "khoa" ];

  # Pins stateful-data formats from the first install; do not change it.
  system.stateVersion = "23.11";

}
