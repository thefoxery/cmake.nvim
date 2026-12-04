
local api = require("cmake.api")
local config = require("cmake.config")

vim.api.nvim_create_user_command("CMakeConfigure", function()
    api.configure(config)
end, { desc = "CMake: Configure" })

vim.api.nvim_create_user_command("CMakeBuild", function()
    api.build(config)
end, { desc = "CMake: Build" })

vim.api.nvim_create_user_command("CMakeInstall", function()
    api.install(config)
end, { desc = "CMake: Install" })

vim.api.nvim_create_user_command("CMakeUninstall", function()
    api.uninstall(config)
end, { desc = "CMake: Uninstall" })

vim.api.nvim_create_user_command("CMakeClean", function()
    api.clean()
end, { desc = "CMake: Clean" })

vim.api.nvim_create_user_command("CMakeSelectTarget", function()
    vim.ui.select(api.get_build_targets(), { prompt = "CMake build target" }, function(target)
        if target then
            api.set_build_target(target)
        end
    end)
end, { desc = "CMake: Select build target" })

vim.api.nvim_create_user_command("CMakeSelectBuildType", function()
    vim.ui.select(api.get_build_types(), { prompt = "CMake build type" }, function(build_type)
        if build_type then
            api.set_build_type(build_type)
        end
    end)
end, { desc = "CMake: Select build type" })
