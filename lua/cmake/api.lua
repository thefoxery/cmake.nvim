
local config = require("cmake.config")
local util = require("cmake.internal.util")
local cmake = require("cmake.internal.cmake")
local persist = require("cmake.internal.persist")
local presets = require("cmake.internal.presets")

local M = {}

M.PLUGIN_NAME = "cmake.nvim"

--- A build type that selects a configure preset: "preset:<name>"
M.PRESET_PREFIX = "preset:"

-- the selection saved for the current directory, the defaults when there is none
local function restore()
    local saved = config.persist and persist.load(vim.fn.getcwd()) or {}
    config.build_type = vim.tbl_contains(M.get_build_types(), saved.build_type) and saved.build_type or config.default_build_type
    config.build_target = type(saved.build_target) == "string" and saved.build_target or ""
end

local function save()
    if config.persist then
        persist.save(vim.fn.getcwd(), { build_type = config.build_type, build_target = config.build_target })
    end
end

function M.setup(user_opts)
    config.load_opts(user_opts)
    config.is_setup = true

    require("cmake.commands")

    restore()
    vim.api.nvim_create_autocmd("DirChanged", {
        group = vim.api.nvim_create_augroup("cmake_nvim_persist", { clear = true }),
        callback = restore,
    })
end

---
--- Low level API
---
function M.create_command(user_opts)
    local opts = vim.tbl_deep_extend("keep", user_opts or {}, config)
    if not util.is_executable(opts.cmake_executable) then
        vim.notify(string.format("[%s] Failed creating CMake command: Parameter 'cmake_executable' (%s) is not an executable", M.PLUGIN_NAME, opts.cmake_executable), vim.log.levels.ERROR)
        return ""
    end
    return cmake.create_command(opts.cmake_executable, opts.args or {})
end

---
--- Getters and Setters
---

function M.is_setup()
    return config.is_setup
end

function M.is_project_directory()
    return cmake.is_project_directory()
end

function M.get_build_system_type()
    return "CMake"
end

