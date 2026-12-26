-- Window rules. Effects are processed top to bottom; the last matching rule wins.
-- `class`/`title` are static matches: for static effects they match the
-- initial class/title when the window maps.

-- Floating desktop: every window opens floating and is arranged by hand. Meta+V tiles one.
-- Apps' own maximize requests (e.g. GTK title-bar buttons) are honoured.
hl.window_rule({
    name  = "float-by-default",
    match = { class = ".*" },
    float = true,
})

-- Fix some dragging issues with XWayland (shipped Hyprland example).
hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})

-- Float and center dialogs: XDG portal file pickers (GTK/KDE), polkit agents
-- (polkit-kde-authentication-agent-1 etc.) and kdialog.
hl.window_rule({
    name = "dialogs-float-center",
    match = { class = "^(xdg-desktop-portal.*|.*[Pp]olkit.*|.*[Kk]dialog.*)$" },
    float  = true,
    center = true,
})

-- Any modal dialog (Qt/GTK/Electron "are you sure" popups, file dialogs from
-- apps that do not go through a portal) floats centered too.
hl.window_rule({
    name = "modal-dialogs-float-center",
    match = { modal = true },
    float  = true,
    center = true,
})

-- Steam Friends List floats; Steam notification toasts float too.
hl.window_rule({
    name = "steam-friends",
    match = { class = "^[Ss]team$", title = "^(Friends List|Friends)$" },
    float = true,
})
hl.window_rule({
    name = "steam-notifications",
    match = { title = "^notificationtoasts_[0-9]+_desktop$" },
    float = true,
})

-- Browser picture-in-picture: float, pin across workspaces, keep aspect ratio.
hl.window_rule({
    name = "picture-in-picture",
    match = { title = ".*[Pp]icture[- ]?in[- ]?[Pp]icture.*" },
    float             = true,
    pin               = true,
    keep_aspect_ratio = true,
})

-- Inhibit idle while a window is truly fullscreen (games, videos). Match internal state 2 only:
-- the "fullscreen" inhibit mode alone also fires for maximised windows (mode 1), which would
-- block dimming, locking and suspend whenever an app is maximised.
hl.window_rule({
    name = "idle-inhibit-fullscreen",
    match = { fullscreen_state_internal = 2 },
    idle_inhibit = "fullscreen",
})

-- No blur for fullscreen windows and for Steam/gamescope games.
hl.window_rule({
    name = "no-blur-games",
    match = { class = "^(steam_app_[0-9]+|gamescope)$" },
    no_blur = true,
})
hl.window_rule({
    name = "no-blur-fullscreen",
    match = { fullscreen_state_internal = 2 },
    no_blur = true,
})

-- Utility apps (everything floats by default): centred at a sensible size instead of
-- wherever they land. Settings-type windows ~70% of the screen, tools ~55%, small
-- utilities at their own size. Browsers and Gwenview open maximized (snap.lua).
hl.window_rule({
    name   = "settings-apps-center",
    match  = { class = "^(systemsettings|com\\.github\\.wwmm\\.easyeffects|nordvpn.*|NordVPN.*)$" },
    center = true,
    size   = { "monitor_w*0.7", "monitor_h*0.7" },
})

hl.window_rule({
    name   = "tool-apps-center",
    match  = { class = "^org\\.kde\\.(filelight|partitionmanager|ark)$" },
    center = true,
    size   = { "monitor_w*0.55", "monitor_h*0.6" },
})

-- Dolphin main windows open centred at 1280x720 (content; dialogs keep their own size).
hl.window_rule({
    name   = "dolphin-center-size",
    match  = { class = "^org\\.kde\\.dolphin$", modal = false },
    center = true,
    size   = { 1280, 720 },
})

-- mpv opens centred at 1280x720 whatever the video size (mpv.conf also asks for it).
hl.window_rule({
    name   = "mpv-center-size",
    match  = { class = "^mpv$" },
    center = true,
    size   = { 1280, 720 },
})

hl.window_rule({
    name   = "small-utilities-center",
    match  = { class = "^(org\\.kde\\.)?(spectacle|kcalc)$" }, -- XWayland Spectacle is plain "spectacle"
    center = true,
})
