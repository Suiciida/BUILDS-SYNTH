-- Encounter tools for Aetherys. Loaded by the Command Computer panel.
local M = {}
local effects = dofile("/aethrys_effects.lua")
local name = "Aetherys, O Regente do fim"
local chorus = "legendary_monsters:chorus_infection"

local function id(value)
    return type(value) == "string" and #value <= 160
        and value:match("^[a-z0-9_.-]+:[a-z0-9_./-]+$") and value
end

local function nick(value)
    return type(value) == "string" and #value <= 16 and value:match("^[A-Za-z0-9_]+$")
end

local function player(value)
    if not nick(value) then error("Configure o nick de Aetherys em Jogadores.", 0) end
    return "@a[name=" .. value .. ",limit=1]"
end

local function number(value, low, high)
    local n = tonumber(value)
    if n and n >= low and n <= high then return n end
end

local function integer(value, low, high)
    local n = number(value, low, high)
    if n and n == math.floor(n) then return n end
end

local function checked(command)
    local ok, lines = commands.exec(command)
    if not ok then error(table.concat(lines or {"Comando rejeitado pelo servidor."}, "\n"), 0) end
end

local function runAction(ui, title, action)
    local ok, result = pcall(action)
    ui.notice(ok and title or "COMANDO REJEITADO", tostring(result or "Operacao concluida."))
end

local function decodeEffect(entry)
    if type(entry) ~= "table" then return end
    local effect = id(entry.id)
    local level = integer(entry.level, 1, 256)
    if effect and level then return effect, level - 1 end
end

local function effectCommand(target, entry)
    local effect, amp = decodeEffect(entry)
    if not effect then return end
    local duration = effects.isInstant(effect) and "1" or "infinite"
    return ("effect give %s %s %s %d %s"):format(target, effect, duration, amp,
        entry.particles and "false" or "true")
end

function M.prepare(profile)
    for _, key in ipairs({"effects", "weapon", "spells", "pocket"}) do
        if type(profile[key]) ~= "table" then profile[key] = {} end
    end
    local weapon = profile.weapon
    if type(weapon.enchants) ~= "table" then weapon.enchants = {} end
    if type(weapon.hits) ~= "table" then weapon.hits = {} end
    weapon.damage = number(weapon.damage, 0, 1000000000) or 25
    weapon.speed = number(weapon.speed, -20, 20) or -2.4
    weapon.wear = integer(weapon.wear, 0, 1000000) or 0
    if type(profile.creativeTest) ~= "boolean" then profile.creativeTest = false end
end

