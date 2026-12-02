# AGENTS.md — dxflake

A multi-host NixOS flake (`chiyo` laptop · `osaka` workstation · `sakaki` server ·
`yomi` borrowed school PC).
This file is a **registry**: where things live and how to add them. For the *why*,
read `README.md` and `~/Aoide/docs/architecture/NIX-COMPOSITION.md`, which is the
authoritative design this tree implements. To add a file, start from
`templates/` — one copyable example per authoring role, with `templates/README.md`
mapping role to destination.

## How it operates

Selection is resolved **before** any platform module graph exists.

`mkDefault` sets definition priority and cannot decide imports; `mkIf` cannot keep
an imported module's declarations out of the graph that imported them. So
the constructor (`inputs.habit.lib.composition`, applied in `flake.nix`)
resolves the whole selection first, with an ordinary
`lib.evalModules` pass that knows nothing about NixOS, and only then assembles
the import list:

```text
modules/default.nix (catalogue)  modules/aggregations/ (discovery)  hosts/<host>
                              |
      gate     which aggregations did this host or its users select?
                              |
      select   import THOSE bodies; they declare their provider selectors
               and write their membership. No other body is read.
                              |
      enabled names + chosen providers + per-user home selections
                              |
      match    which override records name something this host selected?
                              |
      platform import ONLY the dendrite and provider files selection kept
                              |
        dendrite system halves + accounts + per-user home halves
            + the overlays and modules the matched records carried
                              |
                     nixpkgs.lib.nixosSystem
```

The gate step exists because the host interface nests provider choices under the
aggregation that owns them, and those option names come from the aggregation's
own body. In the gate step every discovered aggregation declares only `enable`
and the rest of its attrset is freeform and ignored; in the select step the
chosen bodies declare the real thing. A body is **data**, so it cannot enable
another aggregation — the gate step's answer is final, and no recursion
machinery exists.

**The evaluation boundary, exactly.** `modules/aggregations/default.nix` names
directories without importing them. An aggregation body is imported iff this
host *or one of its users* selected it — the union, so a body a user selected is
also present, gated off, in the host scope. A dendrite implementation and a
provider file are imported only in the platform pass, only if selection kept
them. Nothing else under `modules/dendrites/` is read at all.

**Override records are the one weaker boundary, and it is stated rather than
glossed.** `modules/overrides/*.nix` is imported on every host, because matching
means reading which dendrites a record targets. What an unmatched host never
spends is the *work*: `overlay`, `system` and `home` are functions and nothing
calls them. Keep imports, fetches and package computation inside those functions
— metadata that computes defeats this, and only the function bodies are proved
cold.

- **Catalogue** — `modules/default.nix`. A function of one optional argument,
  `packages` (default `modules/dendrites/packages.nix`), returning plain data:
  one `name = ./path;` line per capability, `aggregations = import ./aggregations;`,
  and the generator's one entry per package line, named by its path's last
  segment. Call it as `import ./modules { }`. The generator throws, naming the
  name, on a clash with a hand-written entry, a repeated path, or two paths
  sharing a last segment. It generates `habit.dendrites.<name>.enable` and `.provider`, so an unknown
  name fails as an option that does not exist, naming the file that asked for
  it. A name with no catalogue line is unreachable, which is what shelving means
  now (the `_` filename prefix is the older convention and still marks parked
  files).
