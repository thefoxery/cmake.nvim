
---
--- The selected build type and target per project directory (cwd), kept between sessions
---

local M = {}

local function path()
    return vim.fs.joinpath(vim.fn.stdpath("state"), "cmake.nvim", "selections.json")
end

local told_unreadable = false

-- directory -> entry. {} when there is no file yet. nil when it exists but can't be read (cut off,
-- edited by hand): then nothing is loaded or saved, a save would replace it with one directory and
-- lose the others. Told once per session
local function read_all()
    if not vim.uv.fs_stat(path()) then
        return {}
    end
    local file = io.open(path(), "r")
    local content = file and file:read("*a")
    if file then
        file:close()
    end
    local ok, data = pcall(vim.json.decode, content or "")
    if ok and type(data) == "table" then
        return data
    end
    if not told_unreadable then
        told_unreadable = true
        vim.notify("[cmake.nvim] Can't read " .. path() .. ", selections are not saved until it is fixed or removed",
            vim.log.levels.ERROR)
    end
    return nil
end

--- The saved selection for a directory, nil when there is none
---@return { build_type: string?, build_target: string? }|nil
function M.load(dir)
    local entry = (read_all() or {})[dir]
    return type(entry) == "table" and entry or nil
end

--- Written next to the file and renamed over it: another nvim never reads a half written file, and
--- a failed write (full disk) keeps the old one
---@param entry { build_type: string, build_target: string }
function M.save(dir, entry)
    local data = read_all()
    if not data then
        return
    end
    data[dir] = entry
    vim.fn.mkdir(vim.fs.dirname(path()), "p")
    local temp = path() .. "." .. vim.fn.getpid() .. ".tmp"
    local file = io.open(temp, "w")
    local written = file and file:write(vim.json.encode(data))
    local closed = file and file:close()
    if not (written and closed) or not vim.uv.fs_rename(temp, path()) then
        vim.uv.fs_unlink(temp)
        vim.notify("[cmake.nvim] Could not save the selection to " .. path(), vim.log.levels.ERROR)
    end
end

return M
