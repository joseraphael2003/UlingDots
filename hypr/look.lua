-- GENERATED FILE — do not edit by hand.
-- Source: shell/tokens.json via hypr/scripts/gen-look.py
-- Regenerate: python3 hypr/scripts/gen-look.py

hl.config({
    general = {
        border_size            = 1,
        gaps_in                = 4,
        gaps_out               = { top = 42, right = 12, bottom = 12, left = 12 },
        resize_on_border       = true,
        extend_border_grab_area = 8,
        allow_tearing          = false,

        col = {
            active_border   = "rgba(ffffff2e)",
            inactive_border = "rgba(ffffff17)",
        },
    },

    decoration = {
        rounding           = 12,
        rounding_power     = 2.0,
        active_opacity     = 1.0,
        inactive_opacity   = 1.0,
        fullscreen_opacity = 1.0,

        dim_inactive       = false,
        dim_modal          = true,
        dim_special        = 0.36,
        dim_around         = 0.36,

        shadow = {
            enabled        = true,
            range          = 24,
            render_power   = 3,
            sharp          = false,
            color          = "rgba(00000066)",
            color_inactive = "rgba(00000040)",
            offset         = { 0, 8 },
            scale          = 1.0,
        },

        glow = {
            enabled = false,
        },

        wobble = {
            enabled = false,
        },

        motion_blur = {
            enabled = false,
        },

        blur = {
            enabled                   = true,
            size                      = 7,
            passes                    = 3,
            new_optimizations         = true,
            xray                      = false,
            ignore_opacity            = true,
            noise                     = 0.015,
            contrast                  = 0.88,
            brightness                = 0.85,
            vibrancy                  = 0.12,
            vibrancy_darkness         = 0.20,
            special                   = false,
            popups                    = true,
            popups_ignorealpha        = 0.5,
            input_methods             = true,
            input_methods_ignorealpha = 0.5,
        },
    },

    group = {
        col = {
            border_active          = "rgba(ffffff2e)",
            border_inactive        = "rgba(ffffff17)",
            border_locked_active   = "rgba(2f6affff)",
            border_locked_inactive = "rgba(ffffff17)",
        },
        groupbar = {
            font_family      = "Space Grotesk",
            font_size        = 11,
            gradients        = false,
            height           = 18,
            indicator_height = 2,
            indicator_gap    = 2,
            rounding         = 6,
            text_color       = "rgba(f5f5f7ff)",
            text_color_inactive = "rgba(6e6e76ff)",
            col = {
                active          = "rgba(2f6affff)",
                inactive        = "rgba(18181cff)",
                locked_active   = "rgba(2f6affff)",
                locked_inactive = "rgba(18181cff)",
            },
        },
    },

    animations = {
        enabled              = true,
        workspace_wraparound = false,
    },
})

-- Cubic-bezier motion curves from tokens.motion.ease (overshoot = false)
hl.curve("ulingEnter",  { type = "bezier", points = { {0.16, 1}, {0.3, 1} } })
hl.curve("ulingExit",   { type = "bezier", points = { {0.4, 0}, {1, 1} } })
hl.curve("ulingLinear", { type = "bezier", points = { {0, 0}, {1, 1} } })

