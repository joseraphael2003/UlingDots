-- Session autostart for Hyprland 0.57 (Lua), hooked on hyprland.start.
-- Everything is launched through uwsm so processes live in the Hyprland session.

local function start(cmd)
    hl.exec_cmd("uwsm app -- " .. cmd)
end

-- Start in an uwsm scope only when every program the command needs is installed.
local function start_if_present(programs, cmd)
    local checks = {}
    for _, program in ipairs(programs) do
        checks[#checks + 1] = "command -v " .. program .. " >/dev/null 2>&1"
    end
    hl.exec_cmd(table.concat(checks, " && ") .. " && uwsm app -- " .. cmd)
end

hl.on("hyprland.start", function()
    -- KWallet: the login manager's pam_kwallet5 holds the login password on
    -- $PAM_KWALLET5_LOGIN; this hands it to kwalletd6 so the wallet opens without a prompt.
    -- It must come before anything that asks for a secret, so it goes first.
    -- The socket accepts one connection per login.
    hl.exec_cmd("if [ -x /usr/lib/pam_kwallet_init ]; then /usr/lib/pam_kwallet_init; fi")

    -- Desktop shell (Quickshell). Never swapped out: reading it
    -- back from swap made popups and Alt+Tab take seconds to appear.
    hl.exec_cmd("uwsm app -p MemorySwapMax=0 -- qs -p $HOME/.local/share/uling-dots/shell/qs")

    -- Idle/lock daemon and Night Light (hyprsunset.conf).
    -- Settings app writes idle overrides to ~/.config/uling-dots/hypridle.conf;
    -- started through desktop-settings.py so its PID file records it as ours.
    local generated = os.getenv("HOME") .. "/.config/uling-dots/hypridle.conf"
    local f = io.open(generated, "r")
    local idle_config = '"$HOME/.local/share/uling-dots/hypr/hypridle.conf"'
    if f then
        f:close()
        idle_config = '"' .. generated .. '"'
    end
    start("python3 $HOME/.local/share/uling-dots/scripts/desktop-settings.py idle-daemon " .. idle_config)
    start("hyprsunset")

    -- Clipboard history: text + images (cliphist store; browse with `cliphist list`).
    start_if_present({ "wl-paste", "cliphist" }, "wl-paste --type text --watch cliphist store")
    start_if_present({ "wl-paste", "cliphist" }, "wl-paste --type image --watch cliphist store")

    -- Polkit (admin password prompts): started for this session only. Not `enable`d globally,
    -- because graphical-session.target also runs in other desktops with their own agent.
    hl.exec_cmd("systemctl --user cat hyprpolkitagent.service >/dev/null 2>&1 && systemctl --user start hyprpolkitagent.service")

    -- XDG autostart entries (xdg-desktop-autostart.target) are started by uwsm; starting them
    -- here would duplicate them.
end)
