local global = _G
local MPZoo = module(...)
-- Development bootstrap: all logic lives in loose files so the pack never needs rebuilding.
local ok, err = global.pcall(global.dofile, "H:\\Planete zoo 2\\mod_test\\dev\\boot.lua")
MPZoo.bBootOk = ok
MPZoo.sBootError = err