- **Rules** — the catalogue's optional `rules` field, in `modules/default.nix`:
  a map from catalogue name to plain data, read beside the selection and never
  importing anything. `needs = [ … ]` refuses a selection whose system or home
  half lacks a named need; `hosts = [ … ]` refuses a selection on any other host;
  `homes = n` refuses more than `n` users' homes on one host. A rule only
  refuses, it never selects, and a failing rule names itself and what it broke.
  The rules, their messages and what a rule cannot express are in habit's
  [`docs/rules.md`](https://github.com/dxcently/habit/blob/b9b3789d71df8a54faa00b483c28e760927636b4/docs/rules.md)
  at v0.7.1 (b9b3789).
- **Dendrite** — a selectable capability, with two halves. One file is a plain
  NixOS module, which is its system half; `habit.home = { … };` beside it is its
  home half. Or a directory whose `default.nix` lists `providers = { … }` and
  imports none of them.
- **Provider** — one implementation of a multi-implementation capability, and
  exclusive within a scope. `compositor` and `gpu` are the worked examples; the
  unchosen file is never imported. A single-implementation dendrite has no
  provider option at all. A registry may give each provider a folder of its own —
  `compositor/hyprland/hyprland.nix` — holding that provider's entry file plus
  every dendrite written or compiled against that implementation, so the folder
  is as unreachable as the file was.
- **Aggregation** — one group, one directory: `modules/aggregations/<group>/default.nix`.
  Its `default.nix` is plain data — no options, no `mkIf`, no arguments:

  ```nix
  {
    description = "One line, shown on the generated enable option.";
    system = {
      members = [ "catalogue-name" … ];   # single-implementation members
      providers.compositor = null;        # provider-bearing member, no default
      module = { … };                     # optional preference that rides along
    };
    home = {
      members = [ … ];
      providers.notifications = "mako";   # shared default a user may override
      module = { … };                     # optional
    };
  }
  ```

  `modules/aggregations/default.nix` discovers every immediate child directory
  holding a `default.nix` and does nothing else — there is no collector line to
  add. `habit.aggregation.desktop.enable` on the host selects the `system` half;
  `habit.users.khoa.aggregation.desktop.enable` selects the `home` half. An
  absent half is a real answer, not a placeholder.

  Each key of a `providers` attrset becomes a selector on that aggregation's own
  interface, in that scope — which is where a host states its choice:

  ```nix
  habit.aggregation.shell = {
    enable = true;
    compositor.provider = "hyprland";
  };
  ```

  Membership and provider are `mkDefault`, so an ordinary selection outranks
  them, two aggregations naming the same dendrite on the same terms **merge**
  into one selection, and two that name different providers for it collide with
  both values in the error. Import order never picks a winner.

  What a group **installs** is membership too. A package is one line of
  `modules/dendrites/packages.nix`, and each line is a catalogue entry named by
  its path's last segment, so a group names it in `members` like a dendrite.
  Package entries install at `mkOrder 1400` in `system.path`, after a dendrite's
  own packages (default order), so a dendrite wins a collision with a package.
  Collisions resolve first-wins.

  Membership is **static**: the list does not vary with the provider that was
  chosen. So a member only one implementation can run — a compositor plugin, a
  config written in that compositor's own language — belongs to an aggregation
  of its own, beside the provider-bearing one. `shell` holds what any wlroots
  compositor can run and owns `compositor.provider`; `hyprland` holds what
  only Hyprland can, and a host on another compositor selects `shell` alone.
- **Override record** — a fix that belongs to a capability rather than to a
  host: `modules/overrides/<name>.nix`. It names the dendrites it is about,
  optionally the hosts it is confined to, and carries an `overlay`, a `system`
  module, a `home` module, or any combination:

  ```nix
  {
    dendrites = [ "browser" ];        # catalogue names — required
    hosts = [ "osaka" "sakaki" ];     # optional; omit for every host that selected one
    overlay = _final: prev: { … };    # host package set
    system = { lib, ... }: { … };     # deferred platform module
    home = { … };                     # rides only the users who chose a target
  }
  ```

  Discovery is every `*.nix` file beside `modules/overrides/default.nix`; there
  is no catalogue line. A record **never selects anything** — targeting a
  capability nobody chose is a record that does not apply. A record applies at
  most once however many of its targets were selected, matched records apply in
  record-name order, and a record outranks everything the constructor imported
  on its behalf while the host module still outranks the record.
  Unknown fields, unknown targets and unknown host names fail on *every* host,
  naming the record — a broken record cannot hide on the machines it would not
  have applied to.
- **Nucleus and network** — the two aggregations every host selects.
  `modules/aggregations/nucleus/` is boot, networking, security, sops and system,
  plus the package floor, `python` and `fastfetch`, and the home half, the command
  line (bash, git, neovim …) that the host line sends to every user;
  `modules/aggregations/network/` is avahi, openssh and tailscale. Each
  host also selects the `postgresql` dendrite by name and sets its own
  `system.stateVersion`. A host drops a member with
  `habit.dendrites.<name>.enable = false`, with these caveats: `boot` is the
  bootloader, so the host must declare its own or evaluation fails; `networking`
  carries the hostName, NetworkManager, the wg0 WireGuard config, the firewall
  line, one authorized key on the login account, and the network-manager-applet
  and wireguard-tools packages (deselected, the hostName is `nixos`,
  NetworkManager and wg0 are gone, that key and both packages are gone, and the
  firewall stays up because NixOS defaults it on); `system` carries the time zone,
  locale categories, nix settings and substituters, `allowUnfree`, the default
  editor and dconf (deselected, the time zone is unset, unfree packages are
  refused, and the rest fall back to the platform defaults); and `openssh` is the
  only sshd, which a host routing ssh through `dx.cloudflared` needs. `sops` is
  sops-nix, whose `sops.*` options the `tailscale`, `cloudflared`, `syncthing`,
  `slskd` and `comin` dendrites write, and the registry's `rules` (below) refuse a host that
  keeps any of those five with sops switched off, naming each dendrite and the
  switch. `postgresql`
  is not the only thing that starts postgres: on sakaki immich does, so
  deselecting the dendrite there only restores nixpkgs' authentication defaults.
  The package floor is nucleus's members, one catalogue entry each, generated from
  `modules/dendrites/packages.nix`: a plain list of names, not a module.
- **Desktop and apps** — `desktop` is what keeps a graphical session working
  (audio, fonts, input methods, portals, a terminal and a file manager);
  `apps` is the applications a person works in. osaka and chiyo select both;
  yomi selects `desktop` and names its few apps one by one.
- **yomi** — a borrowed machine, so it is kept small and trusted little. Its
  box keeps the hostname `yomi-strix` (the school club's tailnet and its ssh
  ingress know it by that) while comin builds `nixosConfigurations.yomi`.
  Tailscale runs without our authkey (`tailscale` deselected), and
  `.sops.yaml` lets it decrypt `github-token.yaml` alone: add it to no other
  rule.
- **Aoide** — `modules/aggregations/aoide/` is Aoide's service floor: `aoided`,
  `aoide-secrets`, `aoide-nix`, `aoide-packages` and `melete-adapter`, all
  Aoide catalogue lanes. A host that runs Aoide selects it beside `nucleus`
  (`habit.aggregation.aoide.enable = true`); every host does.
  `aoide-config` is left out on purpose: selecting it would
  freeze the host's `config.toml`. The `aoide` aggregation and the `aoide`
  dendrite share a name and live in separate namespaces (`habit.aggregation`
  and `habit.dendrites`), so neither shadows the other.
- **Halves** — a dendrite's two sides: its system half, the module itself
  (services, packages, hardware), and its home half, `habit.home` (one user's
  Home Manager module). Selecting it for the system applies the system half and
  sends the home half to every user with `home.enable`; selecting it under
  `habit.users.<u>` applies the system half too (`system = true` is the default)
  and sends the home half to that user. `system = false` asks for the home half
  alone. A half with nothing to say is empty, and selecting it fails nothing.

## Adding things

Every row below has a template in `templates/`; `templates/README.md` maps role
to destination.

- **A dendrite** — write the file: a plain module, plus `habit.home` if it has a
  home half. Add one catalogue line, and select it from a host or a group.
  Nothing else.
- **A provider** — add the file and one line to that dendrite's `providers`
  registry; select it where wanted.
- **A capability that needs another, or belongs to one machine** — a `rules`
  entry in `modules/default.nix`: `needs = [ … ]` or `hosts = [ … ]`. The rule
  holds plain catalogue names and host names, and the build refuses a selection
  that breaks it.
- **A group** — a directory under `modules/aggregations/` whose `default.nix`
  holds the data above. Discovery finds it; there is no import line anywhere.
- **A backend-specific member** — one an aggregation cannot name because only
  one provider can run it. Its own group beside the provider-bearing one
  (`modules/aggregations/hyprland/` beside `shell/`), so choosing another
  provider leaves it unselected and unevaluated.
- **A package** — one line in `modules/dendrites/packages.nix`, then a group or
  host selects it by name. A package that needs configuration is a dendrite of
  its own (`python.nix`), and a package a dendrite owns is installed by that
  dendrite's system half, with no line in the list.
- **A rice** — a folder under `rices/<name>/` with a `rice.nix` body, a
  `theme.json` and its `widgets/`, in Aoide's rice shape (AOIDE's
  CONTRACTS §5 v3, which has no `hyprland.conf`). The rice is performed by naming it in
  `habit.rice.declared`; it needs Aoide's strillix runtime. The look only; the
  wiring stays in the slots and dendrites.
