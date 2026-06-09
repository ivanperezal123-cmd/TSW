-- ══════════════════════════════════════════════════════════════════════════════
-- BOTELE GUI — Telekinesis de bots v1
-- Pegá este bloque al FINAL de tlegui.lua (después del último print)
--
-- Qué agrega:
--   • Botón "🤖 BOTS: OFF" en la GUI principal de tlegui (mismos colores/estilo)
--   • B + Click para seleccionar/deseleccionar bots del servidor
--   • Los bots seleccionados "flotan" adelante del jugador igual que los objetos
--   • Botón "☠ RAGDOLL" para activar/desactivar ragdoll en todos los bots seleccionados
--   • Botón "🗑 LIMPIAR BOTS" para soltar a todos
--   • Los bots se mueven siguiendo la posición del mouse/cámara (misma lógica que tlegui)
--   • No interfiere con ningún comando existente de tlegui ni de botz
-- ══════════════════════════════════════════════════════════════════════════════

-- ── Guardia: no cargar dos veces ─────────────────────────────────────────────
if _G.boteleloaded then return end
_G.boteleloaded = true

local BOTELE_SERVER = "http://127.0.0.1:5757"

-- Reutilizar servicios ya declarados en tlegui
local _BPlayers        = game:GetService("Players")
local _BRunService     = game:GetService("RunService")
local _BUserInput      = game:GetService("UserInputService")
local _BLocalPlayer    = _BPlayers.LocalPlayer
local _BCharacter      = _BLocalPlayer.Character or _BLocalPlayer.CharacterAdded:Wait()
local _BHRP            = _BCharacter:WaitForChild("HumanoidRootPart")

-- Actualizar referencias al respawnear
_BLocalPlayer.CharacterAdded:Connect(function(c)
    _BCharacter = c
    _BHRP       = c:WaitForChild("HumanoidRootPart")
end)

-- ── HTTP helper ───────────────────────────────────────────────────────────────
local _bFn = request or (http and http.request) or nil

local function bPost(path, body)
    if not _bFn then return end
    task.spawn(function()
        pcall(_bFn, {
            Url     = BOTELE_SERVER .. path,
            Method  = "POST",
            Headers = {["Content-Type"] = "application/json"},
            Body    = body,
        })
    end)
end

local function bGet(path)
    if not _bFn then return nil end
    local ok, res = pcall(_bFn, {Url = BOTELE_SERVER .. path, Method = "GET"})
    if ok and res and res.StatusCode == 200 then return res.Body end
    return nil
end

-- ── Lista de bots conocidos (desde el servidor) ───────────────────────────────
local boteleBotList = {}  -- { "botname", ... }

local function boteleRefreshBotList()
    local body = bGet("/botele/bots")
    if not body then return end
    local new = {}
    -- parsear JSON array de strings
    for name in body:gmatch('"([^"]+)"') do
        -- filtrar el campo "bots" que también aparece como key
        if name ~= "bots" then
            table.insert(new, name:lower())
        end
    end
    boteleBotList = new
end

-- Cargar lista al inicio
task.spawn(boteleRefreshBotList)

-- ── Estado BOTELE ─────────────────────────────────────────────────────────────
local boteleActive      = false   -- modo botele encendido/apagado
local boteleSelected    = {}      -- { botname = true } bots seleccionados
local boteleCount       = 0       -- cantidad de bots seleccionados
local boteleRagdoll     = false   -- ragdoll activo en los bots seleccionados
local boteleBoxes       = {}      -- { botname = SelectionBox }
local boteleClickConn   = nil     -- conexión de B+Click

-- Altura de flotación (studs por encima del HRP del owner, igual que tlegui)
local BOTELE_HEIGHT = 4
-- Distancia frontal
local BOTELE_DIST   = 6
-- Espaciado lateral entre bots (cuando hay varios)
local BOTELE_SPREAD = 3

-- ── Verificar si un jugador es un bot conocido ────────────────────────────────
local function boteleIsBot(playerName)
    local low = playerName:lower()
    for _, n in ipairs(boteleBotList) do
        if n == low then return true end
    end
    -- También buscar en bots_seen consultando /botele/bots
    -- Si el jugador está en el server y en la lista → es bot
    return false
end

