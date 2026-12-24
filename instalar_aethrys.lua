-- Instalador do painel de Aethrys para CC:Tweaked.
if not commands then error("Use um Command Computer.", 0) end

local destination = "/aethrys.lua"
local temporary = destination .. ".installing"
local source = [====[
-- AETHRYS | Sistema de buffs para Command Computer / Minecraft Java 1.20.1
-- aethrys                          Abre o painel
-- aethrys iniciar [AETHRYS FINALIZADOR]
-- aethrys limpar  [AETHRYS]

if not commands then error("Use um Command Computer.", 0) end

local profilePath = "/aethrys.cfg"
local backupPath = profilePath .. ".bak"

-- Chave, rotulo, valor inicial, limite inferior, limite superior, atributo.
-- Vida e ataque sao bonus somados aos valores do jogador e do equipamento.
local physical = {
    {"health", "Vida extra (coracoes)", 30, 0, 200, "minecraft:generic.max_health"},
    {"attack", "Dano de ataque extra", 7, 0, 100, "minecraft:generic.attack_damage"},
    {"armor", "Armadura extra", 8, 0, 30, "minecraft:generic.armor"},
    {"knockback", "Resist. a empurrao (%)", 55, 0, 100, "minecraft:generic.knockback_resistance"},
}
local magic = {
    {"mana", "Mana maxima extra", 200, 0, 2000, "irons_spellbooks:max_mana"},
    {"power", "Poder magico (%)", 65, 0, 400, "irons_spellbooks:spell_power"},
    {"resist", "Resist. magica (%)", 35, 0, 100, "irons_spellbooks:spell_resist"},
    {"enderPower", "Poder Ender (%)", 25, 0, 400, "irons_spellbooks:ender_spell_power"},
    {"enderResist", "Resist. Ender (%)", 20, 0, 100, "irons_spellbooks:ender_magic_resist"},
    {"eldritchResist", "Resist. Eldritch (%)", 20, 0, 100, "irons_spellbooks:eldritch_magic_resist"},
}
local ritualFields = {
    {"threshold", "Abre com ate (coracoes)", 4, 0.5, 100},
    {"radius", "Alcance da execucao (blocos)", 4, 1, 32},
}

local function validNick(name)
    return type(name) == "string" and #name <= 16 and name:match("^[A-Za-z0-9_]+$")
end

local function validValue(value, field)
    return type(value) == "number" and value >= field[4] and value <= field[5]
end

local function loadProfile()
    local path = fs.exists(profilePath) and profilePath or backupPath
    local data = {}
    if fs.exists(path) then
        local file = assert(fs.open(path, "r"))
        data = textutils.unserialize(file.readAll())
        file.close()
        if type(data) ~= "table" then error("Perfil invalido em " .. path, 0) end
    end
    for _, group in ipairs({physical, magic, ritualFields}) do
        for _, field in ipairs(group) do
            if not validValue(data[field[1]], field) then data[field[1]] = field[3] end
        end
    end
    return data
end

local function saveProfile(profile)
    local temporary = profilePath .. ".tmp"
    local file = assert(fs.open(temporary, "w"))
    local ok, reason = pcall(file.write, textutils.serialize(profile))
    local closed, closeError = pcall(file.close)
    if not ok or not closed then error(reason or closeError, 0) end
    if fs.exists(profilePath) then
        if fs.exists(backupPath) then fs.delete(backupPath) end
        fs.move(profilePath, backupPath)
    end
    fs.move(temporary, profilePath)
end

local function attributes(profile)
    local stats = {}
    for _, group in ipairs({physical, magic}) do
        for _, field in ipairs(group) do
            local value = profile[field[1]]
            if field[1] == "health" then
                value = value * 2
            elseif field[2]:sub(-3) == "(%)" then
                value = value / 100
            end
            stats[#stats + 1] = {field[6], value}
        end
    end
    return stats
end

local function session(mode, bossName, finisherName, profile)
    if not validNick(bossName) then error("Informe o nick de Aethrys.", 0) end
    if mode == "iniciar" and (not validNick(finisherName) or bossName:lower() == finisherName:lower()) then
        error("Configure dois nicks diferentes.", 0)
    end
    local stats = attributes(profile)
    local boss = "@a[name=" .. bossName .. ",limit=1]"
    local prefix = "ae" .. os.getComputerID()
    local totems, ritual = prefix .. "t", prefix .. "f"
    local modifier = "16f72e4b-14db-4b0d-ae44-17d888d963a2"
    local seal = '{aethrys_seal:1b,Enchantments:[{id:"minecraft:vanishing_curse",lvl:1s}],display:{Name:\'{"text":"Selo do Fim","color":"dark_purple","italic":false}\'}}'
    local totem = "minecraft:totem_of_undying"
    local offhand = "Inventory[{Slot:-106b}]"
    local sealed = 'Inventory[{Slot:-106b,id:"minecraft:totem_of_undying",tag:{aethrys_seal:1b}}]'

    local function run(command)
        return commands.exec(command)
    end

    local function requireCommand(command)
        local ok, output = run(command)
        if not ok then
            error(command .. "\n" .. table.concat(output or {}, "\n"), 0)
        end
    end

    local function tell(target, message, colour)
        local json = textutils.serializeJSON({text = message, color = colour})
        run("tellraw " .. target .. " " .. json)
    end

    if not run("execute if entity " .. boss) then
        error("A conta de Aethrys precisa estar online para esta operacao.", 0)
    end

    local created, applied = {}, {}
    local equipped = false

    local function cleanup(manual)
        if manual or equipped then
            run("clear " .. boss .. " " .. totem .. "{aethrys_seal:1b}")
        end
        for _, stat in ipairs(manual and stats or applied) do
            run("attribute " .. boss .. " " .. stat[1] .. " modifier remove " .. modifier)
        end
        for _, objective in ipairs(manual and {totems, ritual} or created) do
            run("scoreboard objectives remove " .. objective)
        end
    end

    if mode == "limpar" then
        cleanup(true)
        print("Selo e buffs removidos.")
        return
    end

    local finisher = "@a[name=" .. finisherName .. ",limit=1]"
    local nearby = "@a[name=" .. finisherName .. ",distance=.." .. profile.radius .. ",gamemode=!creative,gamemode=!spectator,limit=1"
    local eligible = nearby .. "]"
    local requested = nearby .. ",scores={" .. ritual .. "=1..}]"
    local stopRequested = false
    local activeBoss = "@a[name=" .. bossName .. ",gamemode=!creative,gamemode=!spectator,limit=1]"
    local trigger = "/trigger " .. ritual
    local function battle()
        if not run("execute if entity " .. activeBoss) then
            error("Aethrys deve estar em Sobrevivencia ou Aventura.", 0)
        end
        if not run("execute if entity " .. finisher) then
            error("O finalizador precisa estar online ao iniciar.", 0)
        end
        if run("execute if data entity " .. boss .. " " .. offhand) then
            error("Libere a mao secundaria de Aethrys antes de iniciar.", 0)
        end
        for _, stat in ipairs(stats) do
            requireCommand("attribute " .. boss .. " " .. stat[1] .. " get")
        end
        for _, objective in ipairs({
            {totems, "minecraft.used:minecraft.totem_of_undying"},
            {ritual, "trigger"},
        }) do
            requireCommand("scoreboard objectives add " .. objective[1] .. " " .. objective[2])
            created[#created + 1] = objective[1]
        end
        requireCommand("scoreboard players set " .. boss .. " " .. totems .. " 0")
        requireCommand("item replace entity " .. boss .. " weapon.offhand with " .. totem .. seal)
        equipped = true
        for _, stat in ipairs(stats) do
            requireCommand(("attribute %s %s modifier add %s aethrys %s add"):format(
                boss, stat[1], modifier, stat[2]))
            applied[#applied + 1] = stat
        end
        requireCommand("effect give " .. boss .. " minecraft:instant_health 1 7 true")
        print("Aethrys ativo. Q encerra a luta.")
        print("Execucao: " .. finisherName .. " | " .. trigger)
        tell(boss, "Selo do Fim ativo. Mantenha o totem na mao secundaria.", "light_purple")

        local phase = false
        while not stopRequested and run("execute if entity " .. activeBoss) do
            local _, _, hp = run("data get entity " .. boss .. " Health 100")
            if type(hp) ~= "number" then error("Falha ao consultar a vida de Aethrys.", 0) end
            if hp <= 0 then
                print("Aethrys morreu antes da execucao do selo.")
                return
            end
            if not phase and (hp <= profile.threshold * 200
                or run("execute if score " .. boss .. " " .. totems .. " matches 1..")) then
                phase = true
                run("effect give " .. boss .. " minecraft:resistance 2 4 true")
                run("execute at " .. boss .. " run particle minecraft:portal ~ ~1 ~ 0.6 1 0.6 0.2 80 force @a[distance=..24]")
                run("execute at " .. boss .. " run playsound minecraft:block.respawn_anchor.deplete master @a[distance=..24] ~ ~ ~ 0.9 0.7")
                run("execute at " .. boss .. " run tellraw @a[distance=..24] " ..
                    textutils.serializeJSON({text = "O Selo do Fim se abriu. Apenas " .. finisherName .. " pode concluir o ritual.", color = "light_purple"}))
                tell(finisher, "Ate " .. profile.radius .. " blocos de Aethrys, use " .. trigger, "gold")
            end
            if phase then
                -- Renovacao curta para a protecao expirar sozinha se o computador parar.
                run("effect give " .. boss .. " minecraft:resistance 2 4 true")
                if run("execute at " .. boss .. " if entity " .. requested .. " run kill " .. boss) then
                    print("Selo do Fim concluido por " .. finisherName .. ".")
                    return
                end
                run("execute at " .. boss .. " unless entity " .. eligible .. " if score " .. finisherName ..
                    " " .. ritual .. " matches 1.. run scoreboard players set " .. finisherName .. " " .. ritual .. " 0")
                run("execute at " .. boss .. " run scoreboard players enable " .. eligible .. " " .. ritual)
            end
            if not run("execute if data entity " .. boss .. " " .. sealed) then
                if run("execute if data entity " .. boss .. " " .. offhand) then
                    print("Combate encerrado: a mao secundaria foi ocupada.")
                    return
                end
                if not phase then
                    print("Combate encerrado: o totem saiu da mao secundaria.")
                    return
                end
                run("item replace entity " .. boss .. " weapon.offhand with " .. totem .. seal)
            end
            sleep(0.05)
        end
        if stopRequested then
            print("Combate encerrado pelo painel.")
        else
            print("Combate encerrado: Aethrys saiu ou mudou de modo.")
        end
    end

    local ok, reason = pcall(parallel.waitForAny, battle, function()
        while true do
            local _, key = os.pullEvent("char")
            if key:lower() == "q" then stopRequested = true end
        end
    end)
    cleanup(false)
    if not ok and tostring(reason) ~= "Terminated" then error(reason, 0) end
    if not run("execute if entity " .. boss) then
        print("Quando Aethrys voltar, use a opcao Remover buffs.")
    end
end

local function heading(title)
    term.clear()
    term.setCursorPos(1, 1)
    if term.isColor() then term.setTextColor(colors.magenta) end
    print("A E T H R Y S")
    if term.isColor() then term.setTextColor(colors.white) end
    print(title)
    print("")
end

local function pause()
    print("")
    print("Enter para voltar.")
    read()
end

local function editNames(profile)
    heading("JOGADORES")
    write("Aethrys [" .. (profile.boss or "-") .. "]: ")
    local boss = read()
    write("Finalizador [" .. (profile.finisher or "-") .. "]: ")
    local finisher = read()
    boss = boss == "" and profile.boss or boss
    finisher = finisher == "" and profile.finisher or finisher
    if not validNick(boss) or not validNick(finisher) or boss:lower() == finisher:lower() then
        print("Informe dois nicks validos e diferentes.")
        pause()
        return
    end
    profile.boss, profile.finisher = boss, finisher
    saveProfile(profile)
end

local function editGroup(profile, title, group)
    while true do
        heading(title)
        for index, field in ipairs(group) do
            print(("%d. %s  %g"):format(index, field[2], profile[field[1]]))
        end
        print("0. Voltar")
        write("> ")
        local choice = tonumber(read())
        if choice == 0 then return end
        local field = group[choice]
        if field then
            write(("Novo valor (%g a %g): "):format(field[4], field[5]))
            local input = read()
            if input ~= "" then
                local value = tonumber((input:gsub(",", ".")))
                if validValue(value, field) then
                    profile[field[1]] = math.floor(value * 100 + 0.5) / 100
                    saveProfile(profile)
                else
                    print("Valor fora do intervalo.")
                    pause()
                end
            end
        end
    end
end

local function menu(profile)
    while true do
        heading("PAINEL DE COMBATE")
        print("Aethrys: " .. (profile.boss or "-"))
        print("Finalizador: " .. (profile.finisher or "-"))
        print("")
        print("1. Jogadores")
        print("2. Buffs fisicos")
        print("3. Magia | Iron's Spells")
        print("4. Selo do Fim")
        print("5. Iniciar combate")
        print("6. Remover buffs")
        print("0. Sair")
        write("> ")
        local choice = read()
        if choice == "0" then return end
        if choice == "1" then
            editNames(profile)
        elseif choice == "2" then
            editGroup(profile, "BUFFS FISICOS", physical)
        elseif choice == "3" then
            editGroup(profile, "MAGIA", magic)
        elseif choice == "4" then
            editGroup(profile, "SELO DO FIM", ritualFields)
        elseif choice == "5" or choice == "6" then
            local start = choice == "5"
            heading(start and "COMBATE" or "REMOVER BUFFS")
            local ok, reason = pcall(session, start and "iniciar" or "limpar",
                profile.boss, profile.finisher, profile)
            if not ok then print(tostring(reason)) end
            pause()
        end
    end
end

local mode, bossName, finisherName = ...
local profile = loadProfile()
if not mode then
    menu(profile)
elseif mode == "iniciar" or mode == "limpar" then
    session(mode, bossName or profile.boss, finisherName or profile.finisher, profile)
else
    print("aethrys | aethrys iniciar [AETHRYS FINALIZADOR] | aethrys limpar [AETHRYS]")
end
]====]

local program, syntaxError = load(source, "@aethrys.lua", "t")
if not program then error(syntaxError, 0) end
if fs.exists(temporary) then error("Instalacao incompleta em " .. temporary, 0) end

local backup
if fs.exists(destination) then
    local file = assert(fs.open(destination, "r"))
    local existing = file.readAll()
    file.close()
    if existing == source then
        print("O painel de Aethrys ja esta atualizado. Use: aethrys")
        return
    end
    if not existing:match("^%-%- Aethrys |") and not existing:match("^%-%- AETHRYS |") then
        error("O aethrys.lua existente nao e uma versao reconhecida do painel.", 0)
    end
    backup = destination .. "." .. os.epoch("utc") .. ".bak"
end

local file = assert(fs.open(temporary, "w"))
local written, writeError = pcall(file.write, source)
local closed, closeError = pcall(file.close)
if not written or not closed then
    fs.delete(temporary)
    error(writeError or closeError, 0)
end
if backup then
    local saved, saveError = pcall(fs.move, destination, backup)
    if not saved then
        fs.delete(temporary)
        error(saveError, 0)
    end
end
local moved, moveError = pcall(fs.move, temporary, destination)
if not moved then
    fs.delete(temporary)
    if backup then fs.move(backup, destination) end
    error(moveError, 0)
end

print("Painel de Aethrys instalado. Use: aethrys")
if backup then print("Backup: " .. backup) end
