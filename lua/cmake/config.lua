
local util = require("cmake.internal.util")

local M = {
    cmake_executable = "cmake",
    build_dir = "build",
    source_dir = ".",
    build_types = { "MinSizeRel", "Debug", "Release", "RelWithDebInfo" },
    build_type = "Debug",
    default_build_type = "Debug",
    build_target = "",
    persist = true,
    runner = nil,
    user_args = {
        configuration = {},
        build = {},
        install = {},
    },
}

function M.load_opts(user_opts)
    user_opts = user_opts or {}
    user_opts.user_args = user_opts.user_args or {}

    M.cmake_executable = util.resolve(user_opts.cmake_executable) or M.cmake_executable
    M.build_dir = util.resolve(user_opts.build_dir) or M.build_dir
    M.source_dir = util.resolve(user_opts.source_dir) or M.source_dir
    M.build_types = util.resolve(user_opts.build_types) or M.build_types
    M.default_build_type = util.resolve(user_opts.default_build_type) or M.default_build_type
    M.build_type = M.default_build_type
    M.build_target = M.build_target
    -- a function itself, not resolved
    M.runner = user_opts.runner or M.runner
    if user_opts.persist ~= nil then
        M.persist = util.resolve(user_opts.persist)
    end

    M.user_args = M.user_args or {}
    M.user_args.configuration = util.resolve(user_opts.user_args.configuration) or M.user_args.configuration
    M.user_args.build = util.resolve(user_opts.user_args.build) or M.user_args.build
    M.user_args.install = util.resolve(user_opts.user_args.install) or M.user_args.install
end

return M

