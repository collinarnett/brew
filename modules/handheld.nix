{ ... }:
let
  handheldOptions =
    { lib, ... }:
    {
      options.brew.handheld = {
        enable = lib.mkEnableOption "handheld profile";
        output = lib.mkOption {
          type = lib.types.str;
          default = "DSI-1";
          description = "Name of the built-in panel";
        };
        touchScale = lib.mkOption {
          type = lib.types.float;
          default = 2.0;
          description = ''
            Output scale with no keyboard attached. 2.0 turns a 720x1440
            panel into 360x720 logical pixels, which is the size touch
            targets need.
          '';
        };
        keyboardScale = lib.mkOption {
          type = lib.types.float;
          default = 1.5;
          description = "Output scale while the keyboard case is attached";
        };
        keyboardTransform = lib.mkOption {
          type = lib.types.str;
          default = "270";
          description = ''
            Output transform while the keyboard case is attached. The case
            holds the phone landscape.
          '';
        };
        keyboardDeviceName = lib.mkOption {
          type = lib.types.str;
          default = "PinePhone Keyboard";
          description = "Input device name the keyboard case registers as";
        };
        batteryName = lib.mkOption {
          type = lib.types.str;
          default = "axp20x-battery";
          description = ''
            Name of the battery under /sys/class/power_supply. The battery
            monitor needs this because it reads the class directly rather
            than going through a bus.
          '';
        };
        usbNetworkAddress = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = "172.16.42.1/24";
          description = ''
            Address in CIDR form for the USB network gadget, or null to
            expose no network over the USB port. The default is the address
            postmarketOS uses for the same purpose, so a host that has ever
            been plugged into a Linux phone already knows the subnet.
          '';
        };
      };
    };

  # One set of levels for both the daemon that warns about the battery and the
  # policy that acts on it, so a warning can never arrive after the shutdown it
  # was supposed to pre-empt.
  #
  # They sit high because the PMIC raises its own battery-low interrupt around
  # 10-15% and cuts power itself shortly after, so an action threshold under
  # that never gets to run. The capacity they act on is the PMIC's own
  # fuel-gauge register, which the kernel passes through unmodelled and which
  # only re-learns over a full charge cycle. The values come from postmarketOS,
  # which carries this same policy for this same board.
  batteryLevels = {
    low = 20;
    critical = 17;
    action = 15;
  };

  # The programs below are built outside both module halves because each half
  # needs to name the same binary: the system half points swayidle's blank and
  # wake commands at the screen control, while the home-manager half installs
  # it and binds the power button to it.
  handheldPrograms =
    {
      lib,
      pkgs,
      cfg,
      # Named by the gesture daemon rather than here, because it is the
      # daemon that decides what it reads at start.
      rotationFile,
    }:
    rec {
      # wvkbd is a resident, hidden layer-shell surface raised by signal.
      osk = pkgs.writeShellApplication {
        name = "handheld-osk";
        runtimeInputs = with pkgs; [ procps ];
        text = ''
          case "''${1:-toggle}" in
            show)   pkill -SIGUSR2 -x wvkbd-mobintl ;;
            hide)   pkill -SIGUSR1 -x wvkbd-mobintl ;;
            toggle) pkill -SIGRTMIN -x wvkbd-mobintl ;;
            *) echo "usage: handheld-osk [show|hide|toggle]" >&2; exit 2 ;;
          esac
        '';
      };

      # Everything that has to move together when the panel lights up or goes
      # dark. Without a manual control the panel can only be blanked by
      # waiting out the idle timer, and once blanked only by touching a screen
      # that cannot be seen.
      screen = pkgs.writeShellApplication {
        name = "handheld-screen";
        runtimeInputs = with pkgs; [
          sway
          jq
          systemd
          coreutils
        ];
        text = ''
          out=${lib.escapeShellArg cfg.output}
          runtime="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

          powered() {
            [ "$(swaymsg -t get_outputs \
                   | jq -r --arg o "$out" \
                       '.[] | select(.name == $o) | .power')" = true ]
          }

          panel_on() {
            # wlroots resets the gamma LUT whenever an output is enabled and
            # falls back to the legacy gamma ioctl on any CRTC that exposes no
            # GAMMA_LUT property, which fails and aborts the whole atomic
            # commit. sun4i exposes no such property, so the first power-on
            # after a blank leaves the panel dark while sway reports success.
            swaymsg output "$out" power on
            swaymsg output "$out" power on
          }

          # Touch belongs to the panel: a dark screen that still reports
          # touches is a phone that wakes itself in a pocket and lands those
          # touches on whatever the lock screen is showing. lisgd reads the
          # evdev node directly, so sway disabling the device does nothing to
          # stop a pocket swipe from being acted on; the daemon has to stop.
          # Gestures are a touch-mode affair in any case, because the keyboard
          # case drives workspaces from its own keys.
          inputs_on() {
            swaymsg input type:touch events enabled
            if [ "$(cat "$runtime/handheld-mode" 2>/dev/null)" = keyboard ]; then
              systemctl --user stop lisgd.service
            else
              # A gesture daemon that will not start must not be able to stop
              # the panel and the touchscreen coming back.
              systemctl --user restart lisgd.service || true
            fi
          }

          inputs_off() {
            systemctl --user stop lisgd.service
            swaymsg input type:touch events disabled
          }

          case "''${1:-toggle}" in
            on)  panel_on; inputs_on ;;
            off) inputs_off; swaymsg output "$out" power off ;;
            toggle)
              if powered; then
                inputs_off
                swaymsg output "$out" power off
              else
                panel_on
                inputs_on
              fi
              ;;
            # Re-apply input state for the panel and mode as they stand, for
            # callers that changed the mode rather than the panel.
            sync)
              if powered; then inputs_on; else inputs_off; fi
              ;;
            status) if powered; then echo on; else echo off; fi ;;
            *) echo "usage: handheld-screen [on|off|toggle|sync|status]" >&2; exit 2 ;;
          esac
        '';
      };

      # The panel has no brightness keys of its own and a slider is a poor
      # target for a finger, so brightness steps through a ladder on tap. The
      # bottom step is deliberately not zero: a panel at zero shows nothing to
      # aim the next tap at.
      brightness = pkgs.writeShellApplication {
        name = "handheld-brightness";
        runtimeInputs = with pkgs; [
          brightnessctl
          coreutils
        ];
        text = ''
          steps="5 25 50 75 100"

          # name,class,current,percent,max
          current=$(brightnessctl --machine-readable | cut -d, -f4 | tr -d '%')

          next=""
          for step in $steps; do
            # The margin absorbs the rounding between a percentage asked for
            # and the raw value the panel ends up reporting back.
            if [ "$step" -gt "$((current + 2))" ]; then
              next="$step"
              break
            fi
          done
          [ -n "$next" ] || next=''${steps%% *}

          brightnessctl --quiet set "$next%"
        '';
      };

      # Touch mode and keyboard mode differ in scale, rotation, whether
      # gestures run, and whether the on-screen keyboard is reachable.
      # Attaching the case is an I2C event the kernel only probes at boot,
      # so detection is best-effort and the explicit toggle is the path
      # that always works.
      mode = pkgs.writeShellApplication {
        name = "handheld-mode";
        runtimeInputs = with pkgs; [
          sway
          gnugrep
          coreutils
        ];
        text = ''
          out=${lib.escapeShellArg cfg.output}
          runtime="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
          state="$runtime/handheld-mode"
          attached="$runtime/handheld-keyboard"

          keyboard_attached() {
            grep -q ${lib.escapeShellArg ''Name="${cfg.keyboardDeviceName}"''} \
              /proc/bus/input/devices 2>/dev/null
          }

          apply_touch() {
            swaymsg output "$out" scale ${toString cfg.touchScale}
            swaymsg output "$out" transform normal
            # The gesture daemon reasons in screen space and reads raw evdev,
            # so it never learns the output transform and has to be told.
            echo 0 > "$runtime/${rotationFile}"
            echo touch > "$state"
            ${lib.getExe screen} sync
          }

          apply_keyboard() {
            swaymsg output "$out" scale ${toString cfg.keyboardScale}
            swaymsg output "$out" transform ${lib.escapeShellArg cfg.keyboardTransform}
            ${lib.getExe osk} hide || true
            echo keyboard > "$state"
            ${lib.getExe screen} sync
          }

          case "''${1:-detect}" in
            touch)    apply_touch ;;
            keyboard) apply_keyboard ;;
            toggle)
              if [ "$(cat "$state" 2>/dev/null)" = keyboard ]; then
                apply_touch
              else
                apply_keyboard
              fi
              ;;
            # Driven by every event on sway's input stream, which carries far
            # more than an attach: without comparing against the last answer
            # this re-applies the scale and transform, and restarts the
            # gesture daemon, several times a minute.
            detect)
              if keyboard_attached; then now=yes; else now=no; fi
              if [ "$now" != "$(cat "$attached" 2>/dev/null)" ]; then
                echo "$now" > "$attached"
                if [ "$now" = yes ]; then apply_keyboard; else apply_touch; fi
              fi
              ;;
            status) cat "$state" 2>/dev/null || echo unknown ;;
            *) echo "usage: handheld-mode [touch|keyboard|toggle|detect|status]" >&2; exit 2 ;;
          esac
        '';
      };

      # Suspend here is deep sleep: the CPU stops, the Wi-Fi radio goes with
      # it, and anything in flight is cut off. Nothing on the system tells the
      # compositor that. ModemManager takes only a five-second delay lock to
      # quiesce devices and keys nothing off call state, callaudiod has no
      # inhibitor code at all, and a GTK application's inhibit request travels
      # through the Inhibit portal, which has no implementation here and so
      # silently succeeds while doing nothing.
      #
      # Applications that hold a Wayland idle inhibitor, which is most things
      # playing video, already stop the compositor reaching this timeout at
      # all. What is left is what the compositor genuinely cannot see, and the
      # conditions follow sxmo_hook_block_suspend.sh from sxmo-utils, which is
      # the same job on the same hardware.
      suspend = pkgs.writeShellApplication {
        name = "handheld-suspend";
        runtimeInputs = with pkgs; [
          systemd
          playerctl
          modemmanager
          iproute2
          gnugrep
          upower
          coreutils
        ];
        text = ''
          busy() {
            # Deliberate override, for working on the phone without it
            # dropping off the network mid-task.
            [ -e "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/nosuspend" ] && return 0
            # On external power there is nothing to save and a great deal to
            # lose: deep sleep takes the radio down, so a phone that suspends
            # on the charger cannot be reached again until someone picks it
            # up and presses a button. The line-power supply is asked rather
            # than the battery because this gauge reports "discharging" while
            # topped off and running from the cell.
            for supply in $(upower -e | grep line_power || true); do
              upower -i "$supply" | grep -qE 'online: +yes' && return 0
            done
            # A voice call in any state other than terminated.
            mmcli -m any --voice-list-calls 2>/dev/null \
              | grep -qE '/Call/[0-9]+' && return 0
            # Audio actually playing, not merely paused. -a covers every
            # player, not just whichever one playerctl picks first.
            playerctl -a status 2>/dev/null | grep -q Playing && return 0
            # Someone is on the phone over the network. The established
            # socket is the signal, because a login shell is absent for
            # one-shot ssh commands.
            ss -Htn state established '( sport = :22 )' 2>/dev/null \
              | grep -q . && return 0
            return 1
          }

          busy && exit 0
          systemctl suspend
        '';
      };
    };
