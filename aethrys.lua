-- AETHRYS | Sistema de buffs para Command Computer / Minecraft Java 1.20.1
-- aethrys                          Abre o painel
-- aethrys iniciar [AETHRYS FINALIZADOR]
-- aethrys limpar  [AETHRYS]

if not commands then error("Use um Command Computer.", 0) end
local encounter = dofile("/aethrys_encounter.lua")

local profilePath = "/aethrys.cfg"
local backupPath = profilePath .. ".bak"

-- Chave, rotulo, valor inicial, minimo, maximo opcional e atributo.
-- Os atributos sao limitados pelo jogo. O painel aceita MAX ou um numero.
local physical = {
    {"health", "Vida extra (coracoes)", 500, 0, nil, "minecraft:generic.max_health"},
    {"attack", "Dano de ataque extra", 250, 0, nil, "minecraft:generic.attack_damage"},
    {"armor", "Armadura extra", 40, 0, nil, "minecraft:generic.armor"},
    {"knockback", "Resist. a empurrao (%)", 100, 0, nil, "minecraft:generic.knockback_resistance"},
}
local magic = {
    {"mana", "Mana maxima extra", 1000000, 0, nil, "irons_spellbooks:max_mana"},
    {"regen", "Regeneracao de mana (%)", 9900, 0, nil, "irons_spellbooks:mana_regen"},
    {"power", "Poder magico (%)", 5000, 0, nil, "irons_spellbooks:spell_power"},
    {"resist", "Resist. magica (%)", 300, 0, nil, "irons_spellbooks:spell_resist"},
    {"enderPower", "Poder Ender (%)", 2500, 0, nil, "irons_spellbooks:ender_spell_power"},
    {"enderResist", "Resist. Ender (%)", 300, 0, nil, "irons_spellbooks:ender_magic_resist"},
    {"eldritchResist", "Resist. Eldritch (%)", 300, 0, nil, "irons_spellbooks:eldritch_magic_resist"},
}
local ritualFields = {
    {"threshold", "Abre com ate (coracoes)", 4, 0.5, 100},
    {"radius", "Alcance da execucao (blocos)", 4, 1, 32},
}

local function validNick(name)
    return type(name) == "string" and #name <= 16 and name:match("^[A-Za-z0-9_]+$")
end

