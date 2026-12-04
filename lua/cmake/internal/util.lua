
local M = {}

function M.resolve(opt)
    if type(opt) == "function" then
        return opt()
    else
        return opt
    end
end

function M.is_executable(path)
    if path == nil or path == "" then
        return false
    end
    return vim.fn.executable(path) == 1
end

--- Opens a terminal split running command (an argv list)
function M.run_in_terminal(command)
    vim.cmd("botright split | enew")
    if vim.fn.has("nvim-0.11") == 1 then
        vim.fn.jobstart(command, { term = true })
    else
        vim.fn.termopen(command)
    end
end

--- Runs command (an argv list) with the user's runner, else in a terminal split
---@param opts? { kind?: string, dry_run?: boolean }
function M.execute_command(command, opts)
    opts = opts or {}

    if opts.dry_run then
        print(string.format("[dry run] %s", table.concat(command, " ")))
        return
    end

    local runner = require("cmake.config").runner
    if runner then
        runner(command, { kind = opts.kind, cwd = vim.fn.getcwd() })
    else
        M.run_in_terminal(command)
    end
end

function M.read_file(path)
    local f = assert(io.open(path, "r"))
    local data = f:read("*a")
    f:close()
    return data
end

function M.trim_quotes(text)
    if (text:sub(1, 1) == "\"" and text:sub(-1) == "\"") or (text:sub(1, 1) == "\'" and text:sub(-1) == "\'") then
        text = text:sub(2, #text - 1)
    end

    return text
end

function M.escape_regex_string(str)
    return str:gsub("[%W%?%+%-%.%*%^%$%[%]%(%)]", "%%%1")
end

return M

