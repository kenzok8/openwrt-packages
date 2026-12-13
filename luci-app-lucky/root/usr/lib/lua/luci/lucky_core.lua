-- SPDX-License-Identifier: Apache-2.0
local fs, n, json = require "nixio.fs", require "nixio", require "luci.jsonc"
local M, BIN = {}, "/usr/bin/lucky"
local INFO_CACHE = "/tmp/lucky_core_info"
local BASE_CACHE = "/tmp/lucky_base_info"
local LIMIT = 128 * 1024 * 1024
local function must(v, msg) if not v then error(msg, 0) end return v end
local function quote(v) return "'" .. v:gsub("'", "'\\''") .. "'" end
function M.supports_local_control(version)
 if type(version) ~= "string" then return false end
 local major, minor, patch = version:match("^v?(%d+)%.(%d+)%.(%d+)$")
 -- Unrecognized/development builds keep the established offline save path.
 return major ~= nil and (tonumber(major) > 3 or (tonumber(major) == 3 and tonumber(minor) >= 4))
end
local function read(path, limit)
 local f = must(io.open(path, "rb"), "Cannot read core file")
 local s = f:read(limit or "*a"); f:close(); return s
end
local function write(path, data)
 local f = must(io.open(path, "wb"), "Cannot write core workspace")
 must(f:write(data), "Cannot write core workspace"); must(f:close(), "Cannot close core workspace")
end
local function root_managed(st)
 return st and st.uid == 0 and st.modestr:sub(5, 5) == "-" and st.modestr:sub(8, 8) == "-"
end
local function safe_target(allow_parent_links)
 -- Validate each directory on both sides of a link before executing the core
 -- as root. Checking only the resolved endpoint would miss writable ancestors.
 local links = 0
 local function directory(parent, path)
  if path:sub(1, 1) == "/" then parent = "" end
  for part in path:gmatch("[^/]+") do
   if part == ".." then
    parent = parent:match("^(.*)/[^/]+$") or ""
   elseif part ~= "." then
    local next_path = parent .. "/" .. part
    local st = fs.lstat(next_path)
    local err = "Unsafe core parent directory: " .. next_path
    if allow_parent_links and st and st.type == "lnk" and st.uid == 0 then
     links = links + 1
     must(links <= 40, err)
     parent = directory(parent, must(fs.readlink(next_path), err))
    else
     must(root_managed(st) and st.type == "dir", err)
     parent = next_path
    end
   end
  end
  return parent
 end
 must(root_managed(fs.lstat("/")), "Unsafe core parent directory: /")
 directory("", "/usr/bin")
 local s = fs.lstat(BIN)
 must(not s or (s.type == "reg" and s.nlink == 1), "Core must be a regular file, not a link")
 if allow_parent_links then must(not s or root_managed(s), "Unsafe core file permissions: " .. BIN) end
 return s
