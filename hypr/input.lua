-- Input defaults.
hl.config({
    input = {
        kb_layout    = "us",
        kb_model     = "pc105",
        repeat_delay = 600,
        repeat_rate  = 25,
        -- Click to focus: hovering never steals focus, so Alt+Tab and dock
        -- picks stick even though the cursor stays put (cursor.no_warps). Scrolling still
        -- goes to the window under the cursor.
        follow_mouse = 2,
        -- Nor when a window under it is raised or lowered.
        float_switch_override_focus = 0,

        -- Flat acceleration profile for the mouse.
        accel_profile = "flat",
        sensitivity   = 0,

        touchpad = {
            natural_scroll       = true,
            scroll_factor        = 0.3,
            tap_to_click         = true,
            disable_while_typing = true,
        },
    },
    cursor = {
        -- Keep the pointer where it is when focus changes (Alt+Tab, dock clicks).
        no_warps = true,
    },
})

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
