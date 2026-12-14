local M = {}

local ns = vim.api.nvim_create_namespace("vimwave")

function M.setup_highlights()
  local hl = vim.api.nvim_set_hl
  hl(0, "VimwaveHeader", { link = "Title", default = true })
  hl(0, "VimwaveLabel", { link = "Identifier", default = true })
  hl(0, "VimwaveLabelSelected", { link = "CursorLineNr", default = true })
  hl(0, "VimwaveValue", { link = "Number", default = true })
  hl(0, "VimwaveNormal", { fg = "#98c379", default = true })
  hl(0, "VimwaveUndef", { fg = "#e06c75", bold = true, default = true })
  hl(0, "VimwaveHighImp", { fg = "#e5c07b", default = true })
  hl(0, "VimwaveDontCare", { fg = "#5c6370", default = true })
  hl(0, "VimwaveWeak", { fg = "#56b6c2", default = true })
  hl(0, "VimwaveError", { fg = "#ff5555", bold = true, default = true })
  hl(0, "VimwaveEvent", { fg = "#c678dd", bold = true, default = true })
  hl(0, "VimwaveGlitch", { fg = "#c678dd", bold = true, default = true })
  hl(0, "VimwaveCursor", { bg = "#3e4452", fg = "#ffffff", bold = true, default = true })
  hl(0, "VimwaveMarker", { bg = "#2c3e50", fg = "#61afef", bold = true, default = true })
  hl(0, "VimwaveRtlPrefix", { link = "Comment", default = true })
  hl(0, "VimwaveRtlName", { link = "Comment", default = true })
  hl(0, "VimwaveRtlChanged", { fg = "#61afef", bold = true, default = true })
end

local KIND_HL = {
  normal = "VimwaveNormal",
  undef = "VimwaveUndef",
  high_imp = "VimwaveHighImp",
  dont_care = "VimwaveDontCare",
  weak = "VimwaveWeak",
  error = "VimwaveError",
  event = "VimwaveEvent",
}

--- Display-width-exact padding and UTF-8-safe truncation (never truncates exact-fit strings).
local function pad_right(s, width)
  local len = vim.fn.strdisplaywidth(s)
  if len <= width then
    return s .. string.rep(" ", width - len)
  end
  if width <= 1 then
    return "…"
  end
  local out = {}
  local used = 0
  local nchars = vim.fn.strchars(s)
  for k = 0, nchars - 1 do
    local ch = vim.fn.strcharpart(s, k, 1)
    local cw = vim.fn.strdisplaywidth(ch)
    if used + cw > width - 1 then
      break
    end
    table.insert(out, ch)
    used = used + cw
  end
  table.insert(out, "…")
  used = used + 1
  if used < width then
    table.insert(out, string.rep(" ", width - used))
  end
  return table.concat(out)
end

--- Matches the daemon's integer column bucketing `[col * span / width, (col+1) * span / width)`.
local function time_to_col(t, t_start, t_end, wave_cols)
  if wave_cols <= 1 or t_end <= t_start then
    return 0
  end
  if t < t_start or t > t_end then
    return nil
  end
  if t == t_end then
    return wave_cols - 1
  end
  -- Match the daemon's (left, right] transition buckets at exact boundaries.
  local col = math.ceil(((t - t_start) * wave_cols) / (t_end - t_start)) - 1
  return math.max(0, math.min(wave_cols - 1, col))
end

local function is_scalar_bit_track(track)
  return track.width == 1 and track.var_type ~= "Real" and track.var_type ~= "String"
end

local function render_1bit_cells(cells)
  local chars = {}
  local hls = {}
  local prev_end = nil
  for i, c in ipairs(cells) do
    local ch, hl_group
    local changed = (c.start_val ~= c.end_val) or (prev_end ~= nil and prev_end ~= c.end_val)
    if c.transitions and c.transitions >= 2 then
      ch = "▒"
      hl_group = "VimwaveGlitch"
    elseif c.kind == "undef" then
      ch = "╳"
      hl_group = "VimwaveUndef"
    elseif c.kind == "high_imp" then
      ch = "┄"
      hl_group = "VimwaveHighImp"
    elseif changed then
      if c.end_val == "1" then
        ch = "╱"
      elseif c.end_val == "0" then
        ch = "╲"
      else
        ch = "╳"
      end
      hl_group = KIND_HL[c.kind] or "VimwaveNormal"
    else
      if c.end_val == "1" then
        ch = "▔"
      elseif c.end_val == "0" then
        ch = "▁"
      else
        ch = "─"
      end
      hl_group = KIND_HL[c.kind] or "VimwaveNormal"
    end
    chars[i] = ch
    hls[i] = hl_group
    prev_end = c.end_val
  end
  return chars, hls
