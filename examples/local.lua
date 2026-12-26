-- Private Hyprland overrides for this computer.
-- Copy to ~/.config/uling-dots/local.lua. It is loaded after the shared
-- modules and before Settings' hypr-settings.lua. Remove what you do not need.

-- Example: disable hardware cursors (helps with some multi-GPU setups).
-- hl.config({ cursor = { no_hardware_cursors = true } })

-- Example: flat pointer acceleration and speed for a wireless mouse.
-- Check the device name with `hyprctl devices`.
-- hl.device({ name = "logitech-mx-master", accel_profile = "flat", sensitivity = 0.7 })

-- Example: keep a chat window floating on the laptop screen.
-- hl.window_rule({
--     name = "chat-laptop",
--     match = { class = "^com\\.example\\.Chat$" },
--     monitor = "eDP-1",
--     float = true,
--     move = { 460, 200 },
-- })