-- ── SelectionBox para bots seleccionados (igual estilo que tlegui: naranja) ──
local function boteleAddBox(botName)
    if boteleBoxes[botName] then return end
    local p = _BPlayers:FindFirstChild(botName)
    local char = p and p.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local box = Instance.new("SelectionBox")
    box.Color3 = Color3.fromRGB(255, 100, 0)  -- naranja igual que tlegui
    box.LineThickness = 0.06
    box.SurfaceTransparency = 0.7
    box.Adornee = char
    box.Parent  = workspace
    boteleBoxes[botName] = box
end

local function boteleRemoveBox(botName)
    local box = boteleBoxes[botName]
    if box then
        pcall(function() box:Destroy() end)
        boteleBoxes[botName] = nil
    end
end

-- ── Seleccionar / deseleccionar bot ───────────────────────────────────────────
local function boteleSelect(botName)
    botName = botName:lower()
    if boteleSelected[botName] then return end
    boteleSelected[botName] = true
    boteleCount = boteleCount + 1
    boteleAddBox(botName)
    print("[BOTELE] seleccionado: " .. botName)
end

local function boteleDeselect(botName)
    botName = botName:lower()
    if not boteleSelected[botName] then return end
    boteleSelected[botName] = nil
    boteleCount = boteleCount - 1
    boteleRemoveBox(botName)
    -- Limpiar posición en el servidor
    bPost("/botele/clear/" .. botName, "{}")
    print("[BOTELE] deseleccionado: " .. botName)
end

local function botelea_deselectAll()
    for name in pairs(boteleSelected) do
        boteleRemoveBox(name)
        bPost("/botele/clear/" .. name, "{}")
    end
    boteleSelected = {}
    boteleCount = 0
    -- Apagar ragdoll también
    if boteleRagdoll then
        boteleRagdoll = false
    end
    print("[BOTELE] todos deseleccionados")
end

-- ── Ragdoll toggle ────────────────────────────────────────────────────────────
local function boteleSetRagdoll(val)
    boteleRagdoll = val
    for name in pairs(boteleSelected) do
        bPost("/botele/ragdoll/" .. name,
            string.format('{"ragdoll":%s}', val and "true" or "false"))
    end
    print("[BOTELE] ragdoll → " .. (val and "ON" or "OFF"))
end

-- ── Detectar B + Click en el mundo ────────────────────────────────────────────
local function boteleConnectClick()
    if boteleClickConn then return end
    boteleClickConn = _BUserInput.InputBegan:Connect(function(inp, gp)
        if gp then return end
        if inp.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        -- Verificar que B esté presionada
        if not _BUserInput:IsKeyDown(Enum.KeyCode.B) then return end

        -- Raycast desde cámara
        local cam = workspace.CurrentCamera
        if not cam then return end
        local mousePos = _BUserInput:GetMouseLocation()
        local ray      = cam:ViewportPointToRay(mousePos.X, mousePos.Y)
        local rcParams = RaycastParams.new()
        rcParams.FilterType = Enum.RaycastFilterType.Exclude
        local excl = {}
        if _BLocalPlayer.Character then table.insert(excl, _BLocalPlayer.Character) end
        rcParams.FilterDescendantsInstances = excl

        local result = workspace:Raycast(ray.Origin, ray.Direction * 500, rcParams)
        if not result then return end

        -- Buscar a qué jugador pertenece la parte tocada
        local hitPart = result.Instance
        local hitModel = hitPart
        -- Subir hasta encontrar el Model del personaje
        local parent = hitPart.Parent
        while parent and parent ~= workspace do
            hitModel = parent
            parent   = parent.Parent
        end

        -- ¿Es el personaje de un jugador?
        local hitPlayer = nil
        for _, p in ipairs(_BPlayers:GetPlayers()) do
            if p.Character == hitModel then
                hitPlayer = p
                break
            end
        end

        if not hitPlayer then return end
        if hitPlayer == _BLocalPlayer then return end

        -- Refrescar lista de bots si es necesario y verificar
        local isBot = boteleIsBot(hitPlayer.Name)
        if not isBot then
            -- Intentar refrescar y verificar de nuevo
            boteleRefreshBotList()
            task.wait(0.1)
            isBot = boteleIsBot(hitPlayer.Name)
        end

        if not isBot then
            print("[BOTELE] " .. hitPlayer.Name .. " no es un bot conocido")
            return
        end

        -- Toggle selección
        local low = hitPlayer.Name:lower()
        if boteleSelected[low] then
            boteleDeselect(low)
        else
            boteleSelect(low)
        end
    end)
