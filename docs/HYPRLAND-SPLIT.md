# The Hyprland split — what moved where

`modules/dendrites/compositor/hyprland/hyprland.nix` was 543 lines carrying five
unrelated jobs. This is the map from those blocks to the files that own them
now. Read it once; after that the file headers are the reference.

## The rule the split follows

**The compositor provider is what makes Hyprland *run*.** Session, monitors,
environment, the systemd handoff. A host that selects it gets a working,
navigable Hyprland and nothing opinionated.

**Everything else is ecosystem** and is selected by name. What is written
against Hyprland itself lives in the provider's own folder —
`modules/dendrites/compositor/hyprland/`, beside the provider entry it is
written against; the compositor-agnostic surfaces sit at the dendrite root.
Each one is independently selectable because each
answers a question a host can answer differently — chiyo answers all of them
with Aoide's lanes instead, selects neither `shell` nor `hyprland`, and
imports the single dendrite (`hyprlock`) it still wants.

## Old block → new owner

| old block (`compositor/hyprland/hyprland.nix`)            | lines   | owner now                           |
| ------------------------------------------------ | ------- | ----------------------------------- |
| `programs.hyprland` (enable, withUWSM)            | 56-59   | `compositor/hyprland/hyprland.nix`           |
| `home.sessionVariables.NIXOS_OZONE_WL`            | 81      | `compositor/hyprland/hyprland.nix`           |
| `hyprland.{enable,systemd.enable,xwayland}`       | 85-104  | `compositor/hyprland/hyprland.nix`           |
| session handoff + `hyprland-session.target`       | 70-72, 161-163, 184, 512-537 | `compositor/hyprland/hyprland.nix` |
| `monitor` (catch-all)                             | 134-141 | `compositor/hyprland/hyprland.nix`           |
| `monitor` (a host's panels)                       | 134-141 | `hosts/<host>/default.nix`, after the catch-all |
| `env`                                             | 143-148 | `compositor/hyprland/hyprland.nix`           |
| `exec-once` (user programs)                       | 164-183 | `compositor/hyprland/autostart.nix`; no per-panel wallpaper line (osaka's quickshell lane draws it) |
| `hyprpolkitagent` package                         | 77      | `compositor/hyprland/autostart.nix`  |
| `settings.extraConfig` windowrules 1-6            | 186-233 | `compositor/hyprland/keybinds.nix`   |
| `workspace` (shared rules)                        | 235-262 | `compositor/hyprland/keybinds.nix`   |
| `workspace` (a host's rules)                      | 235-262 | `hosts/<host>/default.nix`, after the shared rules |
| `bind`, `bindm`                                   | 264-344 | `compositor/hyprland/keybinds.nix`; the SUPER+D vesktop bind is `hosts/osaka/default.nix` |
| `input`                                           | 346-358 | `compositor/hyprland/keybinds.nix`   |
| `hyprshot`, `hyprpicker` packages                 | 78-79   | `compositor/hyprland/keybinds.nix`   |
| `general` (incl. theme borders)                  | 360-368 | `compositor/hyprland/decoration.nix` |
| `decoration`                                      | 370-387 | `compositor/hyprland/decoration.nix` |
| `layerrule` (waybar)                              | 398-400 | `compositor/hyprland/decoration.nix` |
| `animations`                                      | 412-423 | `compositor/hyprland/decoration.nix` |
| `dwindle`/`master`/`scrolling`/`misc`/`ecosystem` | 425-447 | `compositor/hyprland/decoration.nix` |
| `plugins = [ hyprglass ]` + the ABI note          | 106-122 | `compositor/hyprland/hyprglass.nix`  |
| `layerrule` (aoide-*)                             | 401-410 | `compositor/hyprland/hyprglass.nix`  |
| `plugin:hyprglass { … }` config                   | 450-473 | `compositor/hyprland/hyprglass.nix`  |
| kitty aero-glass windowrules                      | 486-510 | `compositor/hyprland/hyprglass.nix`  |

## Per-host panels

The provider owns the monitor list and the workspace list, not their contents.
The provider writes only the catch-all fallback, and `keybinds.nix` the shared
workspace rules. A host appends its own `monitor =` and `workspace =` lines in
its file with `lib.mkAfter`, so the result is one list in order. A host names
its own panels there: osaka's sideways-T and its HDMI-A-1 rules are
in `hosts/osaka/default.nix`, and a host with no named panels gets the catch-all
alone.

## Independently selectable, vs. private helper

Selectable — each has a catalogue line, can be named on its own, and is named
by exactly one aggregation:

| name                   | path                                          | half        | named by     |
| ---------------------- | --------------------------------------------- | ----------- | ------------ |
| `compositor`           | `dendrites/compositor` (provider)             | system+home | `shell`      |
| `satty`                | `dendrites/satty.nix`                         | home        | `shell`      |
| `hyprland-autostart`   | `dendrites/compositor/hyprland/autostart.nix` | home        | `hyprland`   |
| `hyprland-decoration`  | `dendrites/compositor/hyprland/decoration.nix`| home        | `hyprland`   |
| `hyprland-keybinds`    | `dendrites/compositor/hyprland/keybinds.nix`  | home        | `hyprland`   |
| `hyprglass`            | `dendrites/compositor/hyprland/hyprglass.nix` | home        | `hyprland`   |

Private helpers — no catalogue line, reachable only from the file that imports
them by relative path:

| path                                                    | imported by                              |
| ------------------------------------------------------- | ---------------------------------------- |
| `dendrites/compositor/hyprland/session-import.nix`      | `compositor/hyprland/hyprland.nix`       |
| `dendrites/compositor/hyprland/hypr-session-import.sh`  | `compositor/hyprland/session-import.nix` |

**The folder agrees with the membership, and only there.** The dendrite root is
flat: one file per single-implementation capability, and grouping is the
aggregations' job, never a directory's. A directory under `dendrites/` means
one of three things. `fastfetch/` is a capability that needs several files.
`compositor/` and `gpu/` carry a `default.nix` provider registry and import
only the chosen provider. Inside such a registry, each implementation gets a
folder of its own — `compositor/hyprland/` — holding the provider entry plus
everything written or compiled against that compositor: the four members the
`hyprland` aggregation names, and nothing else. A host that answers with
another provider never imports the folder, so none of it is evaluated. Nothing
walks the folder, and every dendrite in it is reachable only through its own
catalogue line. The surfaces (`satty`; `rofi`, `waybar` and `wlogout` went with
yomi-strix, the last host that drew them) predate the split and are compositor-agnostic, which is why they sit at the root and belong
to `shell`. What a host gets is still decided by the aggregation that names a
dendrite, never by where it sits.

## Packages

The compositor implementation installs nothing. Two rules decide where a
package goes instead.

**A package whose only caller is one dendrite is that dendrite's dependency**,
not free-floating membership, so the three `hypr*` tools travel with the file
that invokes them: `hyprpolkitagent` → `hyprland-autostart` (it runs
`systemctl --user start` on it), `hyprshot` + `hyprpicker` →
`hyprland-keybinds` (its binds shell out to both). Both dendrites are the
`hyprland` aggregation's, so a host on another compositor installs neither.

**A package nothing in particular calls is an ordinary package entry.** It is one
line of `modules/dendrites/packages.nix`, and the aggregation that wants it names
it in `members`. The Wayland tool belt (awww, wl-clipboard, cliphist,
brightnessctl, ydotool, yad, zenity) is selected by the `shell` aggregation.
`satty` is the satty dendrite's own, selected by shell's home members, and
`dunst` is installed by shell's own `module`, because the Aoide `dunst` lane owns
that name. There is no `hyprland-packages` dendrite any more, nor
`desktop-packages` or `gaming-packages`: `desktop` and `gaming` name their
packages the same way. Nothing in the tool belt is Hyprland-specific, so it stays
with the compositor-agnostic half.

Package entries install at `mkOrder 1400` in `system.path`, after a dendrite's
own packages, which sit at the default order. Where a dendrite and a package
provide the same file, the dendrite wins.

Package *builds* did not move: `pkgs/` is untouched, and `pkgs.hyprglass`
still comes from the Aoide input's overlay.

**One duplicate removed.** `waybar` was installed twice — once by the tool belt
into `environment.systemPackages`, and again by
`programs.waybar.enable` into `home.packages`. The systemPackages copy is gone;
the module option's copy is the one that was always carrying the config.

## Not evaluating Hyprland on a non-Hyprland host

`pkgs.hyprglass` is a plugin compiled against one compositor commit, so it must
never be evaluated on a host that picked a different compositor.

Aggregation membership is **static** — `members` is data read before any
provider answer is known — so a Hyprland-only dendrite parked in `shell` would
still be evaluated by a host that answered `compositor.provider` with something
else. Putting it in a *sibling aggregation* is what actually gates it, because
selection happens one level up:

1. the provider registry imports only the chosen implementation, and
2. every Hyprland-only dendrite is named by `modules/aggregations/hyprland/`,
   which a non-Hyprland host simply does not select.

habit's suite proves both against a backend aggregation whose only member
throws on import: selecting the provider-bearing sibling and forcing the whole
resolution never reaches it, and selecting `backend` does throw, which keeps
the first honest.

## Generated-config fix that came with the move

The windowrules used to live in `settings.extraConfig`, and `settings` renders
`key=value` — so every generated `hyprland.conf` carried a literal, bogus
`extraConfig=` keyword line ahead of them. They now sit in the **top-level**
`extraConfig` (`types.lines`, emitted raw at the end of the file), byte for
byte otherwise. The stray keyword is gone.

## The Lua move

Hyprland 0.57 dropped hyprlang, so the owners above write home-manager's Lua
form now (`configType = "lua"` in the provider; AGENTS.md, "The Hyprland
split", has the shapes). The rows keep their owners; only the spelling moved:
`exec-once` is a `hyprland.start` hook, `exec-shutdown` a `hyprland.shutdown`
hook, `workspace` is `workspace_rule`, `bindm` is a `bind` with
`{ mouse = true }`, and the windowrule blocks that went to the top-level
`extraConfig` are `window_rule` entries in `keybinds.nix`.