end

local function render_bus_cells(cells)
  local n = #cells
  local chars = {}
  local hls = {}
  local i = 1
  while i <= n do
    local c = cells[i]
    if c.transitions and c.transitions >= 2 then
      chars[i] = "▒"
      hls[i] = "VimwaveGlitch"
      i = i + 1
    else
      local run_start = i
      local val = c.display
      local hl_group = KIND_HL[c.kind] or "VimwaveNormal"
      i = i + 1
      while i <= n do
        local nc = cells[i]
        if (nc.transitions and nc.transitions >= 2) or nc.display ~= val or nc.start_val ~= nc.end_val then
          break
        end
        i = i + 1
      end
      local run_len = i - run_start
      if run_len == 1 then
        chars[run_start] = "╳"
        hls[run_start] = hl_group
      else
        chars[run_start] = run_start == 1 and "═" or "╳"
        hls[run_start] = hl_group
        local avail = run_len - 1
        local label_chars = {}
        local val_len = vim.fn.strchars(val)
        if val_len <= avail then
          for k = 0, val_len - 1 do
            table.insert(label_chars, vim.fn.strcharpart(val, k, 1))
          end
        elseif avail >= 2 then
          for k = 0, avail - 2 do
            table.insert(label_chars, vim.fn.strcharpart(val, k, 1))
          end
          table.insert(label_chars, "…")
        end
        for k = 1, avail do
          local idx = run_start + k
          if k <= #label_chars then
            chars[idx] = label_chars[k]
          else
            chars[idx] = "═"
          end
          hls[idx] = hl_group
        end
      end
    end
  end
  return chars, hls
end

--- Appends coalesced highlight spans for a track's waveform cells (cuts extmark calls ~10-20x).
local function push_coalesced_cell_hls(highlights, row, start_byte, chars, cell_hls, cursor_col, marker_col)
  local byte_pos = start_byte
  local span_start = nil
  local span_hl = nil

  for col_i = 1, #chars do
    local ch_len = #chars[col_i]
    local hl_group = cell_hls[col_i]
    if cursor_col ~= nil and (col_i - 1) == cursor_col then
      hl_group = "VimwaveCursor"
    elseif marker_col ~= nil and (col_i - 1) == marker_col then
      hl_group = "VimwaveMarker"
    end

    if hl_group ~= span_hl then
      if span_hl ~= nil then
        table.insert(highlights, { row, span_start, byte_pos, span_hl })
      end
      span_start = byte_pos
      span_hl = hl_group
    end
    byte_pos = byte_pos + ch_len
  end
  if span_hl ~= nil then
    table.insert(highlights, { row, span_start, byte_pos, span_hl })
  end
end

local function elapsed(samples, rate)
  local seconds = samples / rate
  if seconds == 0 then return "0 s" end
  if seconds < 1e-6 then return string.format("%.2f ns", seconds * 1e9) end
  if seconds < 1e-3 then return string.format("%.2f us", seconds * 1e6) end
  if seconds < 1 then return string.format("%.3f ms", seconds * 1e3) end
  return string.format("%.6f s", seconds)
end

