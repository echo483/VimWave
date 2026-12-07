if vim.g.loaded_vimwave then
  return
end
vim.g.loaded_vimwave = true

vim.api.nvim_create_user_command("VimwaveOpen", function(opts)
  require("vimwave").open(opts.args)
end, {
  nargs = 1,
  complete = "file",
  desc = "Open a VCD/FST/GHW waveform in vimwave",
})

vim.api.nvim_create_user_command("VimwaveClose", function()
  require("vimwave").close()
end, {
  desc = "Close the active vimwave window",
})

vim.api.nvim_create_user_command("VimwaveReload", function()
  require("vimwave").reload()
end, {
  desc = "Reload the active waveform from disk",
})

vim.api.nvim_create_user_command("VimwaveGoto", function(opts)
  local t = tonumber(opts.args)
  if not t then
    vim.notify("[vimwave] invalid timestamp: " .. tostring(opts.args), vim.log.levels.ERROR)
    return
  end
  require("vimwave").goto_time(t)
end, {
  nargs = 1,
  desc = "Jump waveform cursor to exact simulation timestamp",
})

vim.api.nvim_create_user_command("VimwaveLoadMap", function(opts)
  require("vimwave").load_mappings(opts.args)
end, {
  nargs = 1,
  complete = "file",
  desc = "Load a Surfer-compatible mapping file or directory",
})
