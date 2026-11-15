-- Terminal side of the Program Status Protocol (OSC 7501, revision 0.4):
-- https://www.superlogical.com/rex/docs/build/program-status.md
--
-- Programs in a :terminal report what they're doing (working, blocked on the
-- user, done, ...); this keeps those records per terminal buffer, answers the
-- feature query, and exposes a summary for the winbar and statusline.

local M = {}

local STATES = {
  idle = true,
  working = true,
  done = true,
  blocked = true,
  error = true,
}
local KINDS = { permission = true, question = true, auth = true }
local QUERY_REPLY =
  "\27]7501;?:states=idle,working,done,blocked,error:kinds=permission,question,auth\27\\"

local MAX_SEQUENCE = 4096
local MAX_RECORDS = 256
local NOTIFY_INTERVAL_MS = 10000

-- higher wins when picking the record to show
local PRIORITY = { blocked = 5, error = 4, working = 3, done = 2, idle = 1 }

M.display = {
  blocked = { icon = "󰀦", hl = "DiagnosticWarn" },
  error = { icon = "󰅚", hl = "DiagnosticError" },
  working = { icon = "󰔟", hl = "DiagnosticInfo" },
  done = { icon = "󰄬", hl = "DiagnosticOk" },
  idle = { icon = "󰒲", hl = "Comment" },
}

local KIND_LABEL = {
  permission = "needs permission",
  question = "has a question",
  auth = "needs auth",
}

---@class willothy.TermStatus
---@field state "idle"|"working"|"done"|"blocked"|"error"
---@field id string "" for the root record
---@field kind? "permission"|"question"|"auth"
---@field progress? integer
---@field app? string
---@field title? string
---@field msg? string
---@field updated integer

---@type table<integer, table<string, willothy.TermStatus>>
local records = {}
local tick = 0
local last_notified = {}

local function valid_text(s)
  -- C0, DEL and C1 controls are not allowed in decoded text
  return not s:find("[%z\1-\31\127]") and not s:find("\194[\128-\159]")
end

-- bidi overrides/isolates could reorder the rest of the winbar
local function disarm(s)
  return (s:gsub("\226\128[\170-\174]", ""):gsub("\226\129[\166-\169]", ""))
end