end
local function elf(path)
 local s = must(read(path, 64), "Empty core file")
 must(#s >= 52 and s:sub(1, 4) == "\127ELF" and (s:byte(5) == 1 or s:byte(5) == 2), "Core is not a Linux ELF executable")
 local host = read("/bin/busybox", 64)
 must(s:sub(5, 6) == host:sub(5, 6) and s:sub(19, 20) == host:sub(19, 20), "Core architecture does not match this system")
 local kind = s:byte(6) == 1 and s:byte(17) or s:byte(18)
 must(kind == 2 or kind == 3, "Core ELF is not executable")
end
-- Old OpenWrt has no timeout applet. Bound child runtime and output ourselves.
local function execute(command, output, work, seconds, blocks)
 local pid = must(n.fork(), "Cannot start core validation")
 if pid == 0 then
  n.setsid()
  n.exec("/bin/sh", "-c", "umask 077; ulimit -c 0; ulimit -f " .. blocks .. "; cd " .. quote(work) .. " && exec " .. command .. " >" .. quote(output) .. " 2>/dev/null")
  os.exit(127)
 end
 for _ = 1, seconds * 10 do
  local done, state, code = n.waitpid(pid, "nohang")
  if done == pid then return state == "exited" and code == 0 end
  n.nanosleep(0, 100000000)
 end
 n.kill(-pid, 9); n.kill(pid, 9); n.waitpid(pid)
 return false
end
local function digest(path)
 local f = must(io.open(path, "rb"), "Cannot read core fingerprint")
 local crc, size = 0, 0
 while true do local b = f:read(65536); if not b then break end; crc = n.bin.crc32(b, crc); size = size + #b end
 f:close(); return tostring(size) .. ":" .. tostring(crc)
end
local function name(s)
 s = s:gsub("%z.*$", "")
 while s:sub(1, 2) == "./" do s = s:sub(3) end
 must(s ~= "" and not s:find("[%z\1-\31\127\\:]") and s:sub(1, 1) ~= "/", "Unsafe archive path")
 for part in s:gmatch("[^/]+") do must(part ~= "." and part ~= "..", "Unsafe archive path") end
 return s
end
local function oct(s)
 s = s:gsub("%z.*$", ""):match("^%s*(.-)%s*$")
 must(s == "" or s:match("^[0-7]+$"), "Unsupported tar number")
 return s == "" and 0 or tonumber(s, 8)
end
local function unpack_core(work)
 local input, tar, output = work .. "/core.tar.gz", work .. "/core.tar", work .. "/candidate"
 local st = fs.lstat(input)
 must(st and st.type == "reg" and st.nlink == 1 and st.size <= 64 * 1024 * 1024, "Upload must be a tar.gz file no larger than 64 MiB")
 local gz = must(io.open(input, "rb"), "Cannot read gzip size")
 gz:seek("end", -4); local tail = gz:read(4); gz:close()
 must(tail and #tail == 4, "Truncated gzip archive")
 local expanded = tail:byte(1) + tail:byte(2) * 256 + tail:byte(3) * 65536 + tail:byte(4) * 16777216
 must(expanded >= 1024 and expanded <= LIMIT, "Expanded archive must be no larger than 128 MiB")
 local free = must(fs.statvfs(work), "Cannot check workspace space")
 must(free.bavail * free.frsize >= expanded * 2 + 1048576, "Not enough temporary space to validate core")
 must(execute("/bin/busybox gzip -dc " .. quote(input), tar, work, 60, math.ceil(expanded / 512)), "Invalid, oversized or damaged gzip archive")
 must(fs.stat(tar).size == expanded, "Gzip size mismatch or concatenated archives")
 must(fs.unlink(input), "Cannot release uploaded archive")
 local f = must(io.open(tar, "rb"), "Cannot read tar archive")
 local out, found, entries, pending = nil, false, 0, nil
 local ok, err = pcall(function()
  while true do
   local h = f:read(512)
   must(h and #h == 512, "Truncated tar archive")
   if h == string.rep("\0", 512) then
    must(f:read(512) == h, "Incomplete tar end marker")
    while true do local b = f:read(65536); if not b then break end; must(not b:find("[^%z]"), "Unexpected data after tar archive") end
    must(not pending, "Orphan tar metadata"); break
   end
   entries = entries + 1; must(entries <= 1000, "Too many tar entries")
   local sum = 256
   for i = 1, 512 do if i < 149 or i > 156 then sum = sum + h:byte(i) end end
   must(oct(h:sub(149, 156)) == sum, "Tar header checksum mismatch")
   local file = h:sub(1, 100):gsub("%z.*$", "")
   local prefix = h:sub(346, 500):gsub("%z.*$", "")
   if prefix ~= "" then file = prefix .. "/" .. file end
   file = name(file)
   local size, kind = oct(h:sub(125, 136)), h:sub(157, 157)
   must(size <= LIMIT, "Tar entry too large")
   if kind == "x" then
    must(not pending and size <= 65536, "Unsupported tar metadata")
    local data = f:read(size); must(data and #data == size, "Truncated tar metadata")
    pending = {}
    local offset = 1
    while offset <= #data do
     local len = tonumber(data:sub(offset):match("^(%d+) "))
     must(len and len > 3 and offset + len - 1 <= #data, "Invalid PAX metadata")
     local record = data:sub(offset, offset + len - 1)
     local k, v = record:match("^%d+ ([^=]+)=(.*)\n$")
     must(k and k ~= "size" and k ~= "linkpath", "Unsupported PAX metadata")
     if k == "path" then pending.path = name(v) end
     offset = offset + len
    end
   else
    if pending then file = pending.path or file; pending = nil end
    must(kind == "0" or kind == "\0" or kind == "5", "Links and special tar entries are not supported")
    if kind == "5" then must(size == 0, "Invalid tar directory") end
    if file == "lucky" then
     must(not found and kind ~= "5" and size >= 52, "Archive must contain one regular lucky executable at its root")
     found = true; out = must(io.open(output, "wb"), "Cannot extract core")
    end
    local remaining = size
    while remaining > 0 do
     local b = f:read(math.min(65536, remaining)); must(b and #b > 0, "Truncated tar entry")
     if out then must(out:write(b), "Cannot write core (disk full)") end
     remaining = remaining - #b
    end
    if out then must(out:close(), "Cannot close extracted core"); out = nil end
   end
   local padding = (512 - size % 512) % 512
   must(padding == 0 or #(f:read(padding) or "") == padding, "Truncated tar padding")
  end
  must(found, "No root lucky executable found in archive")
 end)
 if out then out:close() end
 f:close(); fs.unlink(tar)
 must(ok, err)
 elf(output); must(fs.chmod(output, "700"), "Cannot make candidate executable")
 return output
end
local function query(path, work, args)
 local limit = args[1] == "-info" and 16384 or 131072
 local help = args[1] == "-help"
 -- Packed executables may write their unpacked image to a memfd. RLIMIT_FSIZE
 -- limits those internal writes too; cap only stdout, through a bounded pipe.
 local input, output = n.pipe()
 must(input and output, "Cannot create core validation pipe")
 if not input:setblocking(false) then input:close(); output:close(); error("Cannot configure core validation pipe", 0) end
 local pid = n.fork()
 if not pid then input:close(); output:close(); error("Cannot start core validation", 0) end
 if pid == 0 then
  input:close(); n.setsid()
  if not n.dup(output, n.stdout) then os.exit(127) end
  output:close()
  local command = quote(path)
  for _, arg in ipairs(args) do command = command .. " " .. quote(arg) end
  n.exec("/bin/sh", "-c", "umask 077; ulimit -c 0; cd " .. quote(work) .. " && exec " .. command ..
    (help and " </dev/null 2>&1" or " </dev/null 2>/dev/null"))
  os.exit(127)
 end
 output:close()
 local data, reaped, state, code = "", false, nil, nil
 local ok, err = pcall(function()
  for _ = 1, 150 do
   while true do
    local chunk, why = input:read(4096)
    if not chunk then must(why == 11 or why == 4, "Cannot read core query response"); break end
    if #chunk == 0 then break end
    must(#data + #chunk <= limit, "Core query response is too large")
    data = data .. chunk
   end
   if reaped then
    must(state == "exited" and code == 0, "Core query failed (" .. tostring(state) .. ": " .. tostring(code) .. ")")
    return
   end
   local done
   done, state, code = n.waitpid(pid, "nohang")
   reaped = done == pid
   if not reaped then n.nanosleep(0, 100000000) end
  end
  error("Core query timed out", 0)
 end)
 input:close()
 if not reaped then n.kill(-pid, 9); n.kill(pid, 9); n.waitpid(pid) end
 must(ok, err)
 if help then return data end
 local value = json.parse(data)
 if not value and args[1] == "-baseConfInfo" then
  -- 2.x may print an initialization notice before the JSON object. Accept
  -- only a complete trailing object; never cache the notice or its contents.
  local tail = data:match("\n(%s*{.*})%s*$")
  if tail then value = json.parse(tail) end
 end
 return value
end
local function probe(path, work)
 local info = query(path, work, { "-info" })
 must(type(info) == "table" and type(info.Version) == "string" and #info.Version > 0 and #info.Version <= 100, "Not a supported Lucky core (-info failed)")
 return info.Version, type(info.Date) == "string" and info.Date:sub(1, 100) or "-"
end
local function available_memory()
 local mem = read("/proc/meminfo", 8192)
 return tonumber(mem:match("MemAvailable:%s*(%d+)")) or tonumber(mem:match("MemFree:%s*(%d+)")) or 0
end
-- Metadata is a cheap cache key, not an integrity check. Keep upload validation
-- and the rule editor's version/fingerprint checks independent of this cache.
local function info_key(st)
 if not st or st.type ~= "reg" then return nil end
 local parts = {}
 for _, field in ipairs({ "dev", "ino", "size", "mtime", "ctime" }) do
  if type(st[field]) ~= "number" then return nil end
  parts[#parts + 1] = tostring(st[field])
 end
 return table.concat(parts, ":")
end
local function read_cache(path, key, limit)
 local cache = fs.lstat(path)
 if not key or not cache or cache.type ~= "reg" or cache.uid ~= 0 or cache.nlink ~= 1 or cache.modedec ~= 600 or cache.size > limit then return nil end
 local ok, value = pcall(function() return json.parse(read(path, limit + 1)) end)
 if not ok or type(value) ~= "table" or value.schema ~= 1 or value.fingerprint ~= key then return nil end
 return value
end
local function cached_info(st)
 local value = read_cache(INFO_CACHE, info_key(st), 4096)
 if not value then return nil end
 local info = value.info
 if type(info) ~= "table" or type(info.Version) ~= "string" or #info.Version == 0 or #info.Version > 100 or
    type(info.Date) ~= "string" or #info.Date > 100 then return nil end
 return { Version = info.Version, Date = info.Date }
end
local function save_cache(work, path, key, field, value)
 -- The caller holds the maintenance lock; work is a private root-owned /tmp
 -- directory. Rename publishes a whole file and never follows a cache symlink.
 local temp = work .. "/" .. field .. "-info.tmp"
 local ok = pcall(function()
  write(temp, json.stringify({ schema = 1, fingerprint = key, [field] = value }) .. "\n")
  must(fs.chmod(temp, "600"), "Cannot protect core information cache")
  must(fs.rename(temp, path), "Cannot publish core information cache")
 end)
 if not ok then fs.unlink(temp) end
 -- A full/unwritable /tmp must not hide successfully queried information.
end
local function base_directory()
 -- Modern JS-only installations need not ship the Lua UCI bindings.
 local pipe = must(io.popen("/sbin/uci -q get 'lucky.@lucky[0].configdir'", "r"), "Cannot read configuration directory")
 local dir = pipe:read("*a"):gsub("\n$", "")
 pipe:close()
 if dir == "" then dir = "/etc/config/lucky.daji" end
 must(type(dir) == "string" and #dir <= 4096 and dir:sub(1, 1) == "/" and dir:sub(1, 2) ~= "//" and not dir:find("[%z\1-\31\127]"), "Lucky config directory is unsafe")
 dir = dir:gsub("/+$", "")
 must(dir ~= "", "Lucky config directory is unsafe")
 for part in dir:gmatch("[^/]+") do must(part ~= "." and part ~= "..", "Lucky config directory is unsafe") end
 for _, system in ipairs({ "/proc", "/sys", "/dev", "/run" }) do
  must(dir ~= system and dir:sub(1, #system + 1) ~= system .. "/", "Lucky config directory is unsafe")
 end
 -- A selected directory may be a mount point, never a redirected filesystem path.
 local current = ""
 for part in dir:gmatch("[^/]+") do
  current = current .. "/" .. part
  local s = fs.lstat(current)
  must(not s or s.type == "dir", "Lucky config directory is unsafe")
 end
 return dir
end
-- Access-setting writes modify files in place, so existing mount points and
-- protected directories remain valid. Directory replacement has its own policy.
M.config_directory = base_directory
-- Keep the snapshot and the cache key paired: never combine an old
-- administrator file with a new base configuration during an atomic save.
local function base_file(dir, name, limit, optional)
 local path = dir .. "/" .. name
 local file, code = fs.lstat(path)
 if optional and not file and code == 2 then return { key = "absent" } end
 local stamp = info_key(file)
 if not stamp or not root_managed(file) or file.nlink ~= 1 or file.size < 1 or file.size > limit or
    (optional and file.modedec ~= 600) then return nil end
 local data = read(path, limit + 1)
 local after = fs.lstat(path)
 if not data or #data ~= file.size or info_key(after) ~= stamp or after.nlink ~= 1 then return nil end
 return { key = stamp .. ":" .. tostring(n.bin.crc32(data)), bytes = data }
end
local function base_key(st, dir)
 local core = info_key(st)
 local directory = fs.lstat(dir)
 if not core or not root_managed(directory) or directory.type ~= "dir" or fs.lstat(dir .. "/.admin.commit") then return nil end
 local base = base_file(dir, "lucky_base.lkcf", 1024 * 1024)
 local admin = base_file(dir, "admin.toml", 1024 * 1024, true)
 if not base or not admin or fs.lstat(dir .. "/.admin.commit") then return nil end
 if not admin.bytes and require("luci.lucky_archive").admin_recovery_pending(dir) then return nil end
 return json.stringify({ core, dir, base.key, admin.key }), base.bytes, admin.bytes
end
local function protect_snapshot(path, data)
 write(path, data)
 must(fs.chmod(path, "600"), "Cannot protect configuration snapshot")
end
local function assert_admin_snapshot(binary, work, directory)
 local status = query(binary, work, { "-adminCheck", "-cd", directory })
 must(type(status) == "table" and status.valid == true and type(status.passwordLogin) == "boolean",
      "The core cannot read this administrator configuration")
 return status
end
local function base_fields(value)
 local conf = type(value) == "table" and value.BaseConfigure
 if type(conf) ~= "table" then return nil end
 local port = tonumber(conf.AdminWebListenPort)
 local safe = conf.SafeURL == nil and "" or conf.SafeURL
 if not port or port ~= math.floor(port) or port < 1 or port > 65535 or type(safe) ~= "string" or #safe > 4096 then return nil end
 if conf.AllowInternetaccess ~= nil and type(conf.AllowInternetaccess) ~= "boolean" then return nil end
 -- Do not persist other fields returned by old cores (passwords, tokens, etc.).
 local base = { BaseConfigure = { AdminWebListenPort = port, SafeURL = safe, AllowInternetaccess = conf.AllowInternetaccess } }
 if type(value.passwordLogin) == "boolean" then base.passwordLogin = value.passwordLogin end
 return base
end

-- Only a positively identified old binary and an intact old projection may
-- use the legacy ZIP format. Never infer support from an unsuccessful probe.
function M.verify_legacy_base(work, dir, remove)
 local archive = require "luci.lucky_archive"
 local rejected = "Cannot confirm a legacy configuration. Restore admin.toml or complete migration before continuing"
 local binary = info_key(safe_target(true))
 must(binary and not archive.admin_recovery_pending(dir, true) and not fs.lstat(dir .. "/admin.toml"), rejected)
 local help = query(BIN, work, { "-help" })
 must(type(help) == "string", rejected)
 local options = {}
 for line in help:gmatch("[^\r\n]+") do
  local name = (line .. " "):match("^%s*%-([%w_]+)%s")
  if name then options[name] = true end
 end
 must(options.baseConfInfo and options.setconf and not options.adminCheck and not options.adminBackupBase
      and not options.adminExportLegacy and not options.adminHash and not options.rebuildAdminFile
      and not options.rRestoreAdminFile, rejected)
 local base = must(base_file(dir, "lucky_base.lkcf", 1024 * 1024), rejected)
 local snapshot = work .. "/legacy-query"
 must(fs.mkdir(snapshot, "700"), "Cannot create legacy configuration snapshot")
 local ok, value = pcall(function()
  protect_snapshot(snapshot .. "/lucky_base.lkcf", base.bytes)
  local response = query(BIN, work, { "-baseConfInfo", "-cd", snapshot })
  must(not fs.lstat(snapshot .. "/admin.toml") and not archive.admin_recovery_pending(snapshot, true), rejected)
  return response
 end)
 remove(snapshot)
 local conf = ok and base_fields(value) and value.BaseConfigure
 must(conf and type(conf.AdminWebListenPort) == "number" and type(conf.SafeURL) == "string" and
      type(conf.AllowInternetaccess) == "boolean", rejected)
 local current = base_file(dir, "lucky_base.lkcf", 1024 * 1024)
 must(current and current.bytes == base.bytes and current.key == base.key and not archive.admin_recovery_pending(dir, true)
      and not fs.lstat(dir .. "/admin.toml") and info_key(safe_target(true)) == binary, rejected)
 return base.bytes
end
local function cached_base(st)
 local value = read_cache(BASE_CACHE, base_key(st, base_directory()), 16384)
 return value and base_fields(value.base) or nil
end
function M.invalidate_base()
 local removed, code = fs.unlink(BASE_CACHE)
 -- Another configuration save may already have removed it (ENOENT).
 must(removed or code == 2, "Cannot invalidate base configuration cache")
 return {}
end

-- A normal status refresh only inspects metadata. Read the secret solely for
-- the write-authorized, argument-free helper, never for a status cache.
local function setup_source()
 local dir = base_directory()
 local parent = fs.lstat(dir)
 local base = fs.lstat(dir .. "/lucky_base.lkcf")
 if not root_managed(parent) or parent.type ~= "dir" or not info_key(base) or
    not root_managed(base) or base.nlink ~= 1 or base.size < 128 then return nil end
 for _, name in ipairs({"admin.toml", ".admin.boot", ".admin.commit", ".setup.restore"}) do
  local marker, why = fs.lstat(dir .. "/" .. name)
  if marker or why ~= 2 then return nil end
 end
 local code = fs.lstat(dir .. "/setup.txt")
 if not info_key(code) or code.uid ~= 0 or code.nlink ~= 1 or code.modedec ~= 600 or
    code.size < 32 or code.size > 2048 then return nil end
 return dir, info_key(code)
end

function M.setup_code()
 local unavailable = "Lucky setup code is unavailable"
 local dir, key = setup_source()
 must(dir, unavailable)
 local snapshot = base_file(dir, "setup.txt", 2048, true)
 local data = snapshot and snapshot.bytes
 local header = "Lucky first-time setup\n\nSetup code: "
 local footer = "\n\nEnter this one-time code only in your Lucky setup wizard.\nThe code changes after use or restart. Keep this file private.\n"
 local code = data and data:sub(#header + 1, #header + 32)
 must(code and #code == 32 and code:match("^[0-9a-f]+$") and data == header .. code .. footer, unavailable)
 local current, after = setup_source()
 must(current == dir and key == after, unavailable)
 return { setupCode = code }
end

function M.status()
 local st = fs.lstat(BIN)
 local status = not st and "missing" or (st.type ~= "reg" and "unsafe" or (fs.access(BIN, "x") and "ready" or "permissions"))
 local ok, base
 if status == "ready" then ok, base = pcall(cached_base, st) end
 local checked, pending = pcall(setup_source)
 return { status = status, path = BIN, available_memory_kib = available_memory(), info = status == "ready" and cached_info(st) or nil,
          base = ok and base or nil, setupPending = status == "ready" and checked and pending ~= nil }
end
function M.info(work)
 local st = safe_target(true)
 must(st and fs.access(BIN, "x"), "Lucky core is missing or not executable")
 local info = cached_info(st)
 if info then return info end
 must(available_memory() >= 128 * 1024, "Not enough available memory to check core version; stop Lucky and retry")
 local key = must(info_key(st), "Cannot inspect core metadata")
 local version, date = probe(BIN, work)
 must(info_key(fs.lstat(BIN)) == key, "Core changed during version query; refresh and retry")
 info = { Version = version, Date = date }
 save_cache(work, INFO_CACHE, key, "info", info)
 return info
end
function M.base(work, remove)
 local st = safe_target(true)
 must(st and fs.access(BIN, "x"), "Lucky core is missing or not executable")
 local dir = base_directory()
 local file = fs.lstat(dir .. "/lucky_base.lkcf")
 must(file and file.type == "reg" and file.size > 0, "Base configuration is missing or empty; start Lucky to initialize it, then refresh")
 local key, data, admin = base_key(st, dir)
 must(key, "Cannot safely read base configuration; check its size and permissions, then refresh")
 local cache = read_cache(BASE_CACHE, key, 16384)
 local base = cache and base_fields(cache.base)
 if base then return base end
 must(available_memory() >= 128 * 1024, "Not enough available memory to read base configuration; stop Lucky and retry")
 -- Some 2.x cores rewrite/re-encrypt the base file even on a read. Always
 -- query a private snapshot; viewing an empty directory must not initialize it.
 must(base_key(st, dir) == key, "Configuration changed while reading; refresh and retry")
 local snapshot = work .. "/base-query"
 remove(snapshot)
 must(fs.mkdir(snapshot, "700"), "Cannot create base query workspace")
 local check
 local ok, value = pcall(function()
  protect_snapshot(snapshot .. "/lucky_base.lkcf", data)
  if admin then
   protect_snapshot(snapshot .. "/admin.toml", admin)
   check = assert_admin_snapshot(BIN, work, snapshot)
  end
  return query(BIN, work, { "-baseConfInfo", "-cd", snapshot })
 end)
 remove(snapshot)
 must(ok, value)
 base = must(base_fields(value), "Invalid Lucky base configuration response")
 base.passwordLogin = check and check.passwordLogin
 must(info_key(fs.lstat(BIN)) == info_key(st), "Core changed during configuration query; refresh and retry")
 -- A concurrent writer must not attach an old response to a new file.
 if base_directory() == dir and base_key(st, dir) == key then
  save_cache(work, BASE_CACHE, key, "base", base)
 end
 return base
end
function M.version(work)
 -- Avoid launching another packed core under memory pressure just to enable an editor.
 must(available_memory() >= 192 * 1024, "Not enough available memory to check core version; stop Lucky and retry")
 return probe(BIN, work), digest(BIN)
end
function M.fingerprint() return digest(BIN) end
function M.fix()
 must(safe_target(), "Core is missing; upload a Lucky tar.gz package first")
 elf(BIN); must(fs.chmod(BIN, "755"), "Cannot repair permissions (read-only filesystem?)")
 must(fs.access(BIN, "x"), "Core is still not executable; check filesystem mount permissions")
 return M.status()
end
function M.check(work)
 fs.unlink(work .. "/core-preview")
 safe_target()
 local candidate = unpack_core(work)
 write(work .. "/core-preview", digest(candidate))
 -- Do not execute the candidate while the old service is still running.
 return { bytes = fs.stat(candidate).size, path = BIN }
end
function M.install(work, token, stop, start, running)
 local candidate = work .. "/candidate"
 local st = fs.lstat(candidate)
 must(st and st.type == "reg" and st.nlink == 1, "Check the core archive first")
 must(read(work .. "/core-preview") == digest(candidate), "Core changed; upload and check again")
 elf(candidate); local version, date
 local original = safe_target()
 local free = must(fs.statvfs("/usr/bin"), "Cannot check core disk space")
 must(free.bavail * free.frsize >= st.size + 1048576, "Not enough space to replace core")
 local staged, old = "/usr/bin/.lucky-new-" .. token, "/usr/bin/.lucky-old-" .. token
 must(not fs.lstat(staged) and not fs.lstat(old), "Core staging path already exists")
 local resumed, moved, installed = false, false, false
 local ok, err = pcall(function()
  local src = must(io.open(candidate, "rb"), "Cannot read candidate")
  local dst = io.open(staged, "wb")
  if not dst then src:close(); error("Cannot stage core", 0) end
  local copied, why = pcall(function()
   while true do local b = src:read(65536); if not b then break end; must(dst:write(b), "Cannot stage core (disk full)") end
  end)
  src:close(); local closed = dst:close(); must(copied and closed, why or "Cannot finish core write")
  must(digest(staged) == digest(candidate) and fs.chmod(staged, "755"), "Staged core validation failed")
  resumed = stop()
  safe_target(); must(not running(), "Lucky was started concurrently; replacement cancelled")
  -- One bounded probe, after stopping the old service, on the destination FS.
  version, date = probe(staged, work)
  local dir = base_directory()
  must(not require("luci.lucky_archive").admin_recovery_pending(dir, true),
       "Restore the missing admin.toml before replacing the core")
  if fs.lstat(dir .. "/admin.toml") then
   local key, data, admin = base_key(st, dir)
   must(key and admin, "Cannot verify the administrator configuration before replacing the core")
   local snapshot = work .. "/upgrade-query"
   must(fs.mkdir(snapshot, "700"), "Cannot create the upgrade test directory")
   local checked, status = pcall(function()
    protect_snapshot(snapshot .. "/lucky_base.lkcf", data)
    protect_snapshot(snapshot .. "/admin.toml", admin)
    assert_admin_snapshot(staged, work, snapshot)
   end)
   fs.unlink(snapshot .. "/lucky_base.lkcf"); fs.unlink(snapshot .. "/admin.toml"); fs.rmdir(snapshot)
   must(checked, status)
  end
  must(not running(), "Lucky was started concurrently; replacement cancelled")
  if original then must(fs.rename(BIN, old), "Cannot preserve old core"); moved = true end
  must(fs.rename(staged, BIN), "Cannot install new core"); installed = true
  if resumed then must(start(), "New core failed to start") end
 end)
 if not ok then
  if installed then stop() end
  local rolled = not moved or fs.rename(old, BIN)
  if not original and installed then fs.unlink(BIN) end
  fs.unlink(staged)
  if resumed and rolled and original then
   must(start(), tostring(err) .. "; previous core retained but failed to restart; start it manually")
  end
  must(rolled, "Core rollback failed; previous core retained at " .. old)
  error(err, 0)
 end
 local cleaned = not moved or fs.unlink(old)
 return { version = version, date = date, running = resumed, warning = not cleaned and ("Previous core remains at " .. old) or nil }
end
return M