- **A shared preference or package fix** — the owning group's `default.nix`,
  once, in the half it rides: `system.module` for a deferred platform
  preference, `home.module` for a home one. Never repeated across hosts.
- **A capability-wide fix** — an override record under `modules/overrides/`,
  when a package or a setting is wrong for everyone who runs the thing.
  Repeating it per host drifts; putting it in the dendrite confuses what the
  thing IS with a patch log; a new aggregation or provider turns a patch into a
  capability. None of those.
- **A host exception** — that host's own selection (`enable = false` beats a
  `mkDefault true`, and `habit.dendrites.<name>.provider` beats a group's
  choice), or an ordinary setting in the host module.
- **A user** — one definition under `users/`, attached by the hosts that want
  it. `users/khoa.nix` is one module: the account, plus `habit.home` for the
  shared home floor. There are no per-host copies.
- **A VM preset** — `vms/<name>.nix`, a whole habit host for
  `snowglobe summon <vm> --preset <name>` that attaches `habit.users.agent`
  (`users/agent.nix`: the agent's home; the account is snowglobe's).
  `lib.snowglobeOffer` lists it; a `_`-prefixed file is parked.

A host file is ONE module: `habit.*` selection first, then its own platform
settings beside it. Those settings are an ordinary NixOS module: hardware
imports, `dx.*` knobs, host-only overlays and packages.