local function decode(value, max_encoded, max_decoded)
  if #value > max_encoded then
    return nil
  end
  local padded = value .. string.rep("=", (4 - #value % 4) % 4)
  local ok, text = pcall(vim.base64.decode, padded)
  if not ok or #text > max_decoded or not valid_text(text) then
    return nil
  end
  return disarm(text)
end

local function valid_name(s)
  return #s >= 1 and #s <= 32 and s:match("^[A-Za-z0-9_.+-]+$") ~= nil
end

local function valid_id(id)
  if #id > 128 then
    return false
  end
  local depth = 0
  for segment in vim.gsplit(id, "/", { plain = true }) do
    depth = depth + 1
    if depth > 8 or not valid_name(segment) then
      return false
    end
  end
  return true
end

---@param body string the part after "7501;"
---@return table? report nil if the whole report must be discarded
local function parse(body)
  local fields = {}
  for pair in vim.gsplit(body, ":", { plain = true }) do
    local key, value = pair:match("^%s*([a-z]+)%s*=%s*(.-)%s*$")
    if key and #key <= 16 and value:match("^[A-Za-z0-9_.,+/=-]*$") then
      fields[key] = value
    end
  end

  local state = fields.state
  if not state or not (STATES[state] or state == "clear") then
    return nil
  end

  local id = fields.id or ""
  if id ~= "" and not valid_id(id) then
    return nil
  end

  local report = { state = state, id = id }
  if state == "clear" then
    return report
  end

  if state == "blocked" and KINDS[fields.kind] then
    report.kind = fields.kind
  end
  if (state == "working" or state == "blocked") and fields.progress then
    local n = tonumber(fields.progress:match("^%d+$"))
    if n and n <= 100 then
      report.progress = n
    end
  end
  if fields.app and valid_name(fields.app) then
    report.app = fields.app
  end
  if fields.title then
    report.title = decode(fields.title, 256, 192)
    if not report.title then
      return nil
    end
  end
  if fields.msg then
    report.msg = decode(fields.msg, 2732, 2048)
    if not report.msg then
      return nil
    end
  end
  return report
end

local function is_under(id, ancestor)
  return ancestor == ""
    or id == ancestor
    or id:sub(1, #ancestor + 1) == ancestor .. "/"
end

local function changed(buf)
  vim.api.nvim_exec_autocmds("User", {
    pattern = "TermStatusChanged",
    data = { buf = buf },
  })
  if package.loaded.dropbar then
    pcall(require("dropbar.utils").bar.exec, "update", { buf = buf })
  end
  vim.cmd.redrawstatus({ bang = true })
end

local function visible(buf)
  return #vim.fn.win_findbuf(buf) > 0
end

---@param buf integer
---@param record willothy.TermStatus
local function maybe_notify(buf, record)
  if record.state ~= "blocked" or visible(buf) then
    return
  end
  local key = buf .. ":" .. record.id
  local now = vim.uv.now()
  if last_notified[key] and now - last_notified[key] < NOTIFY_INTERVAL_MS then
    return
  end
  last_notified[key] = now
  local label = M.label(buf, record)
  vim.notify(
    label .. (record.msg and (": " .. record.msg) or ""),
    vim.log.levels.WARN,
    {
      title = "Terminal: "
        .. vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":t"),
    }
  )
end

---@param buf integer
---@param report table
local function apply(buf, report)
  local recs = records[buf] or {}
  records[buf] = recs

  if report.state == "clear" then
    for id in pairs(recs) do
      if is_under(id, report.id) then
        recs[id] = nil
      end
    end
  else
    tick = tick + 1
    report.updated = tick
    recs[report.id] = report

    local count, oldest = 0, nil
    for _, r in pairs(recs) do
      count = count + 1
      if not oldest or r.updated < oldest.updated then
        oldest = r
      end
    end
    if count > MAX_RECORDS and oldest then
      recs[oldest.id] = nil
    end
    maybe_notify(buf, report)
  end
  changed(buf)
end

---@param buf integer
---@param states table<string, boolean>
local function drop(buf, states)
  local recs = records[buf]
  if not recs then
    return
  end
  local any = false
  for id, r in pairs(recs) do
    if states[r.state] then
      recs[id] = nil
      any = true
    end
  end
  if any then
    changed(buf)
  end
end

local function on_request(ev)
  local seq = ev.data.sequence
  if #seq > MAX_SEQUENCE then
    return
  end
  local body = seq:match("^\27%]7501;(.*)$")
  if body then
    if vim.trim(body) == "?" then
      local chan = vim.bo[ev.buf].channel
      if chan and chan > 0 then
        pcall(vim.api.nvim_chan_send, chan, QUERY_REPLY)
      end
      return
    end
    local report = parse(body)
    if report then
      apply(ev.buf, report)
    end
  elseif seq:match("^\27%]133;A") then
    -- a new shell prompt: whatever was running has finished
    drop(ev.buf, { working = true, blocked = true })
  end
end

---The app of a record, inherited from its nearest ancestor that has one.
---@param buf integer
---@param record willothy.TermStatus
---@return string?
function M.app(buf, record)
  local recs = records[buf] or {}
  local id = record.id
  while true do
    local r = recs[id]
    if r and r.app then
      return r.app
    end
    if id == "" then
      return nil
    end
    id = id:match("^(.*)/[^/]*$") or ""
  end
end

---@param buf integer
---@param record willothy.TermStatus
---@return string
function M.label(buf, record)
  local name = record.title or M.app(buf, record) or record.id
  local parts = {}
  if record.progress then
    parts[#parts + 1] = record.progress .. "%"
  end
  if name ~= "" then
    parts[#parts + 1] = name
  end
  local label = table.concat(parts, " ")
  if record.state == "blocked" and record.kind then
    label = (label ~= "" and (label .. ": ") or "") .. KIND_LABEL[record.kind]
  end
  return label
end

---The record to show for a terminal: highest priority, then most recent.
---@param buf integer
---@return willothy.TermStatus?
function M.get(buf)
  local best
  for _, r in pairs(records[buf] or {}) do
    if
      not best
      or PRIORITY[r.state] > PRIORITY[best.state]
      or (
        PRIORITY[r.state] == PRIORITY[best.state]
        and r.updated > best.updated
      )
    then
      best = r
    end
  end
  return best
end

---All records of a terminal.
---@param buf integer
---@return table<string, willothy.TermStatus>
function M.records(buf)
  return records[buf] or {}
end

---Number of terminals whose shown record is in each state.
---@return table<string, integer>
function M.counts()
  local counts = {}
  for buf in pairs(records) do
    local r = M.get(buf)
    if r then
      counts[r.state] = (counts[r.state] or 0) + 1
    end
  end
  return counts
end

function M.setup()
  local group =
    vim.api.nvim_create_augroup("willothy.term_status", { clear = true })

  vim.api.nvim_create_autocmd("TermRequest", {
    group = group,
    callback = on_request,
  })

  -- the terminal's process exited
  vim.api.nvim_create_autocmd("TermClose", {
    group = group,
    callback = function(ev)
      drop(ev.buf, { working = true, blocked = true })
    end,
  })

  -- done and error stay until you've looked at the terminal
  vim.api.nvim_create_autocmd("BufEnter", {
    group = group,
    callback = function(ev)
      if vim.bo[ev.buf].buftype == "terminal" then
        drop(ev.buf, { done = true, error = true })
      end
    end,
  })

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev)
      if records[ev.buf] then
        records[ev.buf] = nil
        changed(ev.buf)
      end
    end,
  })
end

return M
