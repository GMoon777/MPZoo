local global = _G
local MPZoo = module(...)
-- Release bootstrap. The library (mpzoo.dll) sits next to the game's executable and the Lua files in <game>\MPZoo\:
-- the library tells where that folder is, then boot.lua does everything else. Nothing of the game is patched.
local function boot()
  local sDll = "mpzoo.dll"
  local dirLen, sErr = global.package.loadlib(sDll, "mpz_dir_len")
  local dirWord = global.package.loadlib(sDll, "mpz_dir_word")
  if not dirLen or not dirWord then global.error("mpzoo.dll: " .. global.tostring(sErr)) end
  local t, n = {}, dirLen(0)
  for i = 0, (n - 1) // 8 do t[#t + 1] = global.string.pack("<i8", dirWord(i, 0)) end
  global.MPZ_DLL = sDll
  return global.dofile(global.table.concat(t):sub(1, n) .. "boot.lua")
end
local ok, err = global.pcall(boot)
MPZoo.bBootOk = ok
MPZoo.sBootError = err
