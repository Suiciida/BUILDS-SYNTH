-- Aetherys | Controle remoto para Wireless Pocket Computer.
if not pocket then error("Use um Wireless Pocket Computer.", 0) end
local request, reply = "aetherys.control.v1", "aetherys.reply.v1"
local path = "/aetherys_pocket.cfg"
local profile = {}
if fs.exists(path) then
    local file = assert(fs.open(path, "r"))
    profile = textutils.unserialize(file.readAll()) or {}
    file.close()
end

local function modemSide()
    for _, side in ipairs(peripheral.getNames()) do
        if peripheral.hasType(side, "modem") and peripheral.call(side, "isWireless") then return side end
    end
end

local function heading(title)
    term.clear()
    term.setCursorPos(1, 1)
    if term.isColor() then term.setTextColor(colors.magenta) end
    print("A E T H E R Y S")
    if term.isColor() then term.setTextColor(colors.white) end
    print(title)
    print("")
end

local function config()
    heading("EMPARELHAMENTO")
    print("Pocket ID: " .. os.getComputerID())
    if profile.server then print("Command atual: " .. profile.server) end
    print("")
    print("ID do Command Computer")
    write("> ")
    local entry = read():match("^%s*(.-)%s*$")
    local target = entry == "" and profile.server or (entry:match("^%d+$") and tonumber(entry))
    if not target or target > 2147483647 then
        return "ID invalido. Digite o numero inteiro, ex. 23."
    end
    print("")
    print("Codigo da ponte")
    write("> ")
    local code = read("*")
    if code == "" and target == profile.server then code = profile.code or "" end
    if #code < 12 or #code > 80 or not code:match("^%S+$") then
        return "Codigo invalido. Use de 12 a 80 caracteres, sem espacos."
    end
    profile = {server = target, code = code}
    local file = assert(fs.open(path, "w"))
    file.write(textutils.serialize(profile))
    file.close()
    return "Command ID salvo: " .. target, true
end

local sequence = 0
local function send(action)
    if type(profile.server) ~= "number" or type(profile.code) ~= "string" then return "Configure a ponte primeiro." end
    sequence = sequence + 1
    local seq = os.epoch("utc") .. "-" .. sequence
    rednet.send(profile.server, {seq = seq, action = action, code = profile.code}, request)
    local deadline = os.clock() + 3
    while os.clock() < deadline do
        local sender, message = rednet.receive(reply, math.max(0.05, deadline - os.clock()))
        if not sender then break end
        if sender == profile.server and type(message) == "table" and message.seq == seq
            and type(message.status) == "string" then
            return message.status
        end
    end
    return "Sem resposta da ponte."
end

local function menu()
    local items = {
        {"Estado do combate", "status"}, {"Iniciar combate", "iniciar"},
        {"Encerrar combate", "parar"}, {"Golpe de teste", "teste"},
        {"Lancar primeira magia", "magia"}, {"Emparelhar"},
    }
    local selected, message = 1, "Abra a ponte no Command Computer."
    while true do
        heading("POCKET CONTROL")
        local width = term.getSize()
        for i, item in ipairs(items) do
            term.setCursorPos(1, 4 + i)
            if i == selected and term.isColor() then term.setBackgroundColor(colors.purple) end
            local row = ((i == selected and " > " or "   ") .. item[1]):sub(1, width)
            term.write(row .. string.rep(" ", width - #row))
            term.setBackgroundColor(colors.black)
        end
        term.setCursorPos(1, 12)
        print(message)
        term.setCursorPos(1, 18)
        print("^/v   ENTER   Q")
        local event, key = os.pullEvent()
        if event == "key" then
            if key == keys.up then selected = (selected - 2) % #items + 1
            elseif key == keys.down then selected = selected % #items + 1
            elseif key == keys.enter then
                local item = items[selected]
                if item[2] then
                    message = send(item[2])
                else
                    local saved, ok = config()
                    message = ok and (saved .. "\n" .. send("status")) or saved
                end
            elseif key == keys.q or key == keys.escape then
                return
            end
        end
    end
end

local side = modemSide()
if not side then error("Este Pocket precisa de um modem sem fio.", 0) end
local alreadyOpen = rednet.isOpen(side)
rednet.open(side)
local ok, message = pcall(menu)
if not alreadyOpen then rednet.close(side) end
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
if not ok and tostring(message) ~= "Terminated" then error(message, 0) end
