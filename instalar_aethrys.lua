-- Instalador de Aetherys para Command Computer e Wireless Pocket Computer.
local ref = "e59d26120e394bb155dd8391ae40101aa4d58548"
local sourceURL = "https://raw.githubusercontent.com/Suiciida/BUILDS-SYNTH/" .. ref .. "/"
local package, launch
if commands then
    package = {
        {"aethrys_effects.lua", "^%-%- Catalogo de efeitos"},
        {"aethrys_encounter.lua", "^%-%- Encounter tools for Aetherys"},
        {"aethrys.lua", "^%-%- [Aa][Ee][Tt][Hh][Rr][Yy][Ss] |"},
    }
    launch = "aethrys"
elseif pocket then
    package = {{"aethrys_pocket.lua", "^%-%- Aetherys | Controle remoto"}}
    launch = "aethrys_pocket"
else
    error("Use um Command Computer ou Wireless Pocket Computer.", 0)
end
if not http then error("A API HTTP precisa estar habilitada no CC:Tweaked.", 0) end

local changes = {}
for _, spec in ipairs(package) do
    local name, signature = spec[1], spec[2]
    local path = "/" .. name
    local response, reason = http.get(sourceURL .. name)
    if not response then error("Falha ao baixar " .. name .. ": " .. tostring(reason), 0) end
    local code, source = response.getResponseCode(), response.readAll()
    response.close()
    if code ~= 200 or not source:match(signature) then error("Download invalido: " .. name, 0) end
    local parsed, syntaxError = load(source, "@" .. name, "t")
    if not parsed then error(syntaxError, 0) end

    local existing
    if fs.exists(path) then
        local file = assert(fs.open(path, "r"))
        existing = file.readAll()
        file.close()
        if not existing:match(signature) then error("Arquivo existente preservado: " .. path, 0) end
    end
    if existing ~= source then
        local temporary = path .. ".installing"
        local backup = existing and (path .. "." .. os.epoch("utc") .. ".bak") or nil
        if fs.exists(temporary) or (backup and fs.exists(backup)) then
            error("Instalacao anterior detectada em " .. path, 0)
        end
        changes[#changes + 1] = {path = path, temp = temporary, backup = backup, source = source}
    end
end

local ok, failure = pcall(function()
    for _, change in ipairs(changes) do
        local file = assert(fs.open(change.temp, "w"))
        change.written = true
        local written, writeError = pcall(file.write, change.source)
        local closed, closeError = pcall(file.close)
        if not written or not closed then error(writeError or closeError, 0) end
    end
    for _, change in ipairs(changes) do
        if change.backup then
            fs.move(change.path, change.backup)
            change.saved = true
        end
        fs.move(change.temp, change.path)
        change.installed = true
    end
end)
if not ok then
    for i = #changes, 1, -1 do
        local change = changes[i]
        if change.installed then fs.delete(change.path) end
        if change.saved then fs.move(change.backup, change.path) end
        if change.written and fs.exists(change.temp) then fs.delete(change.temp) end
    end
    error(failure, 0)
end

print(#changes > 0 and "Aetherys instalado." or "Aetherys ja esta atualizado.")
print("Abra com: " .. launch)