end

local function boteleDisconnectClick()
    if boteleClickConn then
        boteleClickConn:Disconnect()
        boteleClickConn = nil
    end
end

-- ── Loop de envío de posiciones (Heartbeat) ────────────────────────────────────
-- Calcula la posición destino para cada bot seleccionado y la envía al servidor.
-- Los bots se distribuyen en abanico delante del owner.
local boteleLastSendTime = 0
local BOTELE_SEND_RATE   = 0.05  -- enviar cada 0.05s = 20 veces/seg

_BRunService.Heartbeat:Connect(function()
    if not boteleActive or boteleCount == 0 then return end

    local now = tick()
    if now - boteleLastSendTime < BOTELE_SEND_RATE then return end
    boteleLastSendTime = now

    local hrp = _BHRP
    if not hrp then return end

    local cam = workspace.CurrentCamera
    if not cam then return end

    -- Dirección frontal (plana, sin pitch)
    local lookVec = cam.CFrame.LookVector
    local flatLook = Vector3.new(lookVec.X, 0, lookVec.Z)
    if flatLook.Magnitude < 0.01 then flatLook = Vector3.new(0, 0, -1) end
    flatLook = flatLook.Unit

    -- Perpendicular (para esparcir los bots lateralmente)
    local rightVec = Vector3.new(flatLook.Z, 0, -flatLook.X)

    -- Posición base: delante + arriba del owner
    local basePos = hrp.Position
        + flatLook * BOTELE_DIST
        + Vector3.new(0, BOTELE_HEIGHT, 0)

    -- Distribuir bots: si hay N bots, los ponemos en fila centrada
    local names = {}
    for name in pairs(boteleSelected) do
        table.insert(names, name)
    end
    local n = #names
    if n == 0 then return end

    for i, name in ipairs(names) do
        -- offset lateral: centrado en 0
        -- i=1 → offset = -(n-1)/2 * SPREAD
        -- i=n → offset = +(n-1)/2 * SPREAD
        local lateralOffset = (i - 1 - (n - 1) / 2) * BOTELE_SPREAD
        local targetPos = basePos + rightVec * lateralOffset

        local body = string.format(
            '{"x":%.4f,"y":%.4f,"z":%.4f}',
            targetPos.X, targetPos.Y, targetPos.Z
        )
        bPost("/botele/pos/" .. name, body)
    end
end)

-- ── Actualizar SelectionBoxes cuando cambia el personaje del bot ──────────────
task.spawn(function()
    while true do
        task.wait(1)
        for name in pairs(boteleSelected) do
            local p    = _BPlayers:FindFirstChild(name)
            local char = p and p.Character
            local box  = boteleBoxes[name]
            if box and char and box.Adornee ~= char then
                box.Adornee = char
            end
        end
    end
end)

