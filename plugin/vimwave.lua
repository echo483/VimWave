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

vim.api.nvim_create_user_command("VimwaveWatch", function()
  require("vimwave").watch_under_cursor()
end, {
  desc = "Add the RTL signal under cursor to the waveform pane",
})

vim.api.nvim_create_user_command("VimwaveInspect", function()
  require("vimwave").inspect_under_cursor()
end, {
  desc = "Show a floating inspection card for the RTL signal under cursor at T",
})

vim.api.nvim_create_user_command("VimwaveScope", function(opts)
  local arg = (opts.args and opts.args ~= "") and opts.args or nil
  require("vimwave").set_scope(arg)
end, {
  nargs = "?",
  complete = function(arg_lead)
    local ui = require("vimwave.ui")
    local rtl = require("vimwave.rtl")
    local session = ui.get_session()
    if not session then
      return {}
    end
    local sidx = rtl.build_scope_index(session)
    local out = {}
    for _, sc in ipairs((sidx and sidx.scopes) or {}) do
      if arg_lead == "" or sc:find(arg_lead, 1, true) then
        table.insert(out, sc)
      end
    end
    return out
  end,
  desc = "Bind or switch the active waveform scope for the current RTL buffer",
})

vim.api.nvim_create_user_command("VimwaveAnnotate", function()
  require("vimwave").annotate()
end, {
  desc = "Refresh live RTL inline extmark annotations at waveform cursor T",
})

vim.api.nvim_create_user_command("VimwaveAnnotateToggle", function()
  require("vimwave").toggle_annotations()
end, {
  desc = "Toggle live RTL inline extmark annotations on or off",
})

vim.api.nvim_create_user_command("VimwaveAnnotateClear", function()
  require("vimwave").clear_annotations()
end, {
  desc = "Clear all vimwave RTL inline extmark annotations",
})

vim.api.nvim_create_user_command("VimwavePicker", function()
  require("vimwave").open_picker({ mode = "tree" })
end, {
  desc = "Open the hierarchical Scope Tree signal picker",
})

vim.api.nvim_create_user_command("VimwaveSearch", function(opts)
  local q = (opts.args and opts.args ~= "") and opts.args or nil
  require("vimwave").search_signals(q)
end, {
  nargs = "?",
  desc = "Open live daemon-side fuzzy signal search picker",
})

vim.api.nvim_create_user_command("VimwaveFormat", function(opts)
  local fmt = (opts.args and opts.args ~= "") and opts.args or nil
  require("vimwave.ui").pick_format(fmt)
end, {
  nargs = "?",
  desc = "Set or choose format/translator (hex, udec, sdec, be_hex, q16.16, .map) for selected signal",
})