**Never** name a module file from anywhere but the catalogue.

## Reviewing what a host resolved

```sh
nix eval --json .#inventory.osaka | jq        # aggregations, dendrites, providers, users, sources, matched overrides
```

Generated from selection, never maintained by hand.

## Verify

```sh
nixfmt <file>.nix                          # format (repo style)
./tests/selection/run.sh                   # dxflake's real registry and a real host, composed through habit
./tests/templates/run.sh                   # templates/ still copyable and correct
./tests/session-guard/run.sh               # nested Hyprland cannot take the desktop
nix eval .#nixosConfigurations.<name>.config.system.build.toplevel.drvPath
sudo nixos-rebuild switch --flake .#<name> # apply to a host (User only)
```

`tests/selection/` runs dxflake's real registry and the sakaki host through
habit's composition: the selection resolves, its module files import, and the
inventory reports the groups. Composition's own schema, with its fixtures that
throw on import, is habit's suite.

`tests/templates/` assembles a whole tree out of `templates/`, resolves two
hosts against habit's composition, and checks the same non-evaluation there. It
also runs the override template's `system` half through the real NixOS module
system, so "real options" is checked rather than claimed.

`tests/session-guard/` covers the session handoff (below). Its behavioural half
runs the shipped guard script against a stubbed `hyprctl`/`systemctl`/`dbus`,
over instance lists derived from a real `hyprctl instances -j` captured during
a live nesting; its source half renders every host's `hyprland.lua` (or a
lane's `hyprland.conf`) out of the flake and fails if home-manager's unguarded
lines are back. A host the fix
cannot reach is named in the runner with its reason and reports `KNOWN` — and
fails if it ever comes back clean, so the exemption cannot outlive the bug.

## The rice and the palette

