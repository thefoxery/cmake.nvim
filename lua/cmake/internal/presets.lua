
--- Configure and build presets from CMakePresets.json and CMakeUserPresets.json in the source dir

local M = {}

M.FILE_NAMES = { "CMakePresets.json", "CMakeUserPresets.json" }

local function read_json(path)
    local file = io.open(path, "r")
    if not file then
        return nil
    end
    local content = file:read("*a")
    file:close()
    local ok, data = pcall(vim.json.decode, content)
    return ok and type(data) == "table" and data or nil
end

local function absolute(path)
    return vim.fs.normalize(vim.fn.fnamemodify(path, ":p")):gsub("/$", "")
end

--- Every preset of a kind ("configurePresets", "buildPresets") from both files, hidden ones too
local function all(source_dir, kind)
    local presets = {}
    for _, name in ipairs(M.FILE_NAMES) do
        local data = read_json(vim.fs.joinpath(source_dir, name))
        for _, preset in ipairs(data and data[kind] or {}) do
            if type(preset) == "table" and type(preset.name) == "string" then
                presets[preset.name] = preset
            end
        end
    end
    return presets
end

function M.has_presets(source_dir)
    for _, name in ipairs(M.FILE_NAMES) do
        if vim.uv.fs_stat(vim.fs.joinpath(source_dir, name)) then
            return true
        end
    end
    return false
end

--- The names of the configure presets that can be selected (not hidden), sorted
---@return string[]
function M.configure_preset_names(source_dir)
    local names = {}
    for name, preset in pairs(all(source_dir, "configurePresets")) do
        if not preset.hidden then
            table.insert(names, name)
        end
    end
    table.sort(names)
    return names
end

-- a field of a preset, from the presets it inherits when it doesn't set it itself
local function field(presets, preset, key, seen)
    if preset[key] ~= nil then
        return preset[key]
    end
    seen = seen or {}
    if seen[preset.name] then
        return nil
    end
    seen[preset.name] = true
    local parents = type(preset.inherits) == "string" and { preset.inherits } or preset.inherits or {}
    for _, parent in ipairs(parents) do
        local value = presets[parent] and field(presets, presets[parent], key, seen)
        if value ~= nil then
            return value
        end
    end
    return nil
end

local function expand_macros(value, source_dir, preset_name)
    local source = absolute(source_dir)
    local macros = {
        sourceDir = source,
        sourceParentDir = vim.fs.dirname(source),
        sourceDirName = vim.fs.basename(source),
        presetName = preset_name,
        hostSystemName = vim.uv.os_uname().sysname,
        dollar = "$",
        pathListSep = vim.fn.has("win32") == 1 and ";" or ":",
    }
    value = value:gsub("%$%{([%w_]+)%}", function(name)
        return macros[name]
    end)
    return (value:gsub("%$p?env%{([%w_]+)%}", function(name)
        return vim.env[name] or ""
    end))
end

--- The build dir of a configure preset (binaryDir, macros expanded, absolute), nil when it sets none
function M.binary_dir(source_dir, preset_name)
    local presets = all(source_dir, "configurePresets")
    local preset = presets[preset_name]
    local binary_dir = preset and field(presets, preset, "binaryDir")
    if type(binary_dir) ~= "string" then
        return nil
    end
    binary_dir = expand_macros(binary_dir, source_dir, preset_name)
    if not binary_dir:match("^/") and not binary_dir:match("^%a:[/\\]") then
        binary_dir = vim.fs.joinpath(absolute(source_dir), binary_dir)
    end
    return vim.fs.normalize(binary_dir)
end

--- The first build preset (not hidden) that builds a configure preset, nil when there is none
function M.build_preset_for(source_dir, configure_preset_name)
    local names = {}
    local presets = all(source_dir, "buildPresets")
    for name, preset in pairs(presets) do
        if not preset.hidden and field(presets, preset, "configurePreset") == configure_preset_name then
            table.insert(names, name)
        end
    end
    table.sort(names)
    return names[1]
end

return M