--- The selected configure preset's name, nil when a plain build type is selected
function M.get_preset()
    local build_type = config.build_type or ""
    if vim.startswith(build_type, M.PRESET_PREFIX) then
        return build_type:sub(#M.PRESET_PREFIX + 1)
    end
end

--- The build dir: the selected preset's binaryDir, else the configured one
function M.get_build_dir()
    local preset = M.get_preset()
    return preset and presets.binary_dir(config.source_dir, preset) or config.build_dir
end

function M.get_source_dir()
    return config.source_dir
end

--- The build types, then the configure presets of the project as "preset:<name>"
function M.get_build_types()
    local build_types = vim.list_extend({}, config.build_types)
    if presets.has_presets(config.source_dir) then
        for _, name in ipairs(presets.configure_preset_names(config.source_dir)) do
            table.insert(build_types, M.PRESET_PREFIX .. name)
        end
    end
    return build_types
end

function M.get_build_type()
    return config.build_type
end

function M.set_build_type(build_type)
    config.build_type = build_type
    save()
end

function M.get_build_targets()
    return cmake.get_active_build_targets(M.get_build_dir())
end

function M.get_build_target()
    return config.build_target
end

function M.set_build_target(build_target)
    config.build_target = build_target
    save()
end

---
--- Commands as argv lists, for running them another way than the plugin does
---

function M.configure_command()
    local preset = M.get_preset()
    if preset then
        return cmake.create_command(config.cmake_executable,
            vim.list_extend({ "--preset", preset }, config.user_args.configuration or {}))
    end
    return cmake.create_configure_command(config.cmake_executable, config.source_dir, config.build_dir,
        config.build_type, config.user_args.configuration)
end

-- a preset's build: its build preset when it has one, else its build dir (the preset sets the type)
local function preset_build_command(preset, args, target)
    local build_preset = presets.build_preset_for(config.source_dir, preset)
    local command = build_preset and { config.cmake_executable, "--build", "--preset", build_preset }
        or { config.cmake_executable, "--build", M.get_build_dir() }
    if target and target ~= "" then
        vim.list_extend(command, { "--target", target })
    end
    return vim.list_extend(command, args or {})
end

--- target nil or "": every target
function M.build_command(target)
    local preset = M.get_preset()
    if preset then
        return preset_build_command(preset, config.user_args.build, target)
    end
    return cmake.create_build_command(config.cmake_executable, config.build_dir, config.build_type,
        config.user_args.build, target)
end

function M.clean_command()
    local preset = M.get_preset()
    if preset then
        return preset_build_command(preset, {}, "clean")
    end
    return cmake.create_clean_command(config.cmake_executable, config.build_dir, config.build_type)
end

---
--- State
---

local function cache_path()
    return vim.fs.joinpath(M.get_build_dir(), "CMakeCache.txt")
end

--- Whether the build dir has been configured
function M.is_configured()
    return vim.uv.fs_stat(cache_path()) ~= nil
end

local function generator()
    local file = io.open(cache_path(), "r")
    if not file then
        return nil
    end
    local content = file:read("*a")
    file:close()
    return content:match("\nCMAKE_GENERATOR:INTERNAL=([^\n]*)")
end

--- Whether target (nil: every target) needs no rebuild, asked the build tool without building.
--- nil when it can't tell: not configured, or a generator other than Ninja and Unix Makefiles
---@return boolean|nil
function M.is_up_to_date(target)
    local gen = generator()
    if gen == nil then
        return nil
    end
    target = (target and target ~= "") and target or nil
    if gen:match("^Ninja") then
        local result = vim.system({ "ninja", "-C", M.get_build_dir(), "-n", target }, { text = true }):wait()
        if result.code ~= 0 then
            return nil
        end
        return result.stdout:find("no work to do", 1, true) ~= nil
    elseif gen:match("Makefiles$") then
        -- make -q can't tell: CMake's makefiles always run their own check first. A dry run prints
        -- compile and link lines only when there is something to rebuild
        local result = vim.system({ "make", "-C", M.get_build_dir(), "-n", target }, { text = true }):wait()
        if result.code ~= 0 then
            return nil
        end
        return not (result.stdout:find("cmake_link_script", 1, true) or result.stdout:find("%s%-o%s"))
    end
    return nil
end

-- the selected preset applies unless the caller asks for another build type (the commands pass the
-- config itself)
local function uses_preset(user_opts)
    local build_type = user_opts and user_opts.build_type or config.build_type
    return M.get_preset() ~= nil and build_type == config.build_type
end

---
--- Configure a project: generates its build system in the build dir
---     cmake [<options>] -B <build-dir> [-S <source-dir>]
---     cmake [<options>] <source-dir | build-dir>
---
function M.configure(user_opts)
    if uses_preset(user_opts) then
        util.execute_command(M.configure_command(), { kind = "configure" })
        return true
    end
    local base_error = "Failed creating CMake configuration command"
    local opts = vim.tbl_deep_extend("keep", user_opts or {}, config)

    if not util.is_executable(opts.cmake_executable) then
        vim.notify(string.format("[%s] %s: CMake executable '%s' is not an executable", M.PLUGIN_NAME, base_error, opts.cmake_executable), vim.log.levels.ERROR)
        return false
    end

    local cmake_files = vim.fn.globpath(opts.source_dir, cmake.CMAKELISTS_FILE_NAME, false, true)
    if #cmake_files == 0 then
        vim.notify(string.format("[%s] %s: Parameter 'source_dir' (%s) has no %s file", M.PLUGIN_NAME, base_error, opts.source_dir, cmake.CMAKELISTS_FILE_NAME), vim.log.levels.ERROR)
        return false
    end

    if opts.build_dir == nil or opts.build_dir == "" then
        vim.notify(string.format("[%s] %s: Parameter 'build_dir' has invalid value of '%s'", M.PLUGIN_NAME, base_error, opts.build_dir), vim.log.levels.ERROR)
        return false
    end

    if opts.build_type == nil or opts.build_type == "" then
        vim.notify(string.format("[%s] %s: Parameter 'build_type' has invalid value of '%s'", M.PLUGIN_NAME, base_error, opts.build_type), vim.log.levels.ERROR)
        return false
    end

    local command = cmake.create_configure_command(
        opts.cmake_executable,
        opts.source_dir,
        opts.build_dir,
        opts.build_type,
        opts.user_args.configuration
    )

    util.execute_command(command, { kind = "configure" })
    return true
end

---
--- Build a project
---     cmake --build <build-dir> [<options>] [-- <build-tool-options>]
---
function M.build(user_opts)
    if uses_preset(user_opts) then
        util.execute_command(M.build_command(), { kind = "build" })
        return true
    end
    local opts = vim.tbl_deep_extend("keep", user_opts or {}, config)
    local base_error = "Failed creating CMake build command"

    if not util.is_executable(opts.cmake_executable) then
        vim.notify(string.format("[%s] %s: CMake executable '%s' is not an executable", M.PLUGIN_NAME, base_error, opts.cmake_executable), vim.log.levels.ERROR)
        return false
    end

    if opts.build_dir == nil or opts.build_dir == "" then
        vim.notify(string.format("[%s] %s: Parameter 'build_dir' has invalid value of '%s'", M.PLUGIN_NAME, base_error, opts.build_dir), vim.log.levels.ERROR)
        return false
    end

    if opts.build_type == nil or opts.build_type == "" then
        vim.notify(string.format("[%s] %s: Parameter 'build_type' has invalid value of '%s'", M.PLUGIN_NAME, base_error, opts.build_type), vim.log.levels.ERROR)
        return false
    end

    local command = cmake.create_build_command(
        opts.cmake_executable,
        opts.build_dir,
        opts.build_type,
        opts.user_args.build
    )

    util.execute_command(command, { kind = "build" })
    return true
end

---
--- Install a project
---     cmake --install <dir> [<options>]
---
function M.install(user_opts)
    local opts = vim.tbl_deep_extend("keep", user_opts or {}, config)
    local base_error = "Failed creating CMake install command"

    if not util.is_executable(opts.cmake_executable) then
        vim.notify(string.format("[%s] %s: CMake executable '%s' is not an executable", M.PLUGIN_NAME, base_error, opts.cmake_executable), vim.log.levels.ERROR)
        return false
    end

    if opts.build_dir == nil or opts.build_dir == "" then
        vim.notify(string.format("[%s] %s: Parameter 'build_dir' has invalid value of '%s'", M.PLUGIN_NAME, base_error, opts.build_dir), vim.log.levels.ERROR)
        return false
    end

    opts.user_args.install = opts.user_args.install or {}

    local command = cmake.create_install_command(
        opts.cmake_executable,
        opts.build_dir,
        opts.user_args.install
    )

    util.execute_command(command, { kind = "install" })
    return true
end

function M.uninstall(user_opts)
    local opts = vim.tbl_deep_extend("keep", user_opts or {}, config)
    local base_error = "Failed creating CMake uninstall command"

    if opts.build_dir == nil or opts.build_dir == "" then
        vim.notify(string.format("[%s] %s: Parameter 'build_dir' has invalid value of '%s'", M.PLUGIN_NAME, base_error, opts.build_dir), vim.log.levels.ERROR)
        return false
    end

    local command = cmake.create_uninstall_command(opts.build_dir)
    util.execute_command(command, { kind = "uninstall" })
    return true
end

---
--- Remove the build output
---     cmake --build <build-dir> --config <type> --target clean
---
function M.clean()
    if not M.is_configured() then
        vim.notify(string.format("[%s] The build is not configured yet (:CMakeConfigure)", M.PLUGIN_NAME), vim.log.levels.ERROR)
        return false
    end
    util.execute_command(M.clean_command(), { kind = "clean" })
    return true
end

---
--- Run command line tool
---     cmake -E <command> [<options>]
---
function M.run_cmdline_tool(cmake_executable, command, options)
    local base_error = "Failed creating run cmdline tool command"
    if not util.is_executable(cmake_executable) then
        vim.notify(string.format("[%s] %s: CMake executable '%s' is not an executable", M.PLUGIN_NAME, base_error, cmake_executable), vim.log.levels.ERROR)
        return false
    end

    local cmd = cmake.create_run_cmdline_tool_command(cmake_executable, command, options)
    util.execute_command(cmd, { kind = "tool" })
    return true
end

---
--- Run a script
---     cmake [ -D <var>=<value> ]... -P <cmake-script-file> [-- <unparsed-options>...]
---
function M.run_cmake_script(cmake_executable, vars, cmake_script_file)
    local base_error = "Failed running CMake script"

    if not util.is_executable(cmake_executable) then
        vim.notify(string.format("[%s] %s: CMake executable '%s' is not an executable", M.PLUGIN_NAME, base_error, cmake_executable), vim.log.levels.ERROR)
        return false
    end

    if vim.fn.filereadable(cmake_script_file) == 0 then
        vim.notify(string.format("[%s] %s: CMake script '%s' is not a file", M.PLUGIN_NAME, base_error, cmake_script_file), vim.log.levels.ERROR)
        return false
    end

    local command = cmake.create_run_script_command(
        cmake_executable,
        vars,
        cmake_script_file
    )

    util.execute_command(command, { kind = "script" })
    return true
end

---
--- Presets
---

function M.configure_preset(user_opts)
    local opts = vim.tbl_deep_extend("keep", user_opts or {}, config)
    local presets = cmake.get_presets(opts.cmake_executable, "configure")

    for _, preset in ipairs(presets) do
        if preset.name == user_opts.preset then
            local args = {
                string.format("--preset=%s", opts.preset),
            }

            local command = cmake.create_command(
                opts.cmake_executable,
                args
            )

            util.execute_command(command, { kind = "configure" })
            return true
        end
    end

    vim.notify(string.format("Preset '%s' is not a valid preset", user_opts.preset), vim.log.levels.ERROR)
    return false
end

function M.build_preset(user_opts)
    local opts = vim.tbl_deep_extend("keep", user_opts or {}, config)
    local presets = cmake.get_presets(opts.cmake_executable, "build")

    for _, preset in ipairs(presets) do
        if preset.name == user_opts.preset then
            local args = {
                "--build",
                string.format("--preset=%s", opts.preset),
            }

            local command = cmake.create_command(
                opts.cmake_executable,
                args
            )

            util.execute_command(command, { kind = "build" })
            return true
        end
    end

    vim.notify(string.format("Preset %s is not a valid preset", user_opts.preset), vim.log.levels.ERROR)
    return false
end

---
--- Run
---

function M.get_target_binary_relative_path(build_target_name)
    return cmake.get_target_binary_relative_path(M.configure_command(), build_target_name)
end

function M.get_target_binary_path(build_target)
    if build_target == "" then
        vim.notify(string.format("Can't run build target: '%s'", build_target), vim.log.levels.ERROR)
        return ""
    end

    local binary_relative_path = M.get_target_binary_relative_path(build_target)
    if binary_relative_path == nil or binary_relative_path == "" then
        return ""
    end

    local build_dir = vim.fs.normalize(vim.fn.fnamemodify(M.get_build_dir(), ":p"))
    local path = vim.fs.normalize(vim.fs.joinpath(build_dir, binary_relative_path))
    if vim.fn.filereadable(path) == 0 then
        vim.notify(string.format("binary not found: %s", path), vim.log.levels.ERROR)
        return ""
    end

    return path
end

function M.run_build_target()
    local build_target = config.build_target
    local path = M.get_target_binary_path(build_target)
    if vim.fn.filereadable(path) == 0 then
        vim.notify(string.format("binary not found: %s", path), vim.log.levels.ERROR)
        return
    end
    util.execute_command({ path }, { kind = "run" })
end

return M