-- Animations mapped from tokens.motion (1 speed unit = 100 ms; calm, zero overshoot)
hl.animation({ leaf = "global",              enabled = true,  speed = 1.9, bezier = "ulingEnter" })
hl.animation({ leaf = "border",              enabled = true,  speed = 0.8, bezier = "ulingLinear" })
hl.animation({ leaf = "borderangle",         enabled = false })
hl.animation({ leaf = "windows",             enabled = true,  speed = 1.9, bezier = "ulingEnter" })
hl.animation({ leaf = "windowsIn",           enabled = true,  speed = 1.9, bezier = "ulingEnter",  style = "popin 96%" })
hl.animation({ leaf = "windowsOut",          enabled = true,  speed = 1.1, bezier = "ulingExit",   style = "popin 96%" })
hl.animation({ leaf = "windowsMove",         enabled = true,  speed = 1.9, bezier = "ulingEnter" })
hl.animation({ leaf = "fade",                enabled = true,  speed = 1.4, bezier = "ulingEnter" })
hl.animation({ leaf = "fadeIn",              enabled = true,  speed = 1.4, bezier = "ulingEnter" })
hl.animation({ leaf = "fadeOut",             enabled = true,  speed = 1.1, bezier = "ulingExit" })
hl.animation({ leaf = "fadeSwitch",          enabled = true,  speed = 1.4, bezier = "ulingLinear" })
hl.animation({ leaf = "fadeShadow",          enabled = true,  speed = 1.4, bezier = "ulingLinear" })
hl.animation({ leaf = "fadeDim",             enabled = true,  speed = 1.4, bezier = "ulingEnter" })
hl.animation({ leaf = "layers",              enabled = true,  speed = 1.4, bezier = "ulingEnter",  style = "fade" })
hl.animation({ leaf = "layersIn",            enabled = true,  speed = 1.4, bezier = "ulingEnter",  style = "fade" })
hl.animation({ leaf = "layersOut",           enabled = true,  speed = 1.1, bezier = "ulingExit",   style = "fade" })
hl.animation({ leaf = "fadeLayersIn",        enabled = true,  speed = 1.4, bezier = "ulingEnter" })
hl.animation({ leaf = "fadeLayersOut",       enabled = true,  speed = 1.1, bezier = "ulingExit" })
hl.animation({ leaf = "fadePopupsIn",        enabled = true,  speed = 0.8, bezier = "ulingEnter" })
hl.animation({ leaf = "fadePopupsOut",       enabled = true,  speed = 0.8, bezier = "ulingExit" })
hl.animation({ leaf = "workspaces",          enabled = true,  speed = 1.9, bezier = "ulingEnter",  style = "fade" })
hl.animation({ leaf = "workspacesIn",        enabled = true,  speed = 1.9, bezier = "ulingEnter",  style = "fade" })
hl.animation({ leaf = "workspacesOut",       enabled = true,  speed = 1.1, bezier = "ulingExit",   style = "fade" })
hl.animation({ leaf = "specialWorkspace",    enabled = true,  speed = 1.9, bezier = "ulingEnter",  style = "fade" })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true,  speed = 1.9, bezier = "ulingEnter",  style = "fade" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true,  speed = 1.1, bezier = "ulingExit",   style = "fade" })
hl.animation({ leaf = "zoomFactor",          enabled = true,  speed = 1.9, bezier = "ulingEnter" })

-- Layer rules for UlingDots Quickshell surfaces. ignore_alpha 0.2: low enough that the blur is
-- on from the first frames of the 140 ms layer fade (at 0.5 it snapped on halfway, a visible
-- stutter), high enough to skip the faint outer shadow halo.
hl.layer_rule({
    name         = "uling-dots-islands-blur",
    match        = { namespace = "^uling-dots-islands$" },
    blur         = true,
    blur_popups  = true,
    ignore_alpha = 0.2,
    animation    = "fade",
})

hl.layer_rule({
    name         = "uling-dots-dock-blur",
    match        = { namespace = "^uling-dots-dock$" },
    blur         = true,
    blur_popups  = true,
    -- The dock slides/fades itself (QML); a layer fade would stack on it, and a high
    -- ignore_alpha would snap the blur off halfway through the fade.
    ignore_alpha = 0.2,
    animation    = "none",
})

hl.layer_rule({
    name         = "uling-dots-dock-menu-blur",
    match        = { namespace = "^uling-dots-dock-menu$" },
    blur         = true,
    blur_popups  = true,
    ignore_alpha = 0.2,
    animation    = "fade",
})

hl.layer_rule({
    name         = "uling-dots-fullscreen-blur",
    match        = { namespace = "^uling-dots-(launcher|runner|switcher|popup-clipboard|widgets)$" },
    blur         = true,
    blur_popups  = true,
    ignore_alpha = 0.2,
    animation    = "fade",
})

hl.layer_rule({
    name         = "uling-dots-popups-blur",
    match        = { namespace = "^uling-dots-(popup-(ai-usage|calendar|clock|dock-preview|media|menu|sysmonitor|tray|weather)|popover|osd|notif|toast|control|overlay).*$" },
    blur         = true,
    blur_popups  = true,
    ignore_alpha = 0.2,
    animation    = "popin 94%",
})