in
{
  flake.modules.nixos.handheld =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.handheld;
      programs = handheldPrograms {
        inherit lib pkgs cfg;
        inherit (config.brew.lisgd) rotationFile;
      };
    in
    {
      imports = [ handheldOptions ];
      config = lib.mkIf cfg.enable {
        brew = {
          sway.enable = true;
          waybar.enable = true;
          pipewire.enable = true;
          xdg-portal.enable = true;
          # The NixOS half carries the udev rule naming the touchscreen.
          lisgd.enable = true;

          # There is no Super key on a phone, and the keyboard case puts Alt
          # where a thumb can reach it.
          sway.modifier = "Mod1";
          sway.outputs.${cfg.output} = {
            scale = toString cfg.touchScale;
          };

          # A phone is idle far more of the time than a laptop, and the
          # panel is the single largest draw: blanking it is worth about
          # 150 mA here, more than twice what the governor saves. Suspend is
          # worth an order of magnitude more again.
          #
          # Suspend is deep sleep on this hardware, which takes the Wi-Fi
          # radio down with it, so on battery the delay before it is also
          # how long the phone stays reachable after the last touch. Fifteen
          # minutes still spends most of an idle day asleep. The suspend
          # command refuses outright while the charger is attached, so a
          # phone left on a desk stays on the network.
          #
          # Blanking follows the lock closely enough that a wake always finds
          # the lock screen rather than whatever was last on screen, with
          # just enough margin for the locker to map its surface.
          swayidle = {
            enable = true;
            lockCommand = "${lib.getExe pkgs.gtklock} -d";
            lockTimeout = 300;
            screenOffTimeout = 305;
            screenOffCommand = "${lib.getExe programs.screen} off";
            screenOnCommand = "${lib.getExe programs.screen} on";
            suspendTimeout = 900;
            suspendCommand = lib.getExe programs.suspend;
          };

          waybar.settings = {
            mainBar = {
              layer = "top";
              position = "top";
              height = 28;
              modules-left = [ "sway/workspaces" ];
              modules-center = [ "clock" ];
              modules-right = [
                "backlight"
                "custom/keyboard"
                "battery"
              ];
              "sway/workspaces".format = "{name}";
              clock.format = "{:%H:%M}";
              battery = {
                format = "{capacity}%";
                # The same two levels the notification daemon uses, so the
                # bar changes colour as the warning arrives rather than at
                # some earlier number of its own.
                states = {
                  warning = batteryLevels.low;
                  critical = batteryLevels.critical;
                };
              };
              # U+2600 and U+2328 are plain Unicode, covered by DejaVu Sans
              # Mono, rather than Private Use Area glyphs that need an icon
              # font present.
              backlight = {
                format = "☀ {percent}%";
                on-click = lib.getExe programs.brightness;
                tooltip = false;
              };
              # Tapping this is the discoverable way to the keyboard; the
              # bottom-edge swipe is the fast one.
              "custom/keyboard" = {
                format = "⌨";
                on-click = "${lib.getExe programs.osk} toggle";
                tooltip = false;
              };
            };
          };
        };

        # gtklock replaces swaylock here because it can load a virtual
        # keyboard onto the lock surface. swaylock has no on-screen input of
        # any kind, so with no keyboard case attached it locks the phone
        # permanently. The upstream module also wires up PAM, without which
        # no password would be accepted at all.
        programs.gtklock = {
          enable = true;
          modules = with pkgs; [
            gtklock-virtkb-module
            gtklock-powerbar-module
          ];
          config.main = {
            time-format = "%H:%M";
            idle-hide = true;
            idle-timeout = 15;
            start-hidden = true;
          };

          # The lock surface must commit exactly the size the compositor
          # configured, and GTK lays this window out at its natural width.
          # Left at GTK's defaults that is about 520px against the 360
          # logical pixels this panel offers at scale 2, so the commit is
          # oversized, sway raises a protocol error, and the dead locker
          # leaves the session abandoned behind a red screen with no way
          # back in. These sizes keep the clock and the full keyboard
          # inside 360px.
          #
          # The keyboard rules carry an extra `window` so they outrank the
          # `#kbgrid button { font-size: 200% }` the virtual keyboard module
          # installs on itself: that size is what pushes a twelve-column
          # layout past the width of the panel and clips the outermost key in
          # every row.
          style = ''
            window, box, grid { margin: 0px; padding: 0px; }
            label { font-size: 12px; }
            entry { min-width: 100px; padding: 2px; }
            button {
              min-width: 20px;
              min-height: 36px;
              padding: 0px;
              margin: 0px;
              font-size: 12px;
            }
            window #kbgrid button {
              font-size: 11px;
              min-width: 0px;
              min-height: 34px;
              padding: 0px;
              margin: 0px;
            }
            window #kbgrid button label { padding: 0px; }
          '';
        };

        # Vibration and the indicator LEDs are behind a D-Bus service so that
        # an application asks for "a new message happened" and the device
        # decides what that feels like. The module ships the udev rules that
        # let the feedbackd group drive the vibrator and the LEDs, and
        # feedbackd-device-themes carries the PinePhone's own effect
        # definitions, which exist because its vibration motor is a bare GPIO
        # with no magnitude control.
        programs.feedbackd.enable = true;

        # lisgd reads touches straight from the evdev node, which udev
        # leaves owned by root:input at 0660 and does not tag for uaccess,
        # so logind grants the seat user no ACL on it.
        users.users.${config.brew.user}.extraGroups = [
          "input"
          "feedbackd"
        ];

        # On a phone the power button is the screen control, and logind
        # would otherwise take it as a shutdown request the moment it is
        # pressed. Handing the press to the compositor and keeping the hold
        # for logind is what makes a tap blank and wake the panel while a
        # long hold still shuts the phone down cleanly, which is otherwise
        # only reachable over the network.
        services.logind.settings.Login = {
          HandlePowerKey = "ignore";
          HandlePowerKeyLongPress = "poweroff";
        };

        # tuigreet cannot be driven without a keyboard, so the phone logs
        # straight in and relies on gtklock for access control.
        #
        # greetd gives the session no journal connection of its own, so
        # anything sway writes about outputs, inputs or a locker that died
        # is discarded. systemd-cat gives those lines somewhere to land,
        # reachable with `journalctl -t sway`.
        services.greetd =
          let
            session = {
              command = "${lib.getExe' pkgs.systemd "systemd-cat"} -t sway sway";
              user = config.brew.user;
            };
          in
          {
            enable = true;
            settings = {
              initial_session = session;
              default_session = session;
            };
          };

        # Measured on this hardware: 477 mA on performance against 404 mA on
        # ondemand with the panel already dark. The Mobile NixOS kernel is
        # built with CONFIG_CPU_FREQ_DEFAULT_GOV_PERFORMANCE, so without
        # this every core sits at its top frequency whenever the phone is
        # awake.
        powerManagement.cpuFreqGovernor = lib.mkDefault "ondemand";

        # Nothing otherwise acts on a flat battery, so the phone runs until
        # the hardware cuts power with the filesystem still mounted.
        services.upower = {
          enable = true;
          usePercentageForPolicy = true;
          percentageLow = batteryLevels.low;
          percentageCritical = batteryLevels.critical;
          percentageAction = batteryLevels.action;
          criticalPowerAction = "PowerOff";
        };

        # upower ships as a dbus-activated unit with no install section, so
        # it only runs once something asks it a question. A desktop
        # environment would; a bare compositor never does, leaving the
        # policy above to sit unused while the battery runs out.
        systemd.services.upower.wantedBy = [ "multi-user.target" ];

        # Lets anything asking logind what it is running on get the right
        # answer, which is how UIs decide to offer a phone layout.
        environment.etc."machine-info".text = ''
          CHASSIS="handset"
        '';

        # Without this, ModemManager re-enumerates the modem on every resume
        # and an incoming call takes about seven seconds to be signalled,
        # which is long enough to miss short calls entirely with no
        # missed-call record. postmarketOS and Mobian both ship it; NixOS
        # does not.
        systemd.services.ModemManager.serviceConfig.ExecStart = [
          ""
          "${lib.getExe' pkgs.modemmanager "ModemManager"} --test-quick-suspend-resume"
        ];

        # The unit arrives through systemd.packages, which ignores its install
        # section, and nixpkgs adds only an alias and a PATH, so the daemon
        # runs solely because something asked for it on the bus. NetworkManager
        # does that once at startup, which means any later stop keeps: a deploy
        # that restarts the daemon leaves the phone unable to receive a call
        # until the next boot, and the suspend gate's check for an active call
        # answers "no call" because there is nothing to ask.
        systemd.services.ModemManager.wantedBy = [ "multi-user.target" ];

        # A USB cable is the one way onto this machine that needs no radio, no
        # mesh and no address lease: the gadget is a network device the host
        # brings up itself, so it survives a broken Wi-Fi config, a suspend
        # that dropped the link, and a compositor that will not start. On the
        # host side:
        #
        #   ip addr add 172.16.42.2/24 dev <interface>
        #   ip link set <interface> up
        #   ssh 172.16.42.1
        #
        # NCM rather than RNDIS because every current Linux and macOS host
        # drives it without a vendor driver. Mobile NixOS builds this same
        # gadget in stage-1 for the boot shell and leaves the empty gadget
        # behind, so the directory is adopted rather than created.
        systemd.services.usb-gadget-network = lib.mkIf (cfg.usbNetworkAddress != null) {
          description = "USB network gadget";
          requires = [ "sys-kernel-config.mount" ];
          after = [ "sys-kernel-config.mount" ];
          wantedBy = [ "multi-user.target" ];
          path = with pkgs; [
            coreutils
            iproute2
          ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            set -euo pipefail

            gadget=/sys/kernel/config/usb_gadget/g1
            mkdir -p "$gadget/strings/0x409" "$gadget/configs/c.1/strings/0x409"

            # The kernel rejects composition changes on a gadget that is bound
            # to a controller, so release it first. An empty write is the
            # documented way to unbind, and it reports ENODEV when there was
            # nothing bound, which is the ordinary case on a fresh boot.
            echo "" > "$gadget/UDC" || true

            # Linux Foundation's vendor ID with its multifunction composite
            # gadget product ID, which is what the gadget framework's own
            # examples use and what hosts recognise as a generic device.
            echo 0x1d6b > "$gadget/idVendor"
            echo 0x0104 > "$gadget/idProduct"
            echo NixOS > "$gadget/strings/0x409/manufacturer"
            echo ${lib.escapeShellArg config.networking.hostName} > "$gadget/strings/0x409/product"
            echo "USB network" > "$gadget/configs/c.1/strings/0x409/configuration"

            mkdir -p "$gadget/functions/ncm.usb0"
            ln -sfn "$gadget/functions/ncm.usb0" "$gadget/configs/c.1/ncm.usb0"

            # One controller on this hardware. Naming it rather than guessing
            # means a kernel that enumerated none fails here instead of
            # leaving an unbound gadget that looks configured.
            udc=$(ls /sys/class/udc | head -n1)
            echo "$udc" > "$gadget/UDC"

            # Binding the controller is what runs the function's bind, and
            # that is where the ether functions register their netdev. The
            # write above returns once that has happened, so the interface is
            # already here and a missing one is a failure, not a race.
            ip address replace ${cfg.usbNetworkAddress} dev usb0
            ip link set usb0 up
          '';
        };

        home-manager.sharedModules = [
          {
            brew.handheld = {
              enable = true;
              inherit (cfg)
                output
                touchScale
                keyboardScale
                keyboardTransform
                keyboardDeviceName
                batteryName
                ;
            };
          }
        ];
      };
    };

  flake.modules.homeManager.handheld =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.handheld;
      programs = handheldPrograms {
        inherit lib pkgs cfg;
        inherit (config.brew.lisgd) rotationFile;
      };
      inherit (programs)
        osk
        screen
        brightness
        mode
        ;
      fbcli = lib.getExe' pkgs.feedbackd "fbcli";
      swaymsg = lib.getExe' pkgs.sway "swaymsg";
      wpctl = lib.getExe' pkgs.wireplumber "wpctl";
      makoctl = lib.getExe' pkgs.mako "makoctl";
      brightnessctl = lib.getExe pkgs.brightnessctl;

      # lisgd runs a gesture's command with system(), so it is blocked for as
      # long as the command takes and cannot see the next touch. Detaching the
      # command returns the daemon to its event loop immediately.
      detach = command: "${lib.getExe' pkgs.util-linux "setsid"} -f ${command}";
    in
    {
      imports = [ handheldOptions ];
      config = lib.mkIf cfg.enable {
        brew = {
          foot.enable = true;
          wvkbd.enable = true;
          mako.enable = true;
          # Edge swipes follow sxmo's, so muscle memory built on any other
          # PinePhone carries over, and so that every control a phone needs
          # has a one-handed path that does not depend on reading the screen:
          # the keyboard off the bottom edge, workspaces off the sides,
          # brightness along the top, volume along the left. The P flag makes
          # the last two fire repeatedly as the finger keeps moving, which is
          # what turns a swipe into a slider.
          #
          # Only the first matching gesture runs, so the edge-bound entries
          # come before the ones that match anywhere.
          lisgd.gestures = [
            "1,DU,B,*,${detach "${lib.getExe osk} show"}"
            "1,UD,B,*,${detach "${lib.getExe osk} hide"}"
            "1,LR,L,*,${detach "${swaymsg} workspace next"}"
            "1,RL,R,*,${detach "${swaymsg} workspace prev"}"
            "1,LR,T,*,P,${detach "${brightnessctl} --quiet set 5%+"}"
            "1,RL,T,*,P,${detach "${brightnessctl} --quiet --min-value set 5%-"}"
            "1,DU,L,*,P,${detach "${wpctl} set-volume @DEFAULT_AUDIO_SINK@ 5%+ -l 1.0"}"
            "1,UD,L,*,P,${detach "${wpctl} set-volume @DEFAULT_AUDIO_SINK@ 5%-"}"
            "1,DU,T,*,${detach "${makoctl} dismiss --all"}"
            # Two fingers anywhere, to avoid stealing single-finger
            # strokes from whatever is on screen.
            "2,DU,*,*,${detach "${lib.getExe mode} toggle"}"
          ];

          # A notification that only appears on a screen that is usually dark
          # and in a pocket is no notification at all, so each one also asks
          # feedbackd for the vibration pattern this device defines for a new
          # message. A tap dismisses, which is mako's own default for touch.
          #
          # The geometry is sized to the 360 logical pixels the panel offers
          # at scale 2: the width plus both margins has to fit inside that or
          # the text is clipped, and the top margin clears the bar.
          mako.extraSettings = {
            width = 320;
            margin = 5;
            outer-margin = "32,10";
            anchor = "top-center";
            font = "monospace 11";
            on-notify = "exec ${fbcli} --event message-new-instant";
          };
        };

        home.packages = [
          osk
          screen
          brightness
          mode
          # swayidle reaches this one by store path, but a phone that will not
          # sleep is diagnosed by running the gate by hand and seeing which
          # condition answers yes.
          programs.suspend
          # notify-send is how anything scripted reaches the notification
          # daemon, and the only way to see whether it is listening.
          pkgs.libnotify
        ];

        # fuzzel has handled touch since 1.13, so the launcher is reachable
        # without the keyboard case. What it does not do by default is size
        # itself for a finger: rows follow font metrics, which gives targets
        # around half the width of a fingertip, and the 40px of horizontal
        # padding it reserves is a fifth of this screen.
        programs.fuzzel = {
          enable = true;
          settings = {
            main = {
              font = "monospace:size=11";
              line-height = "34px";
              lines = 10;
              width = 32;
              horizontal-pad = 12;
              vertical-pad = 12;
              inner-pad = 8;
              terminal = lib.getExe' pkgs.foot "footclient";
            };
            colors = {
              background = "282a36ff";
              text = "f8f8f2ff";
              match = "ff79c6ff";
              selection = "6272a4ff";
              selection-text = "f8f8f2ff";
              selection-match = "ff79c6ff";
              border = "6272a4ff";
            };
            border = {
              width = 1;
              radius = 0;
            };
          };
        };

        # Nothing on a bare compositor tells anyone the battery is nearly
        # flat, so without this the first sign of it is a phone that has
        # already shut itself down. The notification carries the haptics for
        # free, because every notification mako shows asks feedbackd for the
        # new-message effect.
        #
        # -n names the battery because batsignal reads the power-supply class
        # directly and otherwise looks for BAT0. The interval is an upper
        # bound: it checks less often the fuller the battery is.
        services.batsignal = {
          enable = true;
          extraArgs = [
            "-n"
            cfg.batteryName
            "-w"
            (toString batteryLevels.low)
            "-c"
            (toString batteryLevels.critical)
            # UPower powers the phone off before this could ever be reached.
            "-d"
            "0"
            "-m"
            "120"
            "-e"
          ];
        };

        wayland.windowManager.sway = {
          config = {
            # The foot server is already running as part of the session, and
            # a client against it opens a window without paying for a fresh
            # process and its font loading, which is most of the delay when
            # opening a terminal on this hardware.
            terminal = lib.getExe' pkgs.foot "footclient";
            menu = lib.getExe config.programs.fuzzel.package;
          };
          extraConfig = ''
            # A 360x720 logical screen fits one window; stacking keeps the
            # others reachable by their titles rather than by slicing the
            # screen into unusable slivers.
            workspace_layout stacking

            # Touch events carry panel coordinates, which stop matching
            # what is drawn as soon as the output is rotated for the
            # keyboard case. Binding the device to the output makes sway
            # apply the same transform to both.
            input type:touch map_to_output ${cfg.output}

            input "${cfg.keyboardDeviceName}" {
              xkb_options ctrl:nocaps
            }

            # The power button is the only control that still works with
            # the panel dark, so it has to be the one that wakes it.
            # --no-repeat keeps a hold from arriving as a stream of presses
            # that toggle the panel as fast as the key repeats, which also
            # leaves the hold free to reach logind as a shutdown.
            bindsym --locked --no-repeat XF86PowerOff exec ${lib.getExe screen} toggle

            bindsym --locked $mod+k exec ${lib.getExe osk} toggle
            bindsym --locked $mod+m exec ${lib.getExe mode} toggle
          '';
        };

        # The case is an I2C client probed at boot, so an attach may produce
        # no event at all. Watching sway's input stream catches it when the
        # driver is reloaded, and the one-shot at session start covers the
        # common case of booting with the case already on.
        systemd.user.services.handheld-mode = {
          Unit = {
            Description = "Follow keyboard-case attachment";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            ExecStartPre = "${lib.getExe mode} detect";
            ExecStart = toString (
              pkgs.writeShellScript "handheld-mode-watch" ''
                ${lib.getExe' pkgs.sway "swaymsg"} -t subscribe -m '["input"]' \
                  | while read -r _; do ${lib.getExe mode} detect; done
              ''
            );
            Restart = "on-failure";
            RestartSec = 2;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };
      };
    };
}
