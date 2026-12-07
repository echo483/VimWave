local config = require("vimwave.config")

local M = {}

local state = {
  job_id = nil,
  next_id = 1,
  pending = {},
  chunks = {},
  exit_autocmd_registered = false,
  mappings_loaded = false,
}

--- Recursively converts Neovim JSON `vim.NIL` userdata into real Lua `nil`
--- so downstream callers never trip on truthy userdata when checking optional fields.
local function strip_nil(val)
  if val == vim.NIL then
    return nil
  end
  if type(val) == "table" then
    for k, v in pairs(val) do
      if v == vim.NIL then
        val[k] = nil
      elseif type(v) == "table" then
        strip_nil(v)
      end
    end
  end
  return val
end

local function find_daemon_bin(custom_bin)
  local bin_opt = custom_bin or config.options.daemon_bin
  if bin_opt and vim.fn.executable(bin_opt) == 1 then
    return bin_opt
  end
  local src = debug.getinfo(1, "S").source:sub(2)
  local root = vim.fn.fnamemodify(src, ":h:h:h")
  local candidates = {
    root .. "/target/release/vimwave-daemon",
    root .. "/target/debug/vimwave-daemon",
    "vimwave-daemon",
  }
  for _, bin in ipairs(candidates) do
    if vim.fn.executable(bin) == 1 then
      return bin
    end
  end
  return nil
end

local function dispatch_line(line)
  if line == "" then
    return
  end
  local ok, msg = pcall(vim.json.decode, line)
  if ok and msg and msg.id ~= nil and msg.id ~= vim.NIL then
    local cb = state.pending[msg.id]
    state.pending[msg.id] = nil
    if cb then
      strip_nil(msg)
      -- Schedule callback delivery outside `on_stdout` so libuv's pipe reader
      -- always unwinds immediately (prevents nested `vim.wait` / `request_sync` stalls).
      vim.schedule(function()
        if msg.error then
          cb(msg.error.message or "RPC error", nil)
        else
          cb(nil, msg.result)
        end
      end)
    end
  end
end

--- O(N) newline-delimited stdout accumulator (avoids O(N^2) string concat on huge hierarchies).
local function on_stdout(_, data, _)
  if not data then
    return
  end
  for i, chunk in ipairs(data) do
    if i > 1 then
      local line = table.concat(state.chunks)
      state.chunks = {}
      dispatch_line(line)
    end
    if chunk ~= "" then
      table.insert(state.chunks, chunk)
    end
  end
end

local function register_exit_cleanup()
  if state.exit_autocmd_registered then
    return
  end
  state.exit_autocmd_registered = true
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("VimwaveDaemonCleanup", { clear = true }),
    callback = function()
      M.stop()
    end,
  })
end

function M.ensure_started(opts)
  if state.job_id and vim.fn.jobwait({ state.job_id }, 0)[1] == -1 then
    return true, nil
  end
  local bin = find_daemon_bin(opts and opts.daemon_bin)
  if not bin then
    return false, "vimwave-daemon not found (run `cargo build --release` in vimwave repo)"
  end
  register_exit_cleanup()
  state.chunks = {}
  state.pending = {}
  state.mappings_loaded = false
  state.job_id = vim.fn.jobstart({ bin }, {
    on_stdout = on_stdout,
    on_stderr = function(_, err)
      if err then
        local msg = table.concat(err, "\n"):gsub("%s+$", "")
        if msg ~= "" then
          vim.schedule(function()
            vim.notify("[vimwave-daemon] " .. msg, vim.log.levels.WARN)
          end)
        end
      end
    end,
    on_exit = function()
      state.job_id = nil
      state.mappings_loaded = false
      for id, cb in pairs(state.pending) do
        state.pending[id] = nil
        cb("vimwave-daemon exited", nil)
      end
    end,
  })
  if state.job_id <= 0 then
    state.job_id = nil
    return false, "failed to spawn vimwave-daemon"
  end

  if not state.mappings_loaded and config.options.mapping_dirs then
    state.mappings_loaded = true
    for _, dir in ipairs(config.options.mapping_dirs) do
      local abs = vim.fn.fnamemodify(dir, ":p")
      M.request("wave/load_mappings", { path = abs }, function() end)
    end
  end

  return true, nil
end

--- Ensure `params` serializes as a JSON object `{}`, never an array `[]`.
local function as_object(params)
  if params == nil then
    return vim.empty_dict()
  end
  if type(params) == "table" and next(params) == nil then
    return vim.empty_dict()
  end
  return params
end

function M.request(method, params, cb)
  local ok, err = M.ensure_started()
  if not ok then
    cb(err, nil)
    return nil
  end
  local id = state.next_id
  state.next_id = id + 1
  state.pending[id] = cb
  local payload = vim.json.encode({
    jsonrpc = "2.0",
    id = id,
    method = method,
    params = as_object(params),
  })
  local send_ok, send_err = pcall(vim.fn.chansend, state.job_id, payload .. "\n")
  if not send_ok then
    state.pending[id] = nil
    cb("vimwave-daemon write failed: " .. tostring(send_err), nil)
    return nil
  end
  return id
end

--- Synchronous request helper with leak-free timeout cleanup.
function M.request_sync(method, params, timeout_ms)
  local done = false
  local out_err, out_res = nil, nil
  local id = M.request(method, params, function(err, res)
    out_err = err
    out_res = res
    done = true
  end)
  if not id then
    return out_err or ("failed to send " .. method), nil
  end
  vim.wait(timeout_ms or config.options.rpc_timeout_ms or 5000, function()
    return done
  end, 5)
  if not done then
    state.pending[id] = nil
    return "vimwave RPC timeout on " .. method, nil
  end
  return out_err, out_res
end

function M.stop()
  if state.job_id then
    pcall(vim.fn.jobstop, state.job_id)
    state.job_id = nil
  end
  state.chunks = {}
  state.pending = {}
  state.mappings_loaded = false
end

return M