-- A label is never partly printed: a clipped hex value could look like a different byte.
local function transactions(view, prefix_w, lines, highlights, cursor, marker)
  local decoded = view.decoded
  local name = view.decoder[1]:upper()
  local current = decoded.current and decoded.current.label or "-"
  local prefix = pad_right(" " .. name .. "  " .. current, prefix_w - 1) .. "│"
  local chars, groups = {}, {}
  for i = 1, view.wave_cols do chars[i], groups[i] = " ", "Comment" end
  local function col(t)
    t = math.max(view.t_start, math.min(t, view.t_end))
    return 1 + time_to_col(t, view.t_start, view.t_end, view.wave_cols)
  end
  for i, event in ipairs(decoded.events) do
    local first, last = col(event.start), col(event["end"])
    local following = decoded.events[i + 1]
    if following then last = math.min(last, col(following.start) - 1) end
    local group = event.error and "VimwaveError" or "VimwaveEvent"
    local label = event.label
    local width = last - first + 1
    local offset = first + math.floor((width - #label) / 2)
    for j = first, last do chars[j], groups[j] = "─", group end
    if #label <= width then
      for j = 1, #label do chars[offset + j - 1] = label:sub(j, j) end
    elseif width > 0 then
      chars[first] = event.error and "!" or "◆"
    end
  end
  local row = #lines
  table.insert(lines, prefix .. table.concat(chars))
  table.insert(highlights, { row, 0, #prefix, decoded.current and decoded.current.error and "VimwaveError" or "VimwaveLabel" })
  push_coalesced_cell_hls(highlights, row, #prefix, chars, groups, cursor, marker)
end

--- Renders header, ruler, and all signal tracks into `buf`.
function M.draw(buf, view)
  M.setup_highlights()

  local label_w = view.label_width or 20
  local val_w = view.val_width or 14
  local prefix_w = label_w + 1 + val_w + 1
  local wave_cols = view.wave_cols

  local lines = {}
  local highlights = {}

  -- Header line 1: file, timescale, window, cursor, measurement
  local fname = vim.fn.fnamemodify(view.meta.path, ":t")
  local hdr1 = string.format(
    " vimwave │ %s (%s) │ win [%d..%d] │ T=%d",
    fname,
    view.meta.timescale,
    view.t_start,
    view.t_end,
    view.cursor_t
  )
  local rate = view.meta.sample_rate_hz
  if rate then
    hdr1 = string.format(" T=%d (%s) │ %.9g MS/s", view.cursor_t, elapsed(view.cursor_t, rate), rate / 1e6)
  end
  if view.marker_t ~= nil and view.measure then
    hdr1 = hdr1 .. string.format(" │ M=%d Δt=%s", view.marker_t, view.measure.delta_str)
    if not rate and view.measure.freq_str ~= nil and view.measure.freq_str ~= vim.NIL then
      hdr1 = hdr1 .. string.format(" (%s)", view.measure.freq_str)
    end
    if view.measure.clock_cycles ~= nil and view.measure.clock_cycles ~= vim.NIL then
      hdr1 = hdr1 .. string.format(" [%d clk]", view.measure.clock_cycles)
    end
  end
  local sel_track = view.tracks and view.tracks[view.selected_idx]
  if rate then
    hdr1 = hdr1 .. string.format(" │ #%d..%d │ %s", view.t_start, view.t_end, fname)
  elseif sel_track then
    hdr1 = hdr1 .. string.format(" │ fmt=%s", sel_track.format or "hex")
  end
  table.insert(lines, hdr1)
  table.insert(highlights, { 0, 0, #hdr1, "VimwaveHeader" })

  -- Header line 2: keymap bar
  local hdr2 = " h/l:step H/L:pan +/-:zoom zf:fit 0/$/g:goto w/b:edge m:mark c:clk r/f:fmt a:tree /:find d:del gd:rtl s:ext R:reload q:quit"
  if rate then
    hdr2 = " w/b:edge e/W:fall/rise m:mark zm:fit marks zf:all c:clock +/-:zoom g:sample q:quit"
  else
    hdr2 = hdr2:gsub("zf:fit", "zf:all zm:marks")
  end
  if view.decoded then
    local d = view.decoded
    hdr2 = string.format(" %d/%d events  %d faults │ [t ]t:event  [x ]x:fault │ %s",
      d.visible, d.total, d.errors, table.concat(view.decoder, " "))
  end
  table.insert(lines, hdr2)
  table.insert(highlights, { 1, 0, #hdr2, "Comment" })

  if view.comparison then
    local rows, color = require("vimwave.compare").rows(view.comparison)
    for i, row in ipairs(rows) do
      table.insert(highlights, { #lines, 0, #row, i == 1 and color or "VimwaveLabel" })
      table.insert(lines, row)
    end
  end

  -- Time ruler
  local ruler_prefix = string.rep(" ", prefix_w)
  local ruler_chars = {}
  for c = 1, wave_cols do
    ruler_chars[c] = "─"
  end
  local cursor_col = time_to_col(view.cursor_t, view.t_start, view.t_end, wave_cols)
  local marker_col = view.marker_t and time_to_col(view.marker_t, view.t_start, view.t_end, wave_cols) or nil
  if rate then
    ruler_prefix = pad_right("Probe", label_w) .. " " .. pad_right(val_w >= 10 and "V    edges" or "V", val_w) .. "│"
    local span = view.t_end - view.t_start
    local divisions = math.min(4, math.floor(wave_cols / 16), span)
    for i = 0, divisions - 1 do
      local offset = math.floor(i * span / divisions)
      local col = time_to_col(view.t_start + offset, view.t_start, view.t_end, wave_cols)
      local label = i == 0 and elapsed(view.t_start, rate) or "+" .. elapsed(offset, rate)
      local last = math.floor((i + 1) * wave_cols / divisions) - 1
      local start = col + 1
      -- Don't let M or the cursor overwrite digits in a time label.
      local marks = { marker_col or -1, cursor_col or -1 }
      table.sort(marks)
      for _, mark in ipairs(marks) do
        if mark >= start and mark < start + #label then start = mark + 2 end
      end
      ruler_chars[col + 1] = "┬"
      if start + #label <= last then
        for j = 1, #label do ruler_chars[start + j] = label:sub(j, j) end
      end
    end
  end
  if marker_col ~= nil then
    ruler_chars[marker_col + 1] = "M"
  end
  if cursor_col ~= nil then
    ruler_chars[cursor_col + 1] = "▼"
  end
  table.insert(lines, ruler_prefix .. table.concat(ruler_chars))

  if view.decoded then transactions(view, prefix_w, lines, highlights, cursor_col, marker_col) end
  local header_lines = #lines

  local val_by_id = {}
  if view.cursor_values then
    for _, v in ipairs(view.cursor_values) do
      val_by_id[v.id] = v
    end
  end

  if #view.tracks == 0 then
    local empty_msg = " (no signals watched — press 'a' for scope tree or '/' to search)"
    table.insert(lines, empty_msg)
    table.insert(highlights, { header_lines, 0, #empty_msg, "Comment" })
  end

  -- Disambiguate colliding leaf names across sibling instances (e.g. u_bid_lane.cur_pos vs u_ask_lane.cur_pos)
  local name_counts = {}
  for _, tr in ipairs(view.tracks) do
    name_counts[tr.name] = (name_counts[tr.name] or 0) + 1
  end
  local function display_label(track)
    if (name_counts[track.name] or 0) <= 1 or not track.full_name then
      return track.name
    end
    -- Include shortest distinguishing scope suffix (parent.leaf, expanding if needed)
    local segs = vim.split(track.full_name, ".", { plain = true })
    if #segs <= 1 then
      return track.name
    end
    for depth = 2, #segs do
      local tail = table.concat(segs, ".", #segs - depth + 1, #segs)
      local unique = true
      for _, other in ipairs(view.tracks) do
        if other.id ~= track.id and other.full_name then
          local o_segs = vim.split(other.full_name, ".", { plain = true })
          local o_tail = table.concat(o_segs, ".", math.max(1, #o_segs - depth + 1), #o_segs)
          if o_tail == tail then
            unique = false
            break
          end
        end
      end
      if unique then
        return tail
      end
    end
    return track.full_name
  end

  for idx, track in ipairs(view.tracks) do
    local row = header_lines + idx - 1
    local is_sel = (idx == view.selected_idx)
    local is_clk = (view.clock_id == track.id)
    local tag = is_sel and ">" or " "
    local clk_mark = is_clk and "@" or " "
    local name_str = tag .. clk_mark .. display_label(track)
    if track.width > 1 then
      name_str = name_str .. string.format("[%d:0]", track.width - 1)
    end
    local label_col = pad_right(name_str, label_w)

    local sample = val_by_id[track.id]
    local val_str = sample and sample.display or ""
    if rate and val_w >= 10 then
      local edges = 0
      for _, cell in ipairs(track.cells) do edges = edges + cell.transitions end
      val_str = string.format("%s %8d", sample and sample.bin or "?", edges)
    end
    local val_col = pad_right(val_str, val_w)

    local chars, cell_hls
    if is_scalar_bit_track(track) then
      chars, cell_hls = render_1bit_cells(track.cells)
    else
      chars, cell_hls = render_bus_cells(track.cells)
    end

    local prefix = label_col .. " " .. val_col .. "│"
    table.insert(lines, prefix .. table.concat(chars))

    table.insert(highlights, { row, 0, #label_col, is_sel and "VimwaveLabelSelected" or "VimwaveLabel" })
    local val_start = #label_col + 1
    local val_hl = (sample and KIND_HL[sample.kind]) or "VimwaveValue"
    table.insert(highlights, { row, val_start, val_start + #val_col, val_hl })

    push_coalesced_cell_hls(highlights, row, #prefix, chars, cell_hls, cursor_col, marker_col)
  end

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false

  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, h in ipairs(highlights) do
    pcall(vim.api.nvim_buf_set_extmark, buf, ns, h[1], h[2], {
      end_col = h[3],
      hl_group = h[4],
      priority = 100,
    })
  end

  return {
    header_lines = header_lines,
    label_width = label_w,
    wave_cols = wave_cols,
  }
end

return M
