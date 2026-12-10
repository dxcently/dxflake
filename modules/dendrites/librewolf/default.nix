# LibreWolf, and the default web browser for every user who takes the home half.
#
# The browser owns its profile. Apart from the stylesheet below, nothing under
# ~/.librewolf is a home-manager file, so the profile manager, `--createprofile`,
# the settings panes and `about:config` all write where they like; a rebuild
# never fights a change made in the UI, and ~/.librewolf can be the same profile
# on two machines. That is also why `profiles.<name>` is gone: it wrote
# profiles.ini, user.js and chrome/userChrome.css as read-only store symlinks,
# which made the file unwritable (the profile manager answered "Error creating
# profile.") and would have carried a /nix/store path into the other machine's
# profile. chrome/ is the one exception and a narrow one: it is a look, the
# browser only ever reads it, and a look belongs in the repo.
#
# What remains here is defaults, never settings: `settings` below becomes
# ~/.librewolf/librewolf.overrides.cfg, which LibreWolf reads as `defaultPref`,
# so any value chosen in the UI outranks it. The two seeds cover a machine with
# no profile yet and are skipped the moment the browser has an answer of its
# own.
#
# No extension is declared: they come from the Firefox Account sync.
{
  habit.home =
    {
      lib,
      pkgs,
      config,
      ...
    }:
    let
      # Tabs: one switch. `false` (the default) means the browser's own tab strip
      # and its in-sidebar tab list are both off and Sidebery is the only tab UI —
      # the arrangement this desktop runs. `true` brings the stock tab strip back
      # and leaves the sidebar to whatever panel it was last on.
      #
      # Flipping this is not enough on its own: Firefox keeps the sidebar's own
      # state in prefs.js (sidebar.verticalTabs, sidebar.backupState) and in
      # xulstore.json (vertical-tabs.collapsed), and it rewrites those from the
      # window. `~/.local/share/lw-review/lw-sidebar.sh` normalises all four while
      # the browser is closed and relaunches it.
      nativeTabs = true;

      # The default browser has to start with the caller's loader variables out
      # of the way, because an app that hands a URL to `librewolf.desktop` hands
      # its own runtime along with it. LibreWolf then resolves libnss3 from the
      # caller's closure rather than its own and dies before a window exists:
      #
      #   XPCOMGlueLoad error for …/librewolf/libxul.so:
      #   …/nss-3.112.5/lib/libnss3.so: version `NSS_3.113' not found
      #   Couldn't load XPCOM.
      #
      # Claude Desktop is the caller here: its wrapper exports GTK/Qt library
      # paths, and Electron spawns `xdg-open` with stdio ignored, so the failure
      # is silent — the browser simply never opens. Nothing in the session is
      # wrong, which is why the same `xdg-open` from a terminal works.
      launcher = pkgs.writeShellScriptBin "librewolf-launch" ''
        # A profile lock left behind by a browser that was killed or closed
        # uncleanly does not only name a pid: it names the host that wrote it,
        # and here that is `127.0.0.2` while the browser's own host name is the
        # machine's. A lock whose owner is gone therefore still reads as "in use
        # somewhere else", and LibreWolf answers with
        #   LibreWolf is already running, but is not responding.
        # instead of starting. A dead pid is a dead owner whatever the host says,
        # so drop the lock and let the browser start.
        lock="$HOME/.librewolf/default/lock"
        if [ -L "$lock" ]; then
          owner=$(readlink "$lock")
          pid=''${owner##*:+}
          case $pid in
            *[!0-9]* | "") ;;
            *) kill -0 "$pid" 2>/dev/null || rm -f "$lock" "$HOME/.librewolf/default/.parentlock" ;;
          esac
        fi
        exec ${pkgs.coreutils}/bin/env -u LD_LIBRARY_PATH -u LD_PRELOAD -u LD_AUDIT \
          ${config.programs.librewolf.package}/bin/librewolf "$@"
      '';

      # The classic Firefox chrome: github.com/DiegoSainzPardoLaso
      # /Firefox-Classic-Theme-155-158, main at cf5e772. Its `157` set is the
      # one this browser is (LibreWolf 157); the `155-156` set styles the
      # urlbar results for the older markup and leaves the type icon stranded
      # at the row's right edge here.
      #
      # Its User.js asks for two prefs, and both are in `settings` below:
      # legacyUserProfileCustomizations.stylesheets (already true, which is what
      # makes the browser read chrome/ at all) and hoverPreview off, so a tab
      # shows the classic tooltip instead of a thumbnail card.
      chromeTheme = pkgs.fetchFromGitHub {
        owner = "DiegoSainzPardoLaso";
        repo = "Firefox-Classic-Theme-155-158";
        rev = "cf5e772b9cc68e0c66b78d25e871355cc2ccaaf2";
        hash = "sha256-IaCFRvkHrJbGHwFWsl2gtvmECyapOddbnHnKeGpBiXY=";
      };
    in
    {
      programs.librewolf = {
        enable = true;
        # Tabs do not come back after a close, and nothing else is cleared with
        # them. Two prefs: startup.page keeps a launch from restoring the
        # session, and closeWindowWithLastTab goes back to Firefox's own default
        # so the last tab closes its window and the process exits. With it false
        # the window outlived its last tab, LibreWolf ran for days, and every
        # "open" just re-showed a window that had never been closed — no clean
        # shutdown, so nothing that happens on shutdown ever happened either.
        # Cookies, history, logins and site settings are left alone; the session
        # is still written to disk, so crash recovery still works.
        settings = {
          # The librewolf bridge (modules/dendrites/eidolon.nix) is a local XPI
          # nobody has signed, and LibreWolf refuses to policy-install an
          # unsigned add-on: about:policies#errors answers
          # `Download failed - ERROR_SIGNSTATE_REQUIRED` for it. This pref is
          # what lets it in, and it is browser-wide — the honest cost is that
          # any unsigned XPI can now be installed from a file, not just this
          # one. Remove this line and the bridge goes back to being a temporary
          # add-on loaded by hand each session.
          "xpinstall.signatures.required" = false;
          # LibreWolf's own default is false (mozilla.cfg), and a profile with
          # no account syncs nothing — which would quietly cost the extensions
          # and the bookmarks that are now expected to arrive that way. A
          # default, so signing out in the UI still sticks.
          "identity.fxaccounts.enabled" = true;
          # With `nativeTabs = false`: no native vertical-tab list, and the
          # sidebar pinned open because that is where Sidebery lives.
          "sidebar.revamp" = true;
          "sidebar.visibility" = "always-show";
          "browser.startup.page" = 1;
          "privacy.sanitize.sanitizeOnShutdown" = false;
          "privacy.resistFingerprinting" = false;
          "privacy.fingerprintingProtection" = true;
          "browser.search.suggest.enabled" = true;
          "browser.urlbar.suggest.searches" = true;
          "browser.tabs.closeWindowWithLastTab" = true;
          "general.autoScroll" = true;
          "media.ffmpeg.vaapi.enabled" = true;
          "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
          # DoH first, system resolver on failure: networks that throttle port
          # 53 stall every lookup otherwise. The tailnet stays on MagicDNS.
          "network.trr.mode" = 2;
          "network.trr.excluded-domains" = "ts.net";
          # LibreWolf's own default is false (its mozilla.cfg, under
          # [SECTION] WEBGL), so WebGPU is off unless something says otherwise.
          "dom.webgpu.enabled" = true;
          # The classic chrome's own User.js asks for this: a tab shows the old
          # tooltip instead of the thumbnail preview card.
          "browser.tabs.hoverPreview.enabled" = false;
          # DRM: Widevine is off and LibreWolf stops the plugin manager from
          # fetching it, so all three are needed for playback.
          "media.eme.enabled" = true;
          "media.gmp-widevinecdm.enabled" = true;
          "media.gmp-manager.updateEnabled" = true;
        }
        // lib.optionalAttrs (!nativeTabs) {
          # the browser's own tab list inside the sidebar
          "sidebar.verticalTabs" = false;
        };
      };

      # chrome/ is the one thing in the profile Nix states, because a look is
      # configuration and not browser state: the browser reads chrome/ and never
      # writes it. Three entries, and the shape is the point.
      #
      # The theme goes in whole as `theme/`, because its files speak to each
      # other in relative paths: userChrome.css imports `custom_*.css` beside
      # it, and those reach `images/` the same way. Firefox, however, reads
      # exactly one `userChrome.css` and one `userContent.css`, so those two are
      # the seam: they import the theme, and then say what this desktop wants on
      # top of it. A theme update replaces `theme/` and cannot overwrite a line
      # written here.
      home.file = {
        ".librewolf/default/chrome/theme".source = "${chromeTheme}/157";

        ".librewolf/default/chrome/userChrome.css".text = ''
          @import url("theme/userChrome.css");

          /* The compositor is the window manager. Hyprland closes, moves and
             resizes from its own binds, so the client-side buttons are three
             widgets of chrome with nothing behind them. This hides them; it does
             not take the drag region, which the strip keeps. */
          .titlebar-buttonbox-container,
          #titlebar .titlebar-button,
          .titlebar-button {
            display: none !important;
          }

          /* The app button is absolutely positioned over the start of the tab
             strip, and the theme only pads the strip to clear it on the paths
             where the Menu bar is enabled — with the menubar hidden the first
             tab slides under the word "Firefox". Pad the strip unconditionally,
             with the theme's own width, so the two cannot meet. The theme's own
             padded rules are more specific, so where they apply they win and
             this changes nothing. */
          #TabsToolbar {
            padding-inline-start: var(--appbutton_in_titlebar, 95px) !important;
          }

          /* The theme pulls the "List all tabs" button down into the toolbar
             with a 20px top margin (custom_bookmarks.css, which also swaps its
             icon for a bare dropdown arrow), so it reads as a stray button
             floating beside the tabs. What it lists is the tab strip itself, on
             a strip that no longer needs a dropdown for it. Zeroing the margin
             instead keeps the button and just puts it back in line. */
          #TabsToolbar #alltabs-button {
            display: none !important;
          }

          /* Room, not a different font. The theme draws its rows for an 11px
             system font; this desktop's is the 14px bitmap face, and a bitmap
             keeps its own pixel height whatever size is asked for, so the line
             box outgrew the row and the bottoms were cut. The font stays the
             desktop's, and only the two rows that were actually short get more:
             the bookmarks toolbar (with padding) and the urlbar/searchbar, whose
             inputs are sized by their content instead of the theme's 23px.

             Tabs are deliberately NOT in this list. The theme's 12px tab height
             is fine for the 14px face — rendered in a reproduction of this
             profile, the tab titles are whole at it — and raising it is worse
             than useless: a tab taller than the strip it sits in grows upward
             over the app button, because the strip's own height comes from the
             theme's other geometry. Leave the tab alone. Chrome only. */
          #PersonalToolbar {
            min-height: 32px !important;
            padding-block: 5px !important;
          }

          #urlbar,
          #searchbar {
            --url_custom_height: 30px !important;
            min-height: 30px !important;
          }

          #urlbar-input,
          #searchbar input {
            height: auto !important;
            min-height: 22px !important;
            line-height: 1.3 !important;
          }

          ${lib.optionalString (!nativeTabs) ''
            /* Tabs live in Sidebery: the browser's own tab strip is collapsed to
               nothing, and the page keeps the full width under the toolbars. The
               app button was pinned to the titlebar row the theme expects; with no
               strip there is no such row, so it goes back into the nav bar. */
            #TabsToolbar {
              visibility: collapse !important;
            }

            /* The browser's own tab list inside the sidebar is `#vertical-tabs`,
               built at runtime. `sidebar.verticalTabs = false` is the pref that
               turns it off; this is the same decision in CSS, so the list cannot
               appear beside Sidebery even if a pref never gets read. */
            #vertical-tabs {
              display: none !important;
            }
          ''}

          /* Native side tabs. The theme feeds one height into both strips
             (`--classic_squared_tabs_tab_height`, 12px), which is right for the
             horizontal strip and far too short for a vertical row carrying a
             title and a close button. Raise it only in the mode that needs it —
             the media query is false while the strip is horizontal, so nothing
             about the normal tabs changes. */
          @media (-moz-pref("sidebar.verticalTabs")) {
            :root {
              --classic_squared_tabs_tab_height: 26px !important;
            }

            #vertical-tabs .tabbrowser-tab,
            #vertical-tabs #tabs-newtab-button {
              box-sizing: border-box !important;
              width: 100% !important;
              margin: 0 !important;
              border-bottom: 1px solid #8f8c87 !important;
              background-clip: padding-box !important;
            }

            #vertical-tabs .tabbrowser-tab :is(.tab-background, .tab-content) {
              margin: 0 !important;
              border-radius: 0 !important;
              background-clip: padding-box !important;
            }

            /* A vertical row is one horizontal line: icon, label, close. The
               theme's horizontal art leaves the close button stacked above the
               icon and the label overlapping the row below, so the row is laid
               out explicitly here; `justify-content: center` is what centres the
               icon when the strip is compact and the label is not shown. */
            #vertical-tabs .tabbrowser-tab .tab-content {
              display: flex !important;
              flex-direction: row !important;
              align-items: center !important;
              justify-content: center !important;
              gap: 4px !important;
              overflow: hidden !important;
            }

            #vertical-tabs .tab-icon-image {
              order: 1 !important;
              margin: 0 !important;
              align-self: center !important;
            }

            #vertical-tabs .tab-label-container,
            #vertical-tabs .tab-secondary-label {
              order: 2 !important;
              min-width: 0 !important;
            }

            #vertical-tabs .tab-close-button {
              order: 3 !important;
              position: static !important;
              margin: 0 0 0 auto !important;
              align-self: center !important;
              inset: auto !important;
            }
          }

          /* The tab strip and the nav bar were sharing rows: the app button
             started at y≈28 while the tabs ran to y≈46, so the tabs painted over
             the toolbar's top edge. The strip gets a height of its own and the
             theme's negative pull on maximized windows goes with it. */
          #TabsToolbar {
            min-height: 30px !important;
            /* 3px up, as asked: the strip's own row sits a touch low against the
               window's top edge */
            margin-top: -3px !important;
            padding-block: 2px 0 !important;
          }

          /* Normal tabs: the app button belongs in the strip's left corner, on
             the window's top edge, which is where the theme puts it — and the
             strip pads itself by `--appbutton_in_titlebar` for exactly that.
             Only the side-tab mode has no strip to sit in, so only that mode
             sends it back into the nav bar. */
          @media (-moz-pref("sidebar.verticalTabs")) {
            #main-window:is([tabsintitlebar], [customtitlebar]) #PanelUI-button {
              position: static !important;
            }
          }

          #nav-bar {
            padding-inline-start: 0 !important;
          }

          /* The theme pulls the nav bar 7.5px up under the strip
             (custom_navBar.css, `margin-top: -7.5px`) so the selected tab
             merges into it — on this strip's taller row that sinks the tabs
             into the toolbar's buttons instead. The bar starts below the strip,
             and gets 4px more room above its fields. `#main-window` outranks
             the theme's `:root:not([lwtheme-image]) #nav-bar`. */
          #main-window #nav-bar {
            margin-top: 0 !important;
            padding-top: 8px !important;
            height: 36px !important;
          }

          /* The nav bar's fields take the space that is left rather than running
             past the toolbar buttons: both the urlbar and the search bar flex,
             each with its own margin, so whichever is in the bar fills it. */
          #urlbar-container,
          #search-container,
          #searchbar {
            flex: 1 1 auto !important;
            min-width: 8em !important;
            width: auto !important;
          }

          #urlbar,
          #searchbar {
            margin-inline: 4px !important;
          }

          /* in side-tab mode the app button is in the nav bar, so it should lead
             it rather than trail the toolbar buttons */
          @media (-moz-pref("sidebar.verticalTabs")) {
            #PanelUI-button {
              order: -1 !important;
              -moz-box-ordinal-group: 0 !important;
            }
          }

          /* The classic toolbox is a full-width block and the sidebar is a
             column beside the page; when the sidebar is pinned open the side tab
             strip can end up painted over the nav bar and the bookmarks bar.
             Two things keep it underneath: the toolbox paints above the browser
             column, and the sidebar column stays in normal flow rather than
             being positioned over the toolbox. */
          #navigator-toolbox {
            position: relative !important;
            z-index: 5 !important;
          }

          #browser {
            z-index: 1 !important;
          }

          /* the sidebar is always open now, so it stays in normal flow: the
             toolbox paints above it (z-index above) and it never overlaps */
          #sidebar-box,
          sidebar-main {
            position: relative !important;
            z-index: 1 !important;
          }

          /* The sidebar's panel fill stopped ~7px short of the window bottom — its
             own bottom radius and margin — and the launcher column beside it was
             white against the panel's grey, so it read as unpainted. */
          #sidebar-box,
          #sidebar {
            block-size: 100% !important;
            height: 100% !important;
            margin-block-end: 0 !important;
            border-radius: 0 !important;
          }


          /* The launcher's buttons pad themselves with
             `var(--sidebar-launcher-button-padding-inline, var(--space-medium))`,
             and that variable is *set* by the parent document rather than by the
             shadow sheet — which is why it can be narrowed from here when the
             property is set on an ancestor, unlike `--button-size-icon`, which the
             shadow root's own `:host` rule owns. */
          #sidebar-container {
            --sidebar-launcher-button-padding-inline: 0px;
          }

          /* The launcher's width is NOT CSS: it is profile state, recorded in
             `sidebar.backupState` as launcherWidth/expandedLauncherWidth, and at
             286px it turned the column into a wide empty panel with four icons
             lined up across the top. Neither `sidebar-main` (an HTML-namespaced
             custom element) nor `*|sidebar-main` reaches it from here — measured,
             not assumed. It is corrected in the profile (44px), which is where it
             belongs. */

          /* More room around the sidebar panel: the panel sits flush against the
             page and the window, so it reads as part of the toolbox. A margin on
             the box separates it without touching what Sidebery draws inside. */
          #sidebar-box {
            margin-inline-end: 6px !important;
            margin-block: 4px 6px !important;
          }

          /* The sidebar's own close button sits inside the header and, with the
             theme's 16px button box, ends up inset in a grey slab instead of on
             the panel's top-right corner. Put it there and give it a hit area the
             size of a button. */
          #sidebar-header {
            align-items: center !important;
            padding-inline-end: 0 !important;
          }

          #sidebar-close {
            margin: 0 !important;
            align-self: flex-start !important;
            width: 24px !important;
            min-width: 24px !important;
            height: 24px !important;
            max-height: 24px !important;
            -moz-box-align: center !important;
            -moz-box-pack: center !important;
          }

          #sidebar-close > .toolbarbutton-icon {
            width: 12px !important;
            height: 12px !important;
          }

          #sidebar-search-container {
            padding-inline: 10px !important;
          }

          #sidebar-search-box {
            margin-inline: 0 !important;
            width: 100% !important;
          }

          /* Urlbar results: the theme's classic two lines — favicon and title,
             then the url under the title. It stacks `.urlbarView-row-inner` as
             a column, which was right while the favicon sat inside the title's
             wrapper; in 157 the favicon is the row's own child, so the column
             gave it a line to itself. The row goes back to favicon | body, and
             only the body's title and url stack. */
          .urlbarView-row-inner {
            flex-direction: row !important;
          }

          .urlbarView-row-body {
            flex: 1 1 auto !important;
            min-width: 0 !important;
          }

          .urlbarView-row-body-top {
            flex-direction: column !important;
            align-items: flex-start !important;
          }

          .urlbarView-url {
            margin-inline-start: 0 !important;
          }

          /* Menus: the popup's fill and its items' insets, stated here so the
             background covers its items with the same margin top and bottom. */
          menupopup {
            padding: 3px !important;
          }

          menupopup > menuitem,
          menupopup > menu {
            padding-block: 3px !important;
            padding-inline: 4px !important;
            margin: 0 !important;
          }

          /* Would rather see no app button at all? Uncomment these two lines and
             the padding above can go with them.
          #PanelUI-button { display: none !important; }
          */
        '';

        # Imports from inside theme/ for the same reason: the about: and error
        # pages reference `images/`, which resolves beside the file that names it.
        ".librewolf/default/chrome/userContent.css".text = ''
          @import url("theme/userContent.css");
        '';
      };

      # The entry above is the package's; this one is the same browser declared
      # by this module so its Exec goes through `launcher`. It keeps the packaged
      # entry's name, icon, MIME list, window class and actions. The launcher
      # clears LD_LIBRARY_PATH, LD_PRELOAD and LD_AUDIT and does the profile-lock
      # cleanup. `xdg.desktopEntries` installs it as a
      # hiPrio package, so in the profile's share/applications it replaces the
      # packaged `librewolf.desktop` of the same name — which is the file
      # xdg-open reads on the way to every handoff.
      xdg.desktopEntries.librewolf = {
        name = "LibreWolf";
        genericName = "Web Browser";
        comment = "LibreWolf, a privacy-focused browser";
        categories = [
          "Network"
          "WebBrowser"
        ];
        mimeType = [
          "text/html"
          "text/xml"
          "application/xhtml+xml"
          "application/vnd.mozilla.xul+xml"
          "application/pdf"
          "x-scheme-handler/http"
          "x-scheme-handler/https"
        ];
        exec = "${launcher}/bin/librewolf-launch --name librewolf %U";
        icon = "librewolf";
        startupNotify = true;
        settings.StartupWMClass = "librewolf";
        actions = {
          new-private-window = {
            name = "New Private Window";
            exec = "${launcher}/bin/librewolf-launch --private-window %U";
          };
          new-window = {
            name = "New Window";
            exec = "${launcher}/bin/librewolf-launch --new-window %U";
          };
          profile-manager-window = {
            name = "Profile Manager";
            exec = "${launcher}/bin/librewolf-launch --ProfileManager";
          };
        };
      };

      # One seed, only when the browser has nothing there yet: profiles.ini, so
      # the profile is called `default` instead of a fresh random name. A copy,
      # not a link, so the browser owns it — the profile manager and
      # `--createprofile` have to be able to write it. Ordered after
      # linkGeneration, because that is the step that drops the symlinks this
      # generation no longer manages: seeding before it would see the old link,
      # skip, and lose the file. It carries no StoreID: that is the browser's to
      # write, and a hardcoded one would disagree with the Profile Groups
      # database on a machine that has its own.
      home.activation.librewolfSeedProfile = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        if [ ! -e "$HOME/.librewolf/profiles.ini" ]; then
          run ${pkgs.coreutils}/bin/install -m644 ${./profiles.ini} "$HOME/.librewolf/profiles.ini"
        fi
      '';

      # mimeapps.list stays app-writable (the Claude app registers claude:// in
      # it), so the default is re-asserted on each switch instead of owned.
      # Every web document type, not just http/https/html: xhtml and the
      # x-extension-* aliases were still pointing at zen.desktop, so a saved
      # .xhtml or .shtml file opened in another browser from the file manager.
      # `application/pdf` is here for the same reason and drifts the same way:
      # nothing declares it, so a hand-set "always open with" outlives every
      # rebuild. The browser is the only PDF handler installed.
      home.activation.librewolfDefaultBrowser = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${pkgs.xdg-utils}/bin/xdg-mime default librewolf.desktop \
          x-scheme-handler/http \
          x-scheme-handler/https \
          x-scheme-handler/ftp \
          x-scheme-handler/chrome \
          text/html \
          application/pdf \
          application/xhtml+xml \
          application/x-extension-htm \
          application/x-extension-html \
          application/x-extension-shtml \
          application/x-extension-xhtml \
          application/x-extension-xht
      '';
    };
}
