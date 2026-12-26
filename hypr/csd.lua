-- Apps that draw their own title bar with minimize/maximize/close: no hyprbars bar on them.
-- One list for bars.lua (the hyprbars rule) and snap.lua (work-area maths: these windows have
-- no 30 px bar above their content). Lua patterns are matched against the window class;
-- `regex` is the same list for Hyprland's window-rule matcher.
local M = {}

M.patterns = {
    "^[Ss]team$",
    "^obsidian$",
    "^md%.obsidian%.Obsidian$",
}

M.regex = "^([Ss]team|obsidian|md\\.obsidian\\.Obsidian)$"

function M.has_own_bar(class)
    if not class then
        return false
    end
    for _, p in ipairs(M.patterns) do
        if class:match(p) then
            return true
        end
    end
    return false
end

return M