local function weaponStack(weapon)
    if not id(weapon.id) then error("Defina o ID da arma em Arsenal.", 0) end
    local enchants = {}
    for _, entry in ipairs(weapon.enchants) do
        if type(entry) == "table" and id(entry.id) and integer(entry.level, 1, 32767) then
            enchants[#enchants + 1] = ('{id:"%s",lvl:%ds}'):format(entry.id, entry.level)
        end
    end
    return ("%s{aetherys_weapon:1b,Damage:%d,Unbreakable:%db,Enchantments:[%s],AttributeModifiers:[" ..
        '{AttributeName:"minecraft:generic.attack_damage",Name:"aetherys.weapon.damage",Amount:%.6fd,Operation:0,UUID:[I;125900,54763,6711,1],Slot:"mainhand"},' ..
        '{AttributeName:"minecraft:generic.attack_speed",Name:"aetherys.weapon.speed",Amount:%.6fd,Operation:0,UUID:[I;125900,54763,6711,2],Slot:"mainhand"}]}')
        :format(weapon.id, weapon.wear, weapon.unbreakable and 1 or 0, table.concat(enchants, ","),
            weapon.damage, weapon.speed)
end

local function issueWeapon(profile)
    checked("give " .. player(profile.boss) .. " " .. weaponStack(profile.weapon) .. " 1")
    return "Arma entregue ao inventario de " .. profile.boss .. "."
end

local function barID()
    return "aetherys:regente_" .. os.getComputerID()
end

local function wipeBar()
    commands.exec("bossbar remove " .. barID())
end

function M.runtime(profile, bossName)
    local boss = player(bossName)
    local bar = barID()
    local scope = "execute at " .. boss .. " "
    local marker = "aeh" .. os.getComputerID()
    local hits = {}
    for _, entry in ipairs(profile.weapon.hits) do
        if decodeEffect(entry) then hits[#hits + 1] = entry end
    end
    local melee = #hits > 0 and ("ae" .. os.getComputerID() .. "d") or nil
    local fight = {}
    local barCreated, meleeCreated, peak, previous, phaseShown
    local nextAudience, nextEffects, nextAura, nextMelee, nextTest = 0, {}, 0, 0, 0

    function fight.start()
        checked("bossbar add " .. bar .. " " .. textutils.serializeJSON({text = name, color = "light_purple"}))
        barCreated = true
        checked("bossbar set " .. bar .. " color purple")
        checked("bossbar set " .. bar .. " style notched_10")
        if melee then
            checked("scoreboard objectives add " .. melee .. " minecraft.custom:minecraft.damage_dealt")
            meleeCreated = true
            checked("scoreboard players set " .. boss .. " " .. melee .. " 0")
        end
    end

    local function procWeapon()
        if not commands.exec("execute if score " .. boss .. " " .. melee .. " matches 1..") then return end
        commands.exec("scoreboard players set " .. boss .. " " .. melee .. " 0")
        local holding = "@s[name=" .. bossName .. ",nbt={SelectedItem:{tag:{aetherys_weapon:1b}}}]"
        if not commands.exec("execute as " .. boss .. " if entity " .. holding) then return end
        local candidate = "@e[tag=" .. marker .. ",limit=1]"
        local victims = "@e[distance=..7,sort=nearest,limit=24,tag=!" .. marker ..
            ",name=!" .. bossName .. ",nbt=!{HurtTime:0s}]"
        commands.exec(scope .. "as " .. victims .. " if data entity @s HurtTime run tag @s add " .. marker)
        for _ = 1, 24 do
            local ok, lines = commands.exec(scope .. "if entity " .. candidate .. " run data get entity " .. candidate .. " UUID")
            if not ok then break end
            local uuid = table.concat(lines or {}, " "):match("(%[I;%s*%-?%d+,%s*%-?%d+,%s*%-?%d+,%s*%-?%d+%s*%])")
            if not uuid then break end
            local victim = "@e[nbt={UUID:" .. uuid .. "},limit=1]"
            for _, effect in ipairs(hits) do
                commands.exec(scope .. "as " .. victim .. " on attacker if entity " .. holding ..
                    " run " .. effectCommand(victim, effect))
            end
            commands.exec(scope .. "run tag " .. victim .. " remove " .. marker)
        end
        commands.exec(scope .. "run tag @e[tag=" .. marker .. "] remove " .. marker)
    end

    function fight.tick(hp, maximum, phase)
        local now = os.clock()
        local limit = math.max(1, maximum or hp, hp)
        if limit ~= peak then
            commands.exec(("bossbar set %s max %d"):format(bar, limit))
            peak = limit
        end
        if hp ~= previous then
            commands.exec(("bossbar set %s value %d"):format(bar, hp))
            previous = hp
        end
        if phase ~= phaseShown then
            commands.exec("bossbar set " .. bar .. " color " .. (phase and "pink" or "purple"))
            phaseShown = phase
        end
        if now >= nextAudience then
            commands.exec(scope .. "run bossbar set " .. bar .. " players @a[distance=..64]")
            nextAudience = now + 0.5
        end
        if now >= nextAura then
            commands.exec(scope .. "run particle minecraft:reverse_portal ~ ~1 ~ 0.35 0.7 0.35 0.04 10 normal")
            nextAura = now + 1
        end
        for index, entry in ipairs(profile.effects) do
            if now >= (nextEffects[index] or 0) then
                local command = effectCommand(boss, entry)
                if command then commands.exec(command) end
                -- Reaplica se leite, totem ou outro efeito remover um buff continuo.
                nextEffects[index] = command and not effects.isInstant(entry.id) and now + 5 or math.huge
            end
        end
        if meleeCreated and now >= nextMelee then
            procWeapon()
            nextMelee = now + 0.12
        end
    end

    function fight.testHit(hp, maximum)
        local now = os.clock()
        if not profile.creativeTest or hp <= 150 or now < nextTest then return false end
        local creativeBoss = "@a[name=" .. bossName .. ",gamemode=creative,limit=1]"
        if not commands.exec("execute if entity " .. creativeBoss) then return false end
        local amount = math.min(math.max(100, math.floor((maximum or hp) / 8)), hp - 100) / 100
        nextTest = now + 0.6
        return commands.exec(("damage %s %.2f minecraft:out_of_world"):format(creativeBoss, amount))
    end

    function fight.cleanup()
        if barCreated then wipeBar() end
        if meleeCreated then
            commands.exec("scoreboard objectives remove " .. melee)
            commands.exec(scope .. "run tag @e[tag=" .. marker .. "] remove " .. marker)
        end
    end
    return fight
end

function M.cleanup()
    wipeBar()
    commands.exec("scoreboard objectives remove ae" .. os.getComputerID() .. "d")
end

local catalog = {
    {"arcane_shackle", "Arcane Shackle", 8, 3}, {"black_hole", "Black Hole", 6, 5},
    {"counterspell", "Counterspell", 1, 3}, {"dragon_breath", "Dragon Breath", 10, 1},
    {"echoing_strikes", "Echoing Strikes", 5, 3}, {"evasion", "Evasion", 5, 4},
    {"gravity_fissure", "Gravity Fissure", 5, 4}, {"magic_arrow", "Magic Arrow", 10, 3},
    {"magic_missile", "Magic Missile", 10, 1}, {"portal", "Portal", 3, 2},
    {"recall", "Recall", 1, 2}, {"shadow_slash", "Shadow Slash", 5, 1},
    {"starfall", "Starfall", 10, 2}, {"summon_ender_chest", "Summon Ender Chest", 1, 3},
    {"summon_swords", "Summon Swords", 5, 3}, {"teleport", "Teleport", 5, 2},
}
local rarities = {"Comum", "Incomum", "Rara", "Epica", "Lendaria"}
local weights = {30, 25, 20, 15, 10}
local spells = {}
for _, entry in ipairs(catalog) do spells[entry[1]] = entry end

local function rarity(spell, level)
    if spell[3] == 1 then return spell[4] end
    if level >= spell[3] then return 5 end
    local total, cumulative = 0, 0
    for i = spell[4], 5 do total = total + weights[i] end
    for i = spell[4], 5 do
        cumulative = cumulative + weights[i]
        if level * total <= cumulative * spell[3] then return i end
    end
    return 5
end

local function spellCommand(profile, entry, scroll)
    if type(entry) ~= "table" or not spells[entry.id] or not integer(entry.level, 1, 1000) then
        error("Configure uma magia Ender primeiro.", 0)
    end
    local boss = player(profile.boss)
    local spell = "irons_spellbooks:" .. entry.id .. " " .. entry.level
    if scroll then
        checked("execute as " .. boss .. " at @s run createScroll " .. spell)
        return "Pergaminho entregue a " .. profile.boss .. "."
    end
    checked("execute as " .. boss .. " at @s run cast @s " .. spell)
    return "Lancada: " .. spells[entry.id][2] .. "."
end

local function inputNumber(ui, title, label, current, low, high, whole)
    local value = ui.input(title, label, ("Intervalo: %g a %g."):format(low, high),
        current and tostring(current) or nil)
    if value == "" then return end
    local parser = whole and integer or number
    local new = parser((value:gsub(",", ".")), low, high)
    if new == nil then ui.notice("VALOR INVALIDO", "Use um numero no intervalo indicado.") end
    return new
end

local function inputID(ui, title, value)
    local entry = ui.input(title, "ID de registro", "Exemplo: minecraft:speed ou mod:nome.",
        value)
    if entry == "" then return end
    if id(entry) then return entry end
    ui.notice("ID INVALIDO", "Use namespace:identificador.")
end

local function effectEditor(profile, list, ui, onHit)
    local title = onHit and "EFEITOS AO ACERTAR" or "EFEITOS DO REGENTE"
    local selected = 1
    local function applyAll(clear)
        if #list == 0 then return "Selecione efeitos no catalogo primeiro." end
        local target = player(profile.boss)
        local changes = 0
        for _, entry in ipairs(list) do
            local effect = decodeEffect(entry)
            if effect then
                local command = clear and ("effect clear " .. target .. " " .. effect) or effectCommand(target, entry)
                if commands.exec(command) then changes = changes + 1 end
            end
        end
        return ("%d de %d efeitos alterados."):format(changes, #list)
    end

    while true do
        local rows = {
            {label = "Catalogo por mod", value = effects.total},
            {label = "Buscar efeito"},
        }
        if onHit then
            rows[3] = {label = "Infeccao de Chorus", value = "Atalho"}
        else
            rows[3] = {label = "Aplicar selecionados"}
            rows[4] = {label = "Limpar selecionados"}
        end
        local offset = #rows
        for _, entry in ipairs(list) do
            rows[#rows + 1] = {label = effects.label(entry.id), value = "Nv " .. entry.level ..
                (effects.isInstant(entry.id) and " / Inst." or " / INF")}
        end
        local choice = ui.pick(title, rows, selected)
        if not choice then return end
        selected = choice
        if choice == 1 then
            effects.browse(profile, list, ui)
        elseif choice == 2 then
            effects.search(profile, list, ui)
        elseif onHit and choice == 3 then
            if effects.add(list, chorus) then ui.save(profile) end
        elseif not onHit and (choice == 3 or choice == 4) then
            local clear = choice == 4
            runAction(ui, clear and "EFEITOS RETIRADOS" or "EFEITOS APLICADOS",
                function() return applyAll(clear) end)
        else
            local index = choice - offset
            local entry = list[index]
            local actions = {
                {label = "Nivel", value = entry.level},
                {label = "Mostrar particulas", value = entry.particles and "Sim" or "Nao"},
                {label = "Retirar da selecao"},
            }
            if not onHit then
                actions[4] = {label = "Aplicar agora"}
                actions[5] = {label = "Limpar de Aetherys"}
            end
            local edit = ui.pick(effects.label(entry.id), actions, 1)
            if edit == 1 then
                entry.level = inputNumber(ui, title, "Nivel", entry.level, 1, 256, true) or entry.level
                ui.save(profile)
            elseif edit == 2 then
                entry.particles = not entry.particles
                ui.save(profile)
            elseif edit == 3 then
                table.remove(list, index)
                selected = math.min(selected, #rows - 1)
                ui.save(profile)
            elseif edit == 4 or edit == 5 then
                runAction(ui, edit == 4 and "EFEITO APLICADO" or "EFEITO RETIRADO", function()
                    local target = player(profile.boss)
                    checked(edit == 4 and effectCommand(target, entry) or ("effect clear " .. target .. " " .. entry.id))
                    return effects.label(entry.id) .. " / " .. profile.boss
                end)
            end
        end
    end
end

local function enchantEditor(profile, ui)
    local list = profile.weapon.enchants
    while true do
        local rows = {{label = "Adicionar encantamento por ID"}}
        for _, e in ipairs(list) do rows[#rows + 1] = {label = e.id, value = e.level} end
        local choice = ui.pick("ENCANTAMENTOS", rows, 1)
        if not choice then return end
        if choice == 1 then
            local enchant = inputID(ui, "ENCANTAMENTO")
            if enchant then
                local level = inputNumber(ui, "ENCANTAMENTO", "Nivel", 1, 1, 32767, true)
                if level then
                    local found
                    for _, e in ipairs(list) do if e.id == enchant then found = e; break end end
                    if found then found.level = level else list[#list + 1] = {id = enchant, level = level} end
                    ui.save(profile)
                end
            end
        else
            local index = choice - 1
            local edit = ui.pick(list[index].id, {{label = "Editar nivel"}, {label = "Remover encantamento"}}, 1)
            if edit == 1 then
                list[index].level = inputNumber(ui, "ENCANTAMENTO", "Nivel", list[index].level,
                    1, 32767, true) or list[index].level
                ui.save(profile)
            elseif edit == 2 then
                table.remove(list, index)
                ui.save(profile)
            end
        end
    end
end

function M.weaponMenu(profile, ui)
    local weapon = profile.weapon
    local selected = 1
    while true do
        local choice = ui.pick("ARSENAL DO REGENTE", {
            {label = "ID da arma", value = weapon.id or "Definir"},
            {label = "Dano da arma", value = weapon.damage},
            {label = "Velocidade de ataque", value = weapon.speed},
            {label = "Desgaste inicial", value = weapon.wear},
            {label = "Indestrutivel", value = weapon.unbreakable and "Sim" or "Nao"},
            {label = "Encantamentos", value = #weapon.enchants},
            {label = "Efeitos ao acertar", value = #weapon.hits},
            {label = "Entregar arma a Aetherys"},
        }, selected)
        if not choice then return end
        selected = choice
        if choice == 1 then weapon.id = inputID(ui, "ARMA DO REGENTE", weapon.id) or weapon.id
        elseif choice == 2 then weapon.damage = inputNumber(ui, "ARMA DO REGENTE", "Dano", weapon.damage, 0, 1000000000) or weapon.damage
        elseif choice == 3 then weapon.speed = inputNumber(ui, "ARMA DO REGENTE", "Velocidade", weapon.speed, -20, 20) or weapon.speed
        elseif choice == 4 then weapon.wear = inputNumber(ui, "ARMA DO REGENTE", "Desgaste", weapon.wear, 0, 1000000, true) or weapon.wear
        elseif choice == 5 then weapon.unbreakable = not weapon.unbreakable
        elseif choice == 6 then enchantEditor(profile, ui)
        elseif choice == 7 then effectEditor(profile, weapon.hits, ui, true)
        elseif choice == 8 then runAction(ui, "ARMA ENTREGUE", function() return issueWeapon(profile) end)
        end
        ui.save(profile)
    end
end

function M.effectsMenu(profile, ui)
    effectEditor(profile, profile.effects, ui, false)
end

local function rarityMenu(ui, spell)
    local rows, levels = {}, {}
    for current = 1, spell[3] do
        local key = rarity(spell, current)
        if not levels[key] then levels[key] = {first = current} end
        levels[key].last = current
    end
    local keys = {}
    for key, label in ipairs(rarities) do
        local range = levels[key]
        if range then
            keys[#keys + 1] = key
            rows[#rows + 1] = {label = label, value = range.first .. "-" .. range.last}
        end
    end
    local choice = ui.pick("RARIDADE PADRAO DO MOD", rows, 1)
    if choice then return levels[keys[choice]].last end
end

function M.spellMenu(profile, ui)
    local selected = 1
    while true do
        local rows = {{label = "Adicionar magia Ender"}}
        for _, entry in ipairs(profile.spells) do
            local def = spells[entry.id]
            rows[#rows + 1] = {label = def and def[2] or entry.id, value = "Nv " .. entry.level}
        end
        local choice = ui.pick("GRIMORIO ENDER", rows, selected)
        if not choice then return end
        selected = choice
        if choice == 1 then
            local options = {}
            for i, def in ipairs(catalog) do options[i] = {label = def[2], value = "1-" .. def[3]} end
            local pick = ui.pick("ESCOLA ENDER", options, 1)
            if pick then
                local def = catalog[pick]
                local found
                for index, entry in ipairs(profile.spells) do
                    if entry.id == def[1] then found = index; break end
                end
                if not found then
                    profile.spells[#profile.spells + 1] = {id = def[1], level = 1}
                    found = #profile.spells
                    ui.save(profile)
                end
                selected = found + 1
            end
        else
            local entry = profile.spells[choice - 1]
            local def = spells[entry.id]
            if def then
                local edit = ui.pick(def[2], {
                    {label = "Nivel", value = entry.level},
                    {label = "Raridade padrao", value = rarities[rarity(def, entry.level)]},
                    {label = "Lancamento imediato"},
                    {label = "Entregar pergaminho"},
                    {label = "Remover magia"},
                }, 1)
                if edit == 1 then
                    entry.level = inputNumber(ui, def[2], "Nivel", entry.level, 1, def[3], true) or entry.level
                    ui.save(profile)
                elseif edit == 2 then
                    entry.level = rarityMenu(ui, def) or entry.level
                    ui.save(profile)
                elseif edit == 3 or edit == 4 then
                    runAction(ui, "MAGIA ENDER", function() return spellCommand(profile, entry, edit == 4) end)
                elseif edit == 5 then
                    table.remove(profile.spells, choice - 1)
                    selected = math.min(selected, #profile.spells + 1)
                    ui.save(profile)
                end
            end
        end
    end
end

function M.arenaMenu(profile, ui)
    local choice = ui.pick("ARENA DO FIM", {
        {label = "Bossbar publica", value = "64 blocos"},
        {label = "Teste no Criativo", value = profile.creativeTest and "Ativo" or "Inativo"},
    }, 1)
    if choice == 1 then
        ui.notice("BARRA DO REGENTE", "Aetherys, O Regente do fim\nA vida e atualizada durante a luta para quem estiver a ate 64 blocos.")
    elseif choice == 2 then
        profile.creativeTest = not profile.creativeTest
        ui.save(profile)
        if profile.creativeTest then ui.notice("TESTE CRIATIVO", "Inicie o combate e use T para simular um golpe em Aetherys.") end
    end
end

local request = "aetherys.control.v1"
local reply = "aetherys.reply.v1"

local function modemSide()
    for _, side in ipairs(peripheral.getNames()) do
        if peripheral.hasType(side, "modem") and peripheral.call(side, "isWireless") then return side end
    end
end

function M.pocketMenu(profile, ui, startFight)
    local config = profile.pocket
    while true do
        local choice = ui.pick("PONTE POCKET", {
            {label = "ID deste Command Computer", value = os.getComputerID()},
            {label = "ID do Pocket autorizado", value = config.id or "Definir"},
            {label = "Codigo da ponte", value = config.code and "Definido" or "Definir"},
            {label = "Abrir ponte Pocket"},
        }, 1)
        if not choice then return end
        if choice == 1 then
            ui.notice("EMPARELHAMENTO", "No Pocket, informe o ID " .. os.getComputerID() .. " e o mesmo codigo.")
        elseif choice == 2 then
            config.id = inputNumber(ui, "PONTE POCKET", "ID do Pocket", config.id, 0, 2147483647, true) or config.id
            ui.save(profile)
        elseif choice == 3 then
            local code = ui.input("PONTE POCKET", "Codigo da ponte", "Use pelo menos 12 caracteres sem espacos.", nil, "*")
            if #code >= 12 and #code <= 80 and code:match("^%S+$") then
                config.code = code
                ui.save(profile)
            elseif code ~= "" then
                ui.notice("CODIGO INVALIDO", "Escolha entre 12 e 80 caracteres, sem espacos.")
            end
        elseif choice == 4 then
            runAction(ui, "PONTE ENCERRADA", function()
                local side = modemSide()
                if not side then error("Conecte um modem sem fio ao Command Computer.", 0) end
                if not integer(config.id, 0, 2147483647) or type(config.code) ~= "string" or #config.code < 12 then
                    error("Configure o ID do Pocket e o codigo da ponte.", 0)
                end
                local alreadyOpen = rednet.isOpen(side)
                rednet.open(side)
                local control = {status = "Aguardando combate"}
                local seen, history = {}, {}
                local function draw()
                    ui.frame("PONTE POCKET", "Q FECHAR PONTE")
                    term.setCursorPos(3, 6)
                    print("Pocket autorizado: " .. config.id)
                    print(control.status)
                end
                local function listen()
                    while true do
                        local sender, message = rednet.receive(request)
                        local response
                        if sender == config.id and type(message) == "table" and message.code == config.code
                            and type(message.seq) == "string" and #message.seq <= 40 then
                            if seen[message.seq] then
                                response = seen[message.seq]
                            elseif message.action == "status" then
                                response = control.status
                            elseif message.action == "iniciar" and not control.running and not control.pending and not control.close then
                                control.pending = true
                                control.status = "Iniciando combate"
                                response = control.status
                                os.queueEvent("aetherys_pocket")
                            elseif message.action == "parar" and (control.running or control.pending) then
                                control.stop = true
                                response = "Encerrando combate"
                            elseif message.action == "teste" and control.running and profile.creativeTest then
                                control.test = true
                                response = "Golpe de teste solicitado"
                            elseif message.action == "magia" and control.running then
                                control.cast = true
                                response = "Primeira magia solicitada"
                            else
                                response = "Acao indisponivel neste estado"
                            end
                            if not seen[message.seq] then
                                history[#history + 1] = message.seq
                                if #history > 64 then seen[table.remove(history, 1)] = nil end
                                seen[message.seq] = response
                            end
                            rednet.send(sender, {seq = message.seq, status = response}, reply)
                        end
                    end
                end
                local function controller()
                    draw()
                    while not control.close do
                        if control.pending then
                            control.pending, control.running = false, true
                            local ok, message = pcall(startFight, control)
                            control.running, control.stop, control.test, control.cast = false, false, false, false
                            control.status = ok and (message or "Combate encerrado") or tostring(message)
                            draw()
                        elseif not control.close then
                            os.pullEvent("aetherys_pocket")
                        end
                    end
                end
                local function keyboard()
                    while true do
                        local _, code = os.pullEvent("char")
                        if code:lower() == "q" then
                            control.close, control.stop = true, true
                            os.queueEvent("aetherys_pocket")
                        end
                    end
                end
                local ok, reason = pcall(parallel.waitForAny, controller, listen, keyboard)
                if not alreadyOpen then rednet.close(side) end
                if not ok then error(reason, 0) end
            end)
        end
    end
end

function M.castFirst(profile)
    if not profile.spells[1] then return "Nenhuma magia configurada." end
    local ok, result = pcall(spellCommand, profile, profile.spells[1], false)
    return ok and result or tostring(result)
end

return M