local function validValue(value, field)
    if field[6] and value == "MAX" then return true end
    return type(value) == "number" and value >= field[4] and value < math.huge
        and (not field[5] or value <= field[5])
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
    if type(data.maxPower) ~= "boolean" then data.maxPower = true end
    encounter.prepare(data)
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
            if profile.maxPower or value == "MAX" then
                -- Um bonus finito acima das faixas do pack faz o jogo aplicar o proprio teto.
                value = 1000000000
            else
                if field[1] == "health" then
                    value = value * 2
                elseif field[2]:sub(-3) == "(%)" then
                    value = value / 100
                end
                value = math.min(value, 1000000000)
            end
            stats[#stats + 1] = {field[6], value}
        end
    end
    return stats
end

local function session(mode, bossName, finisherName, profile, hud, control)
    if control and control.stop then return "Combate cancelado." end
    if not validNick(bossName) then error("Informe o nick de Aethrys.", 0) end
    if mode == "iniciar" and (not validNick(finisherName) or bossName:lower() == finisherName:lower()) then
        error("Configure dois nicks diferentes.", 0)
    end
    local report
    local function announce(message)
        if hud then report = message else print(message) end
    end
    local stats = attributes(profile)
    local boss = "@a[name=" .. bossName .. ",limit=1]"
    local arena = encounter.runtime(profile, bossName)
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
        encounter.cleanup()
        cleanup(true)
        announce("Selo e buffs removidos.")
        return report
    end

    local finisher = "@a[name=" .. finisherName .. ",limit=1]"
    local combatModes = (profile.creativeTest and "" or ",gamemode=!creative") .. ",gamemode=!spectator"
    local nearby = "@a[name=" .. finisherName .. ",distance=.." .. profile.radius .. combatModes .. ",limit=1"
    local eligible = nearby .. "]"
    local requested = nearby .. ",scores={" .. ritual .. "=1..}]"
    local stopRequested, testRequested = false, false
    local activeBoss = "@a[name=" .. bossName .. combatModes .. ",limit=1]"
    local trigger = "/trigger " .. ritual
    local function battle()
        if not run("execute if entity " .. activeBoss) then
            error("Ative Teste no Criativo em Arena do Fim para usar esse modo.", 0)
        end
        if not run("execute if entity " .. finisher) then
            error("O finalizador precisa estar online ao iniciar.", 0)
        end
        if run("execute if data entity " .. boss .. " " .. offhand) then
            error("Libere a mao secundaria de Aethrys antes de iniciar.", 0)
        end
        for _, objective in ipairs({
            {totems, "minecraft.used:minecraft.totem_of_undying"},
            {ritual, "trigger"},
        }) do
            requireCommand("scoreboard objectives add " .. objective[1] .. " " .. objective[2])
            created[#created + 1] = objective[1]
        end
        arena.start()
        requireCommand("scoreboard players set " .. boss .. " " .. totems .. " 0")
        requireCommand("item replace entity " .. boss .. " weapon.offhand with " .. totem .. seal)
        equipped = true
        for _, stat in ipairs(stats) do
            requireCommand(("attribute %s %s modifier add %s aethrys %.6f add"):format(
                boss, stat[1], modifier, stat[2]))
            applied[#applied + 1] = stat
        end
        requireCommand("effect give " .. boss .. " minecraft:instant_health 1 20 true")
        if not hud then
            print("Aethrys ativo. Q encerra a luta.")
            print("Execucao: " .. finisherName .. " | " .. trigger)
        end
        local maxHp, nextMaxCheck = nil, 0
        tell(boss, "Selo do Fim ativo. Mantenha o totem na mao secundaria.", "light_purple")

        local phase = false
        local nextManaRefill = 0
        while not stopRequested and not (control and control.stop) and run("execute if entity " .. activeBoss) do
            local now = os.clock()
            if now >= nextMaxCheck then
                local _, _, value = run("attribute " .. boss .. " minecraft:generic.max_health get 100")
                if type(value) == "number" and value > 0 then maxHp = value end
                nextMaxCheck = now + 1
            end
            local _, _, hp = run("data get entity " .. boss .. " Health 100")
            if type(hp) ~= "number" then error("Falha ao consultar a vida de Aethrys.", 0) end
            if hp <= 0 then
                announce("Aethrys morreu antes da execucao do selo.")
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
            if (profile.maxPower or profile.mana == "MAX") and os.clock() >= nextManaRefill then
                run("effect give " .. boss .. " irons_spellbooks:instant_mana 1 19 true")
                nextManaRefill = os.clock() + 1
            end
            maxHp = math.max(maxHp or hp, hp)
            arena.tick(hp, maxHp, phase)
            if testRequested or (control and control.test) then
                testRequested = false
                if control then control.test = false end
                arena.testHit(hp, maxHp)
            end
            if control then
                control.status = ("%s | %.1f/%.1f coracoes"):format(
                    phase and "Selo aberto" or "Combate ativo", hp / 200, maxHp / 200)
                if control.cast then
                    control.cast = false
                    control.status = encounter.castFirst(profile)
                end
            end
            if hud then hud(hp, maxHp, phase, trigger) end
            if phase then
                -- Renovacao curta para a protecao expirar sozinha se o computador parar.
                run("effect give " .. boss .. " minecraft:resistance 2 4 true")
                if run("execute at " .. boss .. " if entity " .. requested .. " run kill " .. boss) then
                    announce("Selo do Fim concluido por " .. finisherName .. ".")
                    return
                end
                run("execute at " .. boss .. " unless entity " .. eligible .. " if score " .. finisherName ..
                    " " .. ritual .. " matches 1.. run scoreboard players set " .. finisherName .. " " .. ritual .. " 0")
                run("execute at " .. boss .. " run scoreboard players enable " .. eligible .. " " .. ritual)
            end
            if not run("execute if data entity " .. boss .. " " .. sealed) then
                if run("execute if data entity " .. boss .. " " .. offhand) then
                    announce("Combate encerrado: a mao secundaria foi ocupada.")
                    return
                end
                if not phase then
                    announce("Combate encerrado: o totem saiu da mao secundaria.")
                    return
                end
                run("item replace entity " .. boss .. " weapon.offhand with " .. totem .. seal)
            end
            sleep(0.05)
        end
        if stopRequested or (control and control.stop) then
            announce("Combate encerrado pelo painel.")
        else
            announce("Combate encerrado: Aethrys saiu ou mudou de modo.")
        end
    end

    local ok, reason = pcall(parallel.waitForAny, battle, function()
        while true do
            local _, key = os.pullEvent("char")
            if key:lower() == "q" then stopRequested = true end
            if key:lower() == "t" and profile.creativeTest then testRequested = true end
        end
    end)
    arena.cleanup()
    cleanup(false)
    if not ok and tostring(reason) ~= "Terminated" then error(reason, 0) end
    if not run("execute if entity " .. boss) then
        announce("Aethrys saiu. Remova os buffs quando ele voltar.")
    end
    return report
end

-- Interface do terminal. A mesma paleta serve para o painel e para o combate.
local C = {
    bg = colors.black, panel = colors.gray, rose = colors.magenta,
    pale = colors.pink, dim = colors.lightGray, white = colors.white,
    wine = colors.red, violet = colors.purple,
}
local palette = {
    [C.bg] = 0x0D0917, [C.panel] = 0x211633, [C.rose] = 0xB992FF,
    [C.pale] = 0xE8D8FF, [C.dim] = 0xB7A6D0, [C.white] = 0xFFF8EE,
    [C.wine] = 0x392359, [C.violet] = 0x634195,
}
local colour = term.isColor()
local width, height

local function paint(x, y, value, fg, bg, size)
    if y < 1 or y > height or x > width then return end
    local available = math.min(size or width, width - x + 1)
    if available < 1 then return end
    value = tostring(value):sub(1, available)
    term.setCursorPos(x, y)
    term.setTextColor(colour and fg or (bg == C.violet and colors.black or colors.white))
    term.setBackgroundColor(colour and bg or (bg == C.violet and colors.white or colors.black))
    term.write(value .. string.rep(" ", available - #value))
end

local function frame(title, controls)
    width, height = term.getSize()
    term.setBackgroundColor(C.bg)
    term.setTextColor(C.white)
    term.clear()
    paint(1, 1, "  A E T H E R Y S", C.pale, C.wine)
    if width >= 40 then paint(width - 13, 1, "REGENTE DO FIM", C.white, C.wine, 14) end
    paint(2, 3, title, C.rose, C.bg)
    paint(1, 4, string.rep("-", width), C.violet, C.bg)
    paint(1, height, " " .. controls, C.dim, C.panel)
end

local function paragraph(x, y, size, value, fg, bg, last)
    for line in tostring(value):gmatch("[^\n]+") do
        local row = ""
        for word in line:gmatch("%S+") do
            if #row > 0 and #row + #word + 1 > size then
                if y > last then return end
                paint(x, y, row, fg, bg, size)
                y, row = y + 1, ""
            end
            while #word > size do
                if y > last then return end
                paint(x, y, word:sub(1, size), fg, bg, size)
                y, word = y + 1, word:sub(size + 1)
            end
            row = row == "" and word or row .. " " .. word
        end
        if y > last then return end
        paint(x, y, row, fg, bg, size)
        y = y + 1
    end
end

local function notice(title, message)
    while true do
        frame(title, "ENTER VOLTAR")
        paragraph(3, 6, width - 4, message, C.white, C.bg, height - 2)
        local event, code = os.pullEvent()
        if event == "key" and (code == keys.enter or code == keys.escape or code == keys.q) then return end
    end
end

local function selectRow(title, rows, selected, sidebar)
    while true do
        frame(title, "^/v NAVEGAR   ENTER ABRIR   ESC VOLTAR")
        local cap = math.max(1, height - 6)
        local top = math.max(1, selected - cap + 1)
        local split = sidebar and width >= 44
        local listWidth = split and math.floor(width * 0.47) or width - 4
        local last = math.min(#rows, top + cap - 1)
        for index = top, last do
            local row = rows[index]
            local active = index == selected
            local y = 6 + index - top
            local fg, bg = active and C.white or C.dim, active and C.violet or C.panel
            local value = row.value and tostring(row.value)
            if value and #value > listWidth - 12 then value = value:sub(1, math.max(1, listWidth - 15)) .. "..." end
            local room = value and listWidth - #value - 4 or listWidth - 3
            paint(2, y, (active and " > " or "   ") .. row.label:sub(1, math.max(0, room)), fg, bg, listWidth)
            if value then paint(2 + listWidth - #value - 1, y, value, fg, bg, #value) end
        end
        if split then sidebar(listWidth + 4, width - listWidth - 5, selected) end
        if last < #rows or top > 1 then
            paint(2, height - 1, ("%d/%d"):format(selected, #rows), C.dim, C.bg)
        end

        local event, a, b, c = os.pullEvent()
        if event == "key" then
            if a == keys.up or a == keys.w then selected = (selected - 2) % #rows + 1
            elseif a == keys.down or a == keys.s then selected = selected % #rows + 1
            elseif a == keys.enter or a == keys.numPadEnter or a == keys.right then return selected
            elseif a == keys.escape or a == keys.q or a == keys.left then return nil end
        elseif event == "mouse_click" and a == 1 and b >= 2 and b < 2 + listWidth then
            local clicked = top + c - 6
            if clicked >= top and clicked <= last then return clicked end
        elseif event == "mouse_scroll" then
            selected = math.max(1, math.min(#rows, selected + a))
        end
    end
end

local function inputField(title, label, description, current, mask)
    frame(title, "ENTER SALVAR   CAMPO VAZIO VOLTA")
    paint(3, 6, label, C.pale, C.bg, width - 4)
    paragraph(3, 8, width - 4, description, C.dim, C.bg, height - 5)
    paint(3, height - 3, "> ", C.white, C.violet, width - 4)
    term.setCursorPos(5, height - 3)
    return read(mask, nil, nil, current)
end

local function editNames(profile)
    local selected = 1
    while true do
        local choice = selectRow("JOGADORES", {
            {label = "Conta de Aethrys", value = profile.boss or "Definir"},
            {label = "Finalizador", value = profile.finisher or "Definir"},
        }, selected)
        if not choice then return end
        selected = choice
        local field = choice == 1 and "boss" or "finisher"
        local label = choice == 1 and "Conta de Aethrys" or "Finalizador"
        local name = inputField("JOGADORES", label, "Nick do Minecraft. Ate 16 caracteres.", profile[field])
        if name ~= "" then
            if validNick(name) then
                profile[field] = name
                saveProfile(profile)
            else
                notice("NICK INVALIDO", "Use letras, numeros ou sublinhado.")
            end
        end
    end
end

local function editGroup(profile, title, group)
    local selected = 1
    while true do
        local rows = {}
        for index, field in ipairs(group) do
            rows[index] = {label = field[2], value = tostring(profile[field[1]])}
        end
        local screenTitle = group ~= ritualFields and profile.maxPower and title .. " | PERFIL MANUAL" or title
        local choice = selectRow(screenTitle, rows, selected)
        if not choice then return end
        selected = choice
        local field = group[choice]
        local help = field[6] and "Use MAX para o teto do jogo, ou digite um bonus numerico."
            or ("Intervalo: %g a %g"):format(field[4], field[5])
        local value = inputField(screenTitle, field[2], help, tostring(profile[field[1]]))
        if value ~= "" then
            local entry = value:upper():match("^%s*(.-)%s*$")
            local newValue = entry == "MAX" and "MAX" or tonumber((entry:gsub(",", ".")))
            if validValue(newValue, field) then
                profile[field[1]] = newValue
                saveProfile(profile)
            else
                notice("VALOR INVALIDO", help)
            end
        end
    end
end

local function combatHUD(profile)
    local last
    return function(hp, maxHp, phase, trigger)
        local w, h = term.getSize()
        local state = table.concat({hp, maxHp, phase and 1 or 0, w, h}, "/")
        if last == state then return end
        last = state
        frame(phase and "SELO DO FIM ABERTO" or "COMBATE ATIVO",
            profile.creativeTest and "T GOLPE DE TESTE   Q ENCERRAR" or "Q ENCERRAR COMBATE")
        local size = width - 4
        local bar = math.max(1, math.min(size, math.floor((hp / maxHp) * size + 0.5)))
        paint(3, 6, ("VIDA   %.1f / %.1f coracoes"):format(hp / 200, maxHp / 200), C.pale, C.bg, size)
        paint(3, 7, "", C.white, C.panel, size)
        paint(3, 7, string.rep("=", bar), C.white, C.violet, bar)
        paint(3, 9, "Aethrys: " .. profile.boss, C.white, C.bg, size)
        paint(3, 10, "Finalizador: " .. profile.finisher, C.white, C.bg, size)
        if phase then
            paint(3, 12, trigger, C.white, C.wine, size)
            paint(3, 13, ("Alcance de execucao: %g blocos"):format(profile.radius), C.pale, C.bg, size)
        else
            paint(3, 12, ("O selo abre a %g coracoes ou com o totem."):format(profile.threshold), C.dim, C.bg, size)
        end
    end
end

local function menu(profile)
    local ui = {pick = selectRow, input = inputField, notice = notice, save = saveProfile, frame = frame}
    local routes = {
        {label = "Jogadores", detail = "Escolha a conta de Aethrys e quem pode finalizar a luta.",
            action = function() editNames(profile) end},
        {label = "Buffs fisicos", detail = "Vida, dano de ataque, armadura e resistencia a empurrao.",
            action = function() editGroup(profile, "BUFFS FISICOS", physical) end},
        {label = "Iron's Spells", detail = "Mana, poder magico e resistencias gerais, Ender e Eldritch.",
            action = function() editGroup(profile, "IRON'S SPELLS", magic) end},
        {label = "Selo do Fim", detail = "Vida necessaria para abrir o selo e alcance da execucao.",
            action = function() editGroup(profile, "SELO DO FIM", ritualFields) end},
        {label = "Iniciar combate", detail = "Aplica o perfil salvo e abre o painel de vida em combate.",
            action = function()
                frame("PREPARANDO COMBATE", "Q ENCERRAR COMBATE")
                local ok, result = pcall(session, "iniciar", profile.boss, profile.finisher, profile, combatHUD(profile))
                notice(ok and "COMBATE ENCERRADO" or "COMBATE INDISPONIVEL", result or "Buffs encerrados.")
            end},
        {label = "Arena do Fim", detail = "Barra do Regente e teste do combate no Criativo.",
            action = function() encounter.arenaMenu(profile, ui) end},
        {label = "Efeitos", detail = "Efeitos vanilla e modded, com nivel e duracao.",
            action = function() encounter.effectsMenu(profile, ui) end},
        {label = "Arsenal", detail = "Crie a arma do Regente, encantamentos e efeitos de acerto.",
            action = function() encounter.weaponMenu(profile, ui) end},
        {label = "Magias Ender", detail = "Prepare feiticos da escola Ender e entregue pergaminhos.",
            action = function() encounter.spellMenu(profile, ui) end},
        {label = "Ponte Pocket", detail = "Controle o combate de um Pocket com modem sem fio.",
            action = function()
                encounter.pocketMenu(profile, ui, function(control)
                    frame("PREPARANDO COMBATE", "Q ENCERRAR PONTE")
                    return session("iniciar", profile.boss, profile.finisher, profile, combatHUD(profile), control)
                end)
            end},
        {label = "Potencia", detail = "Alterne entre os tetos do jogo e os valores salvos no perfil manual.",
            action = function()
                local choice = selectRow("POTENCIA DOS BUFFS", {
                    {label = "Maxima", value = profile.maxPower and "Ativa" or nil},
                    {label = "Manual", value = not profile.maxPower and "Ativa" or nil},
                }, profile.maxPower and 1 or 2)
                if choice then
                    profile.maxPower = choice == 1
                    saveProfile(profile)
                end
            end},
        {label = "Remover buffs", detail = "Retira o selo e os modificadores da conta configurada.",
            action = function()
                local ok, result = pcall(session, "limpar", profile.boss, profile.finisher, profile, true)
                notice(ok and "BUFFS REMOVIDOS" or "FALHA AO REMOVER", result)
            end},
    }
    local function sidebar(x, size, selected)
        local route = routes[selected]
        for y = 6, math.min(16, height - 2) do paint(x, y, "", C.white, C.panel, size) end
        paint(x + 1, 6, profile.maxPower and "POTENCIA MAXIMA" or "PERFIL MANUAL", C.rose, C.panel, size - 2)
        paint(x + 1, 8, "Aethrys", C.dim, C.panel, size - 2)
        paint(x + 1, 9, profile.boss or "A definir", C.white, C.panel, size - 2)
        paint(x + 1, 10, "Finalizador", C.dim, C.panel, size - 2)
        paint(x + 1, 11, profile.finisher or "A definir", C.white, C.panel, size - 2)
        paragraph(x + 1, 13, size - 2, route.detail, C.pale, C.panel, math.min(16, height - 2))
    end
    local selected = 1
    while true do
        local choice = selectRow("PAINEL DE COMBATE", routes, selected, sidebar)
        if not choice then return end
        selected = choice
        routes[choice].action()
    end
end

local function openMenu(profile)
    local old = {}
    local previousFg, previousBg = term.getTextColor(), term.getBackgroundColor()
    if colour then
        for slot, value in pairs(palette) do
            old[slot] = {term.getPaletteColor(slot)}
            term.setPaletteColor(slot, value)
        end
    end
    local ok, reason = pcall(menu, profile)
    for slot, rgb in pairs(old) do term.setPaletteColor(slot, table.unpack(rgb)) end
    term.setTextColor(previousFg)
    term.setBackgroundColor(previousBg)
    term.clear()
    term.setCursorPos(1, 1)
    if not ok and tostring(reason) ~= "Terminated" then error(reason, 0) end
end

local mode, bossName, finisherName = ...
local profile = loadProfile()
if not mode then
    openMenu(profile)
elseif mode == "iniciar" or mode == "limpar" then
    session(mode, bossName or profile.boss, finisherName or profile.finisher, profile)
else
    print("aethrys | aethrys iniciar [AETHRYS FINALIZADOR] | aethrys limpar [AETHRYS]")
end