-- ══════════════════════════════════════════════════════════════════════════════
-- GUI — mismos colores y estilo que tlegui original
-- Se integra en el ScreenGui "TelekinesisGUI" que ya existe
-- ══════════════════════════════════════════════════════════════════════════════
pcall(function()
    local playerGui  = _BLocalPlayer:WaitForChild("PlayerGui")
    local screenGui  = playerGui:WaitForChild("TelekinesisGUI")
    local mainFrame  = screenGui:WaitForChild("MainPanel")

    -- ── Leer posición Y actual del último elemento para apilarnos debajo ──────
    -- El mainFrame tiene 262px de alto; expandimos y añadimos abajo.
    -- Calculamos el Y de los botones existentes para poner los nuevos justo debajo.
    -- Por seguridad, ponemos los botones a partir de Y=268 (justo debajo de los 262).

    local BASE_Y = 268  -- inicio de la sección botele

    -- Expandir el frame para hacer lugar
    mainFrame.Size = UDim2.new(0, 220, 0, BASE_Y + 130)

    -- ── Separador ────────────────────────────────────────────────────────────
    local sep = Instance.new("Frame")
    sep.Size             = UDim2.new(1, -10, 0, 1)
    sep.Position         = UDim2.new(0, 5, 0, BASE_Y - 6)
    sep.BackgroundColor3 = Color3.fromRGB(0, 160, 80)
    sep.BorderSizePixel  = 0
    sep.Parent           = mainFrame

    -- ── Label sección ─────────────────────────────────────────────────────────
    local sectionLbl = Instance.new("TextLabel")
    sectionLbl.Size             = UDim2.new(1, -10, 0, 14)
    sectionLbl.Position         = UDim2.new(0, 5, 0, BASE_Y + 2)
    sectionLbl.BackgroundTransparency = 1
    sectionLbl.Text             = "🤖 TELEKINESIS BOTS"
    sectionLbl.TextColor3       = Color3.fromRGB(0, 200, 100)
    sectionLbl.TextSize         = 9
    sectionLbl.Font             = Enum.Font.GothamBold
    sectionLbl.TextXAlignment   = Enum.TextXAlignment.Left
    sectionLbl.Parent           = mainFrame

    -- ── Botón toggle BOTS ON/OFF ──────────────────────────────────────────────
    local btnBotele = Instance.new("TextButton")
    btnBotele.Size             = UDim2.new(1, -10, 0, 26)
    btnBotele.Position         = UDim2.new(0, 5, 0, BASE_Y + 18)
    btnBotele.BackgroundColor3 = Color3.fromRGB(30, 8, 8)
    btnBotele.TextColor3       = Color3.fromRGB(120, 140, 190)
    btnBotele.TextSize         = 10
    btnBotele.Font             = Enum.Font.GothamBold
    btnBotele.Text             = "🤖 BOTS: OFF"
    btnBotele.Parent           = mainFrame
    do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,0); c.Parent = btnBotele end
    do local s = Instance.new("UIStroke"); s.Color = Color3.fromRGB(55,75,130); s.Thickness = 1; s.Parent = btnBotele end

    -- ── Label contador de bots seleccionados ──────────────────────────────────
    local botCountLbl = Instance.new("TextLabel")
    botCountLbl.Size             = UDim2.new(1, -10, 0, 14)
    botCountLbl.Position         = UDim2.new(0, 5, 0, BASE_Y + 46)
    botCountLbl.BackgroundTransparency = 1
    botCountLbl.Text             = "Bots: 0 | B+Click para seleccionar"
    botCountLbl.TextColor3       = Color3.fromRGB(100, 200, 255)
    botCountLbl.TextSize         = 9
    botCountLbl.Font             = Enum.Font.Gotham
    botCountLbl.TextXAlignment   = Enum.TextXAlignment.Left
    botCountLbl.TextWrapped      = true
    botCountLbl.Parent           = mainFrame

    -- ── Fila 2: RAGDOLL + LIMPIAR ─────────────────────────────────────────────
    local btnRagdoll = Instance.new("TextButton")
    btnRagdoll.Size             = UDim2.new(0.48, -3, 0, 26)
    btnRagdoll.Position         = UDim2.new(0, 5, 0, BASE_Y + 62)
    btnRagdoll.BackgroundColor3 = Color3.fromRGB(30, 8, 8)
    btnRagdoll.TextColor3       = Color3.fromRGB(180, 100, 100)
    btnRagdoll.TextSize         = 9
    btnRagdoll.Font             = Enum.Font.GothamBold
    btnRagdoll.Text             = "☠ RAGDOLL: OFF"
    btnRagdoll.Parent           = mainFrame
    do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,0); c.Parent = btnRagdoll end
    do local s = Instance.new("UIStroke"); s.Color = Color3.fromRGB(130,40,40); s.Thickness = 1; s.Parent = btnRagdoll end

    local btnClearBots = Instance.new("TextButton")
    btnClearBots.Size             = UDim2.new(0.48, -3, 0, 26)
    btnClearBots.Position         = UDim2.new(0.52, 3, 0, BASE_Y + 62)
    btnClearBots.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
    btnClearBots.TextColor3       = Color3.fromRGB(200, 100, 50)
    btnClearBots.TextSize         = 9
    btnClearBots.Font             = Enum.Font.GothamBold
    btnClearBots.Text             = "🗑 LIMPIAR"
    btnClearBots.Parent           = mainFrame
    do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,0); c.Parent = btnClearBots end
    do local s = Instance.new("UIStroke"); s.Color = Color3.fromRGB(100,50,20); s.Thickness = 1; s.Parent = btnClearBots end

    -- ── Botón REFRESH lista de bots ───────────────────────────────────────────
    local btnRefresh = Instance.new("TextButton")
    btnRefresh.Size             = UDim2.new(1, -10, 0, 20)
    btnRefresh.Position         = UDim2.new(0, 5, 0, BASE_Y + 92)
    btnRefresh.BackgroundColor3 = Color3.fromRGB(8, 20, 8)
    btnRefresh.TextColor3       = Color3.fromRGB(60, 200, 100)
    btnRefresh.TextSize         = 9
    btnRefresh.Font             = Enum.Font.GothamBold
    btnRefresh.Text             = "↺ Actualizar lista de bots"
    btnRefresh.Parent           = mainFrame
    do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0,0); c.Parent = btnRefresh end
    do local s = Instance.new("UIStroke"); s.Color = Color3.fromRGB(30,100,40); s.Thickness = 1; s.Parent = btnRefresh end

    -- ── Funciones de refresh de UI ────────────────────────────────────────────
    local function refreshBoteleBtn()
        if boteleActive then
            btnBotele.Text             = "🤖 BOTS: ON"
            btnBotele.TextColor3       = Color3.fromRGB(80, 255, 120)
            btnBotele.BackgroundColor3 = Color3.fromRGB(8, 30, 8)
        else
            btnBotele.Text             = "🤖 BOTS: OFF"
            btnBotele.TextColor3       = Color3.fromRGB(120, 140, 190)
            btnBotele.BackgroundColor3 = Color3.fromRGB(30, 8, 8)
        end
    end

    local function refreshRagdollBtn()
        if boteleRagdoll then
            btnRagdoll.Text             = "☠ RAGDOLL: ON"
            btnRagdoll.TextColor3       = Color3.fromRGB(255, 60, 60)
            btnRagdoll.BackgroundColor3 = Color3.fromRGB(40, 8, 8)
        else
            btnRagdoll.Text             = "☠ RAGDOLL: OFF"
            btnRagdoll.TextColor3       = Color3.fromRGB(180, 100, 100)
            btnRagdoll.BackgroundColor3 = Color3.fromRGB(30, 8, 8)
        end
    end

    local function refreshCountLbl()
        local names = {}
        for n in pairs(boteleSelected) do table.insert(names, n) end
        if #names == 0 then
            botCountLbl.Text = "Bots: 0 | B+Click para seleccionar"
        else
            botCountLbl.Text = "Bots: " .. #names .. " → " .. table.concat(names, ", ")
        end
    end

    -- ── Lógica de botones ─────────────────────────────────────────────────────
    btnBotele.MouseButton1Click:Connect(function()
        boteleActive = not boteleActive
        if boteleActive then
            boteleConnectClick()
        else
            boteleDisconnectClick()
            botelea_deselectAll()
            refreshCountLbl()
            refreshRagdollBtn()
        end
        refreshBoteleBtn()
    end)

    btnRagdoll.MouseButton1Click:Connect(function()
        if boteleCount == 0 then return end
        boteleSetRagdoll(not boteleRagdoll)
        refreshRagdollBtn()
    end)

    btnClearBots.MouseButton1Click:Connect(function()
        botelea_deselectAll()
        boteleRagdoll = false
        refreshCountLbl()
        refreshRagdollBtn()
        -- Apagar ragdoll en el servidor también
        bPost("/botele/clearall", "{}")
    end)

    btnRefresh.MouseButton1Click:Connect(function()
        btnRefresh.Text = "⏳ Actualizando..."
        task.spawn(function()
            boteleRefreshBotList()
            task.wait(0.5)
            btnRefresh.Text = "↺ Actualizar lista de bots (" .. #boteleBotList .. ")"
            task.delay(3, function()
                btnRefresh.Text = "↺ Actualizar lista de bots"
            end)
        end)
    end)

    -- ── Loop de actualización del contador (cada 0.5s) ────────────────────────
    task.spawn(function()
        while true do
            task.wait(0.5)
            refreshCountLbl()
        end
    end)

    print("[BOTELE GUI] cargada ✅ — B+Click para seleccionar bots")
end)

print("[BOTELE] v1 cargado — telekinesis de bots lista")
