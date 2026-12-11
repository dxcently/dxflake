# osaka-builder — hand builds to osaka, the fast box. The daemon signs in as
# osaka's `nixremote` with this host's own SSH host key, so no new secret exists;
# osaka lists each client's host key (hosts/osaka/default.nix).
#
# osaka is reached on the LAN: it sits on a different tailnet from its clients.
# Off the LAN the connect gives up after five seconds.
#
# Nix has no builder fallback — an unreachable builder is fatal only when local
# builds are off, so `max-jobs` is the whole policy:
#
#   max-jobs = 0   the deploy fails off the LAN and retries at its next poll
#   max-jobs = 2   it compiles here instead, on battery
#
# Neither answer suits a laptop that changes networks, so comin's answer follows
# the network. `comin-nix-config` probes osaka's SSH port and writes the one line
# comin reads at start (`EnvironmentFile`), and a timer re-probes every five
# minutes: a changed answer rewrites the line and restarts comin, which loses
# only the build in flight. At home comin still builds on osaka or not at all.
#
# A client is trusted on osaka's store, so whatever it adds there reaches every
# host osaka builds for. sakaki faces the internet and builds for itself.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  osaka = "192.168.1.201";
  policyFile = "/run/comin-nix.env";
  localJobs = 2;
  systemctl = "${config.systemd.package}/bin/systemctl";
in
{
  systemd.services = lib.mkIf config.services.comin.enable {
    comin.serviceConfig.EnvironmentFile = "-${policyFile}";

    comin-nix-config = {
      description = "Choose comin's builder policy: osaka when it answers, this host when it does not";
      wantedBy = [ "comin.service" ];
      before = [ "comin.service" ];
      serviceConfig.Type = "oneshot";
      script = ''
        if ${pkgs.coreutils}/bin/timeout 3 ${pkgs.bash}/bin/bash -c '</dev/tcp/${osaka}/22' 2>/dev/null
        then next="max-jobs = 0"
        else next="max-jobs = ${toString localJobs}"
        fi

        line="NIX_CONFIG=\"$next\""
        if [ "$(cat ${policyFile} 2>/dev/null)" = "$line" ]; then exit 0; fi
        printf '%s\n' "$line" > ${policyFile}

        # Started ahead of comin, this IS the policy comin is about to read; only
        # a timer firing against a running comin holds a stale answer.
        if ${systemctl} is-active --quiet comin.service; then
          ${systemctl} try-restart comin.service
        fi
      '';
    };
  };

  systemd.timers = lib.mkIf config.services.comin.enable {
    comin-nix-config = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnUnitActiveSec = "5min";
    };
  };

  nix = {
    distributedBuilds = true;
    settings.builders-use-substitutes = true;
    buildMachines = [
      {
        hostName = "192.168.1.201";
        sshUser = "nixremote";
        sshKey = "/etc/ssh/ssh_host_ed25519_key";
        protocol = "ssh-ng";
        system = "x86_64-linux";
        maxJobs = 8;
        speedFactor = 10;
        supportedFeatures = [
          "big-parallel"
          "kvm"
          "nixos-test"
          "benchmark"
        ];
      }
    ];
  };
  programs.ssh.knownHosts.osaka = {
    hostNames = [ "192.168.1.201" ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPqMuS6SKujGuBlEaJNOeyJPqN3uXUbiyi8BbHpVgkNS";
  };
  programs.ssh.extraConfig = ''
    Host 192.168.1.201
      ConnectTimeout 5
  '';
}