A **rice** is Aoide's: a body in `rices/<name>/`, performed by a host naming it
in `habit.rice.declared` and merged with Aoide's own rices through
`inputs.aoide.lib.rices.merge` (`flake.nix`'s `riceHook`). A built-in rice
requires the strillix runtime (`modules/nucleus/assertions.nix`), so a host
that runs none cannot perform one. Every desktop host paints through Aoide's
strillix surfaces; dxflake ships no bar, launcher, power menu or greeter of its
own.

The **palette** is `modules/aggregations/shell/palette.nix`, Rosé Pine, the one
source of the sixteen: `modules/dendrites/stylix.nix` reads `.base16` for the
Stylix floor, and osaka and chiyo read `.override` for
`strillix.theme.override`, so the two hosts paint identically.

## The Hyprland split

`modules/dendrites/compositor/hyprland/hyprland.nix` is the provider and does one
job: make a Hyprland session RUN. Package, Wayland environment, the monitor
list (a host names its panels in its own file, after the catch-all), and the guarded
session handoff below. It installs nothing.

Everything opinionated is a dendrite selected by name.
`modules/dendrites/compositor/hyprland/` holds only what is written or compiled
against Hyprland itself — `hyprland-keybinds`, `hyprland-decoration`,
`hyprland-autostart`, `hyprglass` — and the `hyprland` aggregation names
exactly those four. `satty` is compositor-agnostic, so it sits at the dendrite
root like every other single-file capability and belongs to `shell`, which
selects the Wayland tool
belt as members and installs `dunst` in its own `module`. That folder is the
hyprland provider's: one folder per provider under the `compositor` registry,
holding the provider entry and everything written against that compositor. Nothing walks it; each
file is reachable only through its own catalogue line. (`compositor/` and
`gpu/` carry a `default.nix` — those are provider registries, the thing the
folders sit inside.)

`docs/HYPRLAND-SPLIT.md` maps every old block to the file that owns it now, and
records which units are independently selectable versus private helpers.

The config is Lua. Hyprland 0.57 reads only `hyprland.lua`, so the provider sets
`configType = "lua"` and every file writes home-manager's Lua form: each
`settings.<name>` entry renders as an `hl.<name>(…)` call, options sit under
`settings.config`, `_args` makes a multi-argument call and
`lib.generators.mkLuaInline` passes raw Lua (a dispatcher such as
`hl.dsp.exec_cmd(…)`). Hyprland runs the file more than once while it starts,
so what used to be `exec-once` is a `hyprland.start` hook, never a top-level
call. `Hyprland --verify-config -c <file>` checks a rendered file.

One ordering consequence: `hyprland.start` hooks are registered from two files,
list definitions concatenate in module order, and hooks run in registration
order. The provider pins its guard hook with `lib.mkBefore` so it stays first;
`tests/session-guard` asserts that against the rendered config.

## The session handoff

`wayland.windowManager.hyprland.systemd.enable` is **off** in
`modules/dendrites/compositor/hyprland/hyprland.nix`, and the two lines it used
to write are issued by
`modules/dendrites/compositor/hyprland/hypr-session-import.sh` instead,
from the `hyprland.start` and `hyprland.shutdown` hooks. This is a guard, not a removal: the
environment import, the target restart and the stop on exit all still happen,
and `hyprland-session.target` is re-declared in the dendrite with home-manager's
own `Unit` block, verbatim.

The reason is that home-manager's lines are unconditional, and a nested
Hyprland — one launched from a terminal inside a running session — loads the
same config:

```
  login Hyprland  ── wayland-1 ── owns hyprland-session.target
        └── terminal
              └── nested Hyprland ── wayland-2
                    start hook:    repoints the user manager at wayland-2,
                                   stops + restarts the target, and every
                                   service on it follows into the window
                    shutdown hook: closing the window stops the REAL target
```

The guard asks Hyprland's own IPC — `hyprctl instances` — whether a live
instance started *before* this one. If one did, this instance is not the
session owner and does nothing. Every uncertain answer ("no IPC", "I am not in
the list", "that entry has no timestamp") resolves to *owner*, because a guard
that cannot tell must never be the thing that breaks a login. The script's
header records the two cheaper discriminators that were tried against the live
fleet and rejected.

It cannot be expressed as a home-manager option: the generated line is
`dbus-update-activation-environment … && systemctl …`, and `systemd.variables`
and `systemd.extraCommands` splice into the middle of it, so neither can put a
condition ahead of the part that does the damage. `--all` stays, because
narrowing the variable set here would change what a normal login exports.

**chiyo is not covered.** Its Hyprland config comes from Aoide's compositor
lane, which carries the same defect and belongs to Fable; the durable fix is
upstream (in home-manager, ultimately) and reaches dxflake by pin bump. Patching
it from here would put a second writer on the very leaf options
`modules/dendrites/aoide.nix` documents as a silent-merge trap.
`tests/session-guard/run.sh` reports it `KNOWN` and will fail the moment the
exemption stops being true.

## The Aoide seam

`flake.nix` composes hosts with habit (`inputs.habit.lib.composition`; Aoide's
own habit and nixpkgs inputs follow ours, so one habit is in the graph and
Aoide's packages build against the nixpkgs the hosts run). Stylix, Hyprland and
Quickshell are Aoide's inputs and reach hosts only through its exports; dxflake
declares none of them, and a dendrite that wants one asks Aoide for an export.
Hosts are built through the Aoide input's exports: `nixosModules.nucleus`,
`overlays.default`, `lib.theme`, `lib.rices` and the lanes named in `aoideLanes`. The
registry is dxflake's own and those lanes merged by habit's `mergeRegistries`,
so a name both define is an error, never a silent winner. The `aoide`
aggregation's five members are lanes too, named there beside the rest;
`aoide-config` is named nowhere. Aoide's `stylix` and
`compositor` clash with dxflake's dendrites of the same names and are selected
as `aoide-stylix` and `aoide-compositor`. The nucleus carries Aoide's option
contract and the Stylix module, so no dendrite imports the Stylix module itself.
Cross-lane questions are read from Aoide's enable facts
(`strillix.quickshell.enable`, `strillix.stylix.enable`), never from a lane's own
option. Rices come through `lib.rices.merge` over Aoide's `ricesRoot` and
`./rices`; `riceHook`'s `selectionModules` and `extraModulesFor` are the wiring. A
host performs one rice by writing `habit.rice.declared`, and lists the rices it
only builds in, to stage without a rebuild, as `habit.rice.available`. A rice
name both books define is an error. The ten component slots are in
`modules/default.nix`: each takes Aoide's `parts.<slot>` as its `strillix`
provider, beside dxflake's own provider where one exists (hyprlock). No path
into the Aoide input is named anywhere; do not add one.
A host may name a runtime path on the box, such as the dev checkout
(`aoide.checkout`) or `strillix.hostConfig`, never a path into the input.

Melete and Mneme (`modules/dendrites/{melete,mneme}.nix`) are sakaki-only. Both
build from their canonical **private** GitHub repos — `noah427/melete`,
`noah427/mneme` — pinned to `refs/heads/master` by `flake.lock`. A checkout in
`~/melete` is a place to develop, never the pin: bump with
`nix flake update melete-src` (or `mneme-src`), and use
`--override-input melete-src path:/home/khoa/melete` for a one-off dirty build.
Because the repos and their cargo git dependencies are private, **evaluate as
`khoa`** (`nh os switch`, which is what `dxrebuild` runs) — a bare
`sudo nixos-rebuild` evaluates as root, which has no GitHub credential.

Melete's spawned agent turns use the real `claude` CLI by default
(`[claude] binary = "claude"` in the out-of-band `config.toml`); the pi-agent
shim at `~/.config/melete/bin/melete-agent` is retained on disk but not routed
to.

## Secrets (sops-nix)

`modules/dendrites/sops.nix` wires it: each host decrypts with its **own SSH host
key** (`ssh-to-age`), so no private key is ever copied around. To use a secret:

1. Ensure the host's `ssh-to-age` pubkey is a recipient in `.sops.yaml` (already
   covers all hosts). After changing recipients, re-encrypt:
   `sops updatekeys secrets/<name>.yaml`.
2. Store the encrypted payload in `secrets/<name>.yaml` (`sops secrets/<name>.yaml`).
3. Consume it: `sops.secrets."<name>".sopsFile = ../../secrets/<name>.yaml;`, then
   read `config.sops.secrets."<name>".path`. For string interpolation, render a
   `sops.templates` entry with `config.sops.placeholder."<name>"`.

## Deeper reference

- `~/Aoide/docs/architecture/NIX-COMPOSITION.md` — the authoritative design.
- `README.md` — architecture overview.
- `templates/README.md` — one copyable example per authoring role.
- `~/Magi/06 • MAGI-WIKI/03 Homelab/notes/Build-Runbook.md` — sops setup, adding a host.
