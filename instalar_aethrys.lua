-- Instalador offline do Aethrys para CC:Tweaked.
if not commands then
    error("Abra este instalador em um Command Computer.", 0)
end

local destination = "/aethrys.lua"
local temporary = destination .. ".installing"
if fs.exists(destination) then
    print("aethrys.lua ja existe. O arquivo instalado foi preservado.")
    print("Use: aethrys iniciar <nick_aethrys> <nick_finalizador>")
    return
end
if fs.exists(temporary) then
    error("Ha uma instalacao incompleta em " .. temporary .. ".", 0)
end

local source = [====[
-- Aethrys | Minecraft Java 1.20.1 / CC:Tweaked Command Computer
-- aethrys iniciar <nick_aethrys> <nick_finalizador>
-- aethrys limpar <nick_aethrys>
-- O Selo do Fim ocupa a mao secundaria durante o combate.

local mode, bossName, finisherName = ...
local function validNick(name)
    return type(name) == "string" and #name <= 16 and name:match("^[A-Za-z0-9_]+$")
end

if not commands then error("Use um Command Computer.", 0) end
if not validNick(bossName) or (mode ~= "iniciar" and mode ~= "limpar") then
    print("aethrys iniciar <aethrys> <finalizador>")
    print("aethrys limpar <aethrys>")
    return
end
if mode == "iniciar" and (not validNick(finisherName) or bossName:lower() == finisherName:lower()) then
    error("Informe dois nicks diferentes.", 0)
end

local boss = "@a[name=" .. bossName .. ",limit=1]"
local prefix = "ae" .. os.getComputerID()
local totems, ritual = prefix .. "t", prefix .. "f"
local modifier = "16f72e4b-14db-4b0d-ae44-17d888d963a2"
local seal = '{aethrys_seal:1b,Enchantments:[{id:"minecraft:vanishing_curse",lvl:1s}],display:{Name:\'{"text":"Selo do Fim","color":"dark_purple","italic":false}\'}}'
local totem = "minecraft:totem_of_undying"
local offhand = "Inventory[{Slot:-106b}]"
local sealed = 'Inventory[{Slot:-106b,id:"minecraft:totem_of_undying",tag:{aethrys_seal:1b}}]'

-- Valores adicionados aos atributos existentes, preservando os do equipamento.
local stats = {
    {"minecraft:generic.max_health", 60},
    {"minecraft:generic.attack_damage", 7},
    {"minecraft:generic.armor", 8},
    {"minecraft:generic.knockback_resistance", 0.55},
    {"irons_spellbooks:max_mana", 200},
    {"irons_spellbooks:spell_power", 0.65},
    {"irons_spellbooks:spell_resist", 0.35},
    {"irons_spellbooks:ender_spell_power", 0.25},
    {"irons_spellbooks:ender_magic_resist", 0.20},
    {"irons_spellbooks:eldritch_magic_resist", 0.20},
}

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
local nearby = "@a[name=" .. finisherName .. ",distance=..4,gamemode=!creative,gamemode=!spectator,limit=1"
local eligible = nearby .. "]"
local requested = nearby .. ",scores={" .. ritual .. "=1..}]"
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
    print("Aethrys ativo. Ctrl+T encerra a luta.")
    tell(boss, "Selo do Fim ativo. Mantenha o totem na mao secundaria.", "light_purple")

    local phase = false
    while run("execute if entity " .. activeBoss) do
        local _, _, hp = run("data get entity " .. boss .. " Health 100")
        if type(hp) ~= "number" then error("Falha ao consultar a vida de Aethrys.", 0) end
        if hp <= 0 then
            print("Aethrys morreu antes da execucao do selo.")
            return
        end
        if not phase and (hp <= 800
            or run("execute if score " .. boss .. " " .. totems .. " matches 1..")) then
            phase = true
            run("effect give " .. boss .. " minecraft:resistance 2 4 true")
            run("execute at " .. boss .. " run particle minecraft:portal ~ ~1 ~ 0.6 1 0.6 0.2 80 force @a[distance=..24]")
            run("execute at " .. boss .. " run playsound minecraft:block.respawn_anchor.deplete master @a[distance=..24] ~ ~ ~ 0.9 0.7")
            run("execute at " .. boss .. " run tellraw @a[distance=..24] " ..
                textutils.serializeJSON({text = "O Selo do Fim se abriu. Apenas " .. finisherName .. " pode concluir o ritual.", color = "light_purple"}))
            tell(finisher, "Ate 4 blocos de Aethrys, use " .. trigger, "gold")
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
    print("Combate encerrado: Aethrys saiu ou mudou de modo.")
end

local ok, reason = pcall(battle)
cleanup(false)
if not ok and tostring(reason) ~= "Terminated" then error(reason, 0) end
if not run("execute if entity " .. boss) then
    print("Quando Aethrys voltar, rode aethrys limpar " .. bossName .. ".")
end
]====]

local program, syntaxError = load(source, "@aethrys.lua", "t")
if not program then error(syntaxError, 0) end

local file, openError = fs.open(temporary, "w")
if not file then error(openError or "Nao foi possivel gravar o arquivo.", 0) end
local written, writeError = pcall(file.write, source)
local closed, closeError = pcall(file.close)
if not written or not closed then
    fs.delete(temporary)
    error(writeError or closeError, 0)
end
local moved, moveError = pcall(fs.move, temporary, destination)
if not moved then
    fs.delete(temporary)
    error(moveError, 0)
end

print("Aethrys instalado.")
print("aethrys iniciar <nick_aethrys> <nick_finalizador>")
