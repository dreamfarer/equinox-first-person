-- Equinox First Person, the part that runs in the game: a UE4SS Lua mod.
--
-- F5 changes between the game's camera and the eyes of the character. The
-- eyes are a camera of the mod at the place of the eyes of the character, on
-- the horse and on foot. It looks where the game's own camera would: the
-- mouse and the stick turn it, with the game's settings. The horse is steered
-- as with the game's camera: looking around doesn't steer it, only the game's
-- own key for steering by the view does. The view stays level and doesn't
-- take the turns of the head in an animation.
--
-- The view exists on this computer only. `efp` in the console of the game
-- changes the view as the key does and says what the mod sees, see HELP below.
--
-- All of that is for the version of the game the mod was tried with. In
-- another one, the mod doesn't start, see "The version of the game" below.

local UEHelpers = require("UEHelpers")


local function log(text)
    print("[EquinoxFirstPerson] " .. text .. "\n")
end

-- The same message is logged once, not on every tick.
local logged = {}
local function log_once(text)
    if logged[text] then return end
    logged[text] = true
    log(text)
end

-- Runs a step that may fail after a game update. Says which one failed, once.
local function try(label, step)
    local ok, result = pcall(step)
    if not ok then
        log_once(label .. " failed: " .. tostring(result))
        return nil
    end
    return result
end

local function valid(object)
    return type(object) == "userdata" and object:IsValid()
end

---------------------------------------------------------------------------
-- The version of the game
--
-- The mod uses the game by the names that its parts have in one version of
-- it. After an update of the game, such a name may stand for something else,
-- and what was made for the version before can crash the game. So the mod
-- only starts in a build of the game it was tried with. In any other one,
-- nothing of this file below here is run: the mod says so in the main menu,
-- once, and that is all it does.
---------------------------------------------------------------------------

local folder = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+[/\\][^/\\]+$")
local game_build = nil -- the build of the game the mod runs in, for `efp debug`

do
    -- What the mod was tried with: the version as the game shows it, and how
    -- the game names its builds of it. The game writes both to its log when
    -- it starts ("ThunderHorse Version 1.10.2 Build ..."), and the name of the
    -- build is in build_id.txt in the folder of the game.
    --
    -- After an update of the game: try the mod in it, then set both. A build
    -- is added to the others if the mod is to run in all of them.
    local MADE_FOR = "1.10.2"
    local BUILDS = { ["22472-20261130T2154478399Z"] = true }

    -- What is said in the main menu comes from the game's own message box
    -- there: the layout of the main menu shows it.
    local MENU = "BP_EntryHUD_C" -- the game's HUD of the main menu; `RootLayout` is its layout
    local AFTER = 1    -- seconds from when the main menu is there to the message
    local SETTLED = 5  -- seconds after which a message that was shown has done no harm
    local GIVE_UP = 300 -- seconds without a main menu

    local function make_text(text)
        if type(FText) == "function" or type(FText) == "table" or type(FText) == "userdata" then
            local ok, result = pcall(FText, text)
            if ok and result then return result end
        end
        return UEHelpers.GetKismetTextLibrary():Conv_StringToText(text)
    end

    -- A build as it is logged: it is read from a file and from the game.
    local function plain(build)
        return (build:sub(1, 60):gsub("[^%w%.%-_+:]", "?"))
    end

    -- The build that build_id.txt names. It is in the folder of the game, the
    -- one above the folder that Binaries is in.
    local function build_in_file()
        local root = folder and folder:match("^(.*)[/\\][^/\\]+[/\\]Binaries[/\\]")
        local file = root and io.open(root .. "/build_id.txt", "r")
        if not file then return nil end
        local text = file:read(200) or ""
        file:close()
        text = text:gsub("^\239\187\191", ""):match("^%s*(.-)%s*$")
        return text ~= "" and text or nil
    end

    -- The build and the version that the game itself names: it reads them
    -- into its settings object of the version when it starts.
    local function build_in_game()
        local build, version
        pcall(function()
            local settings = StaticFindObject("/Script/ThunderHorse.Default__GameVersion")
            if not valid(settings) then return end
            local value = settings.Build
            if type(value) ~= "string" then value = value:ToString() end
            if type(value) == "string" and value ~= "" then build = value end
            version = string.format("%d.%d.%d", settings.Major, settings.Minor, settings.Hotfix)
        end)
        return build, build and version or nil
    end

    local in_file, in_game, version = build_in_file(), build_in_game()
    game_build = in_game or in_file
    if game_build then game_build = plain(game_build) end
    -- Both have to name a build that is known. One of them may be missing.
    local known = game_build ~= nil and (not in_file or BUILDS[in_file] == true) and (not in_game or BUILDS[in_game] == true)

    if not known then
        log(string.format("Not started: the mod was made for version %s of the game, and this is another one (build_id.txt: %s, the game: %s%s).",
            MADE_FOR, in_file and plain(in_file) or "not read", in_game and plain(in_game) or "not read", version and ", version " .. version or ""))

        local reason
        if not game_build then
            reason = "The mod can't find out which version of the game this is. It was made for version " .. MADE_FOR .. "."
        elseif version and version ~= MADE_FOR then
            reason = "The game is version " .. version .. " now, and this version of the mod was made for version " .. MADE_FOR .. "."
        else
            reason = "The game was updated since this version of the mod was made."
        end
        local message = reason .. " The mod stays switched off, so that it can't crash the game.\r\n\r\n"
            .. "Look for a new version of the mod at github.com/dreamfarer/equinox-first-person/releases."

        -- The message is a call into a game the mod doesn't know. Should the
        -- game end by it, the file below is still there at the next start,
        -- and the message isn't tried then: the game doesn't end by it at
        -- every start.
        local mark = folder and folder .. "/notice.txt"
        local left = mark and io.open(mark, "r")
        if left then
            left:close()
            os.remove(mark)
            log("The game ended while this was said in the main menu the last time: it isn't said this time.")
            return
        end

        local began, seen_at, shown_at, done = os.clock(), nil, nil, false
        local function step()
            local now = os.clock()
            if shown_at then
                if now - shown_at < SETTLED then return end
                if mark then os.remove(mark) end
                done = true
                return
            end
            local hud = FindFirstOf(MENU)
            local layout = valid(hud) and hud.RootLayout
            if not valid(layout) then
                seen_at = nil
                if now - began > GIVE_UP then done = true end
                return
            end
            seen_at = seen_at or now
            if now - seen_at < AFTER then return end
            local file = mark and io.open(mark, "w")
            if file then file:close() end
            shown_at = now
            layout:ShowMessageBox(make_text("First person"), make_text(message))
            log("Said in the main menu.")
        end
        local loop
        loop = LoopInGameThreadWithDelay(500, function()
            if not done then
                local ok, problem = pcall(step)
                if not ok then
                    -- The game didn't end by it: nothing has to be remembered.
                    if mark then os.remove(mark) end
                    done = true
                    log("It can't be said in the main menu: " .. tostring(problem))
                end
            end
            -- UE4SS calls this until it is told not to.
            if done and loop and type(CancelDelayedAction) == "function" then pcall(CancelDelayedAction, loop) end
        end)
        return
    end
end

local controller_cache
local function get_controller()
    if not valid(controller_cache) then controller_cache = FindFirstOf("ThunderPlayerController") end
    return valid(controller_cache) and controller_cache or nil
end

---------------------------------------------------------------------------
-- The view of the rider
--
-- The camera hangs on the last joint of the neck, which is where the head
-- turns on it, and the game moves it with that joint in every frame. From
-- there it is as far ahead and above as the eyes of the skeleton are, turned
-- as a head turns that looks where the view does: looking down brings the
-- eyes forward, over the chest.
--
-- It doesn't hang on the head and the head isn't asked where the eyes are,
-- because the head of the own character isn't drawn meanwhile, and the game
-- doesn't animate a bone that isn't drawn. The head and the eyes stand still
-- on the body from then on, where they were when the head was hidden, while
-- the body leans forward at a trot and a gallop.
--
-- On the horse the view turns as far as that of a person in the saddle: the
-- head on the neck, and the eyes in the head. On foot a person turns around,
-- so only up and down is limited. With the head, the hair and the hat of the
-- own character aren't drawn: the camera is inside of them. Those two still
-- throw their shadow.
--
-- The game doesn't look through that camera itself, but through a second one
-- of the mod, which has its lens on the lens at the eyes and so sees the
-- same. The game takes how the camera it looks through is turned for where
-- its own camera rests, behind the horse, and when a key that turns the horse
-- is let go, it turns the horse on until it faces that way (in the game's
-- files: `On Turn Input Released` of BP_PlayerMountBase reads
-- `DesiredViewRotation`, which ThunderPlayerCameraManager::ProcessDesiredView
-- takes from what it looks through). So the second camera goes with the body
-- of the horse, as the arm of the game's camera does, and the horse goes on
-- as it does with the game's camera. Was it the camera at the eyes, the horse
-- would turn to where the rider looks after every turn.
--
-- When the game shows something else, as a cutscene or its photo mode, the
-- mod lets it, and takes the view back when the game is back at the character.
---------------------------------------------------------------------------

local VIEW_KEY = "F5"
-- How far a healthy neck moves the head, and the eyes move in the head, in
-- degrees. A view reaches as far as both together.
local HEAD_TURN, HEAD_UP, HEAD_DOWN = 80, 60, 50
local EYES_TURN, EYES_UP, EYES_DOWN = 30, 25, 30
local VIEW_TURN, VIEW_UP, VIEW_DOWN = HEAD_TURN + EYES_TURN, HEAD_UP + EYES_UP, HEAD_DOWN + EYES_DOWN
local FIELD_OF_VIEW = 90
local HEAD_BONE = "BND_head"
-- What the head turns on. In the skeleton of the game the head starts
-- exactly at this joint, and the eyes are this far ahead of it and above it,
-- in cm (SKEL_BaseFemale_Body_Skeleton: BND_eye_L and BND_eye_R from BND_head).
local NECK_BONE = "BND_neck3"
local EYES_AHEAD, EYES_ABOVE = 6.8, 6.3
-- What is on the head of a character. These parts aren't drawn as a whole:
-- hair has bones of its own, which don't go with the head of the body.
local HEAD_PARTS = { "HairSlot", "HatSlot" }
local KEEP_WORLD, SNAP = 1, 2 -- EAttachmentRule

local key_pressed = false -- the key was pressed since the last tick
local wanted = false      -- first person is switched on
local view = nil          -- while the eyes are the view: { camera, lens, through, rides, controller, character, mesh, body, parts, hidden, headless }
local every_frame = false -- the view is turned on every frame, not only on every tick

-- An angle as one between -180 and 180.
local function turn_of(angle)
    return (angle + 180) % 360 - 180
end

-- Where the view looks, from where the controller looks: within what a
-- person can, around the heading of the body if one is given.
local function limit_view(pitch, yaw, body_yaw)
    pitch = math.max(-VIEW_DOWN, math.min(VIEW_UP, turn_of(pitch)))
    if body_yaw then
        yaw = body_yaw + math.max(-VIEW_TURN, math.min(VIEW_TURN, turn_of(yaw - body_yaw)))
    end
    return pitch, yaw
end

-- How the head is turned for a view: as far as the neck lets it. The eyes
-- turn the rest.
local function head_of(pitch, yaw, body_yaw)
    pitch = math.max(-HEAD_DOWN, math.min(HEAD_UP, pitch))
    if body_yaw then
        yaw = body_yaw + math.max(-HEAD_TURN, math.min(HEAD_TURN, turn_of(yaw - body_yaw)))
    end
    return pitch, yaw
end

-- Turns the camera to where the controller looks, and keeps the controller
-- within what a person can look at. The camera actor is the head: it turns on
-- the neck, and carries the lens where the eyes are. Called on every frame.
local function turn_view()
    if not view then return end
    local ok, problem = pcall(function()
        local controller, camera, lens = view.controller, view.camera, view.lens
        if not valid(controller) or not valid(camera) or not valid(lens) then return end
        local rotation = controller:GetControlRotation()
        local body_yaw = valid(view.body) and view.body:K2_GetActorRotation().Yaw or nil
        local pitch, yaw = limit_view(rotation.Pitch, rotation.Yaw, body_yaw)
        if math.abs(turn_of(pitch - rotation.Pitch)) > 0.01 or math.abs(turn_of(yaw - rotation.Yaw)) > 0.01 then
            controller:SetControlRotation({ Pitch = pitch, Yaw = yaw, Roll = 0 })
        end
        local head_pitch, head_yaw = head_of(pitch, yaw, body_yaw)
        camera:K2_SetActorRotation({ Pitch = head_pitch, Yaw = head_yaw, Roll = 0 }, false)
        lens:K2_SetWorldRotation({ Pitch = pitch, Yaw = yaw, Roll = 0 }, false, {}, true)
    end)
    if not ok then log_once("The view can't be turned: " .. tostring(problem)) end
end

-- Takes the head of the body and what is on it off the screen, or puts back
-- what was taken. A part that the game had hidden itself stays hidden.
local function show_head(shown)
    if not view then return end
    if valid(view.mesh) and (view.headless or not shown) then
        try("the head of the character", function()
            if shown then view.mesh:UnHideBoneByName(FName(HEAD_BONE)) else view.mesh:HideBoneByName(FName(HEAD_BONE), 0) end -- 0: nothing is done to its physics
            view.headless = not shown
        end)
    end
    if shown then
        for _, part in ipairs(view.hidden or {}) do
            if valid(part) then
                pcall(function()
                    part:SetVisibility(true, true)
                    part:SetCastHiddenShadow(false)
                    pcall(function() part:SetAffectIndirectLightingWhileHidden(false) end)
                end)
            end
        end
        view.hidden = {}
        return
    end
    for _, part in ipairs(view.parts or {}) do
        if valid(part) then
            try("what is on the head of the character", function()
                if not part:IsVisible() then return end
                part:SetCastHiddenShadow(true)
                pcall(function() part:SetAffectIndirectLightingWhileHidden(true) end) -- also in what mirrors it
                part:SetVisibility(false, true)
                view.hidden[#view.hidden + 1] = part
            end)
        end
    end
end

-- Lets the camera that the game looks through go with a body, and turn as it
-- is turned: the one the game would look at, the horse in the saddle and the
-- character on foot.
local function ride_on(body)
    if not view or not valid(view.through) or not valid(body) then return end
    if valid(view.rides) and view.rides:GetAddress() == body:GetAddress() then return end
    try("going with the body the game would look at", function()
        view.through:K2_AttachToComponent(body:K2_GetRootComponent(), FName("None"), SNAP, SNAP, KEEP_WORLD, false)
        view.rides = body
    end)
end

-- The body that the game would look at: the one the player moves.
local function body_of(controller, character)
    local ok, pawn = pcall(function() return controller.Pawn end)
    return ok and valid(pawn) and pawn or character
end

-- Whether the game looks at the character or the horse of the player, with
-- its own camera.
local function looks_at_player(controller, target)
    if not valid(target) then return false end
    local address = target:GetAddress()
    for _, name in ipairs({ "Pawn", "OwnedMountCharacter", "PlayerCharacter" }) do
        local ok, actor = pcall(function() return controller[name] end)
        if ok and valid(actor) and actor:GetAddress() == address then return true end
    end
    return false
end

-- Ends the view through the eyes. The game gets its camera back if it is
-- still at the eyes; the head is drawn again.
local function leave_eyes()
    local left = view
    if not left then return end
    show_head(true)
    view = nil
    try("giving the view back to the game", function()
        local controller = left.controller
        if not valid(controller) or not valid(left.through) then return end
        local target = controller:GetViewTarget()
        if not valid(target) or target:GetAddress() ~= left.through:GetAddress() then return end
        local pawn = controller.Pawn
        if not valid(pawn) then pawn = controller.PlayerCharacter end
        if valid(pawn) then controller:SetViewTargetWithBlend(pawn, 0.0, 0, 0.0, false) end
    end)
    for _, name in ipairs({ "through", "camera" }) do
        pcall(function()
            if valid(left[name]) then left[name]:K2_DestroyActor() end
        end)
    end
end

-- Hangs a camera on the neck of the character, with its lens where the eyes
-- are, and makes what that lens sees the view.
local function enter_eyes(controller, character)
    leave_eyes()
    return try("the view through the eyes", function()
        local world = UEHelpers.GetWorld()
        local class = StaticFindObject("/Script/Engine.CameraActor")
        local mesh = character.Mesh
        if not valid(world) or not valid(class) or not valid(mesh) then error("the game has no camera or the character no body", 0) end
        for _, bone in ipairs({ HEAD_BONE, NECK_BONE }) do
            if not mesh:DoesSocketExist(FName(bone)) then error("the character has no bone " .. bone, 0) end
        end

        local camera = world:SpawnActor(class, mesh:GetSocketLocation(FName(NECK_BONE)), { Pitch = 0, Yaw = 0, Roll = 0 })
        if not valid(camera) then error("the game didn't put a camera into the world", 0) end
        -- From here on `leave_eyes` takes out of the world what was put into it.
        view = { camera = camera, controller = controller, character = character:GetAddress(), mesh = mesh, parts = {}, hidden = {} }
        local lens = camera.CameraComponent
        view.lens = lens
        -- The camera goes with the joint but doesn't turn with it: `turn_view`
        -- turns it as the head, and the lens to where the view looks.
        camera:K2_GetRootComponent():SetAbsolute(false, true, true)
        camera:K2_AttachToComponent(mesh, FName(NECK_BONE), SNAP, KEEP_WORLD, KEEP_WORLD, false)
        lens:SetAbsolute(false, true, false)
        lens:K2_SetRelativeLocation({ X = EYES_AHEAD, Y = 0, Z = EYES_ABOVE }, false, {}, true)

        -- What the game looks through: its lens sits on the lens at the eyes,
        -- the camera itself goes with the body.
        local through = world:SpawnActor(class, mesh:GetSocketLocation(FName(NECK_BONE)), { Pitch = 0, Yaw = 0, Roll = 0 })
        if not valid(through) then error("the game didn't put a second camera into the world", 0) end
        view.through = through
        local sight = through.CameraComponent
        sight:SetConstraintAspectRatio(false) -- a camera of this kind has black bars otherwise
        sight:SetFieldOfView(FIELD_OF_VIEW)
        if sight:K2_AttachToComponent(lens, FName("None"), SNAP, SNAP, KEEP_WORLD, false) == false then
            error("the game didn't put the second camera at the eyes", 0)
        end
        ride_on(body_of(controller, character))
        if not valid(view.rides) then error("the second camera can't go with the body", 0) end

        for _, name in ipairs(HEAD_PARTS) do
            local ok, part = pcall(function() return character[name] end)
            if ok and valid(part) then view.parts[#view.parts + 1] = part end
        end
        turn_view()
        controller:SetViewTargetWithBlend(through, 0.0, 0, 0.0, false)
        show_head(false)
        return true
    end)
end

local tried = -100
local function tick()
    if key_pressed then
        key_pressed = false
        wanted = not wanted
        tried = -100
        log(wanted and "The view is the rider's." or "The view is the game's.")
    end
    if not wanted then return leave_eyes() end

    local controller = get_controller()
    local character = controller and controller.PlayerCharacter
    if not valid(character) then return leave_eyes() end -- between two maps
    local target = try("what the game looks at", function() return controller:GetViewTarget() end)
    local through_eyes = view ~= nil and valid(view.camera) and valid(view.through) and valid(view.mesh) and valid(target)
        and target:GetAddress() == view.through:GetAddress() and view.character == character:GetAddress()

    if not through_eyes then
        -- Another view than the player's is the game's choice, as a cutscene.
        if not looks_at_player(controller, target) then return leave_eyes() end
        if os.clock() - tried < 1 then return end
        if not enter_eyes(controller, character) then
            tried = os.clock() -- not on every tick
            return leave_eyes()
        end
    end

    -- In the saddle the body faces where the horse does.
    local mount = controller.OwnedMountCharacter
    local riding = valid(mount) and valid(try("GetRider", function() return mount:GetRider() end))
    view.body = riding and mount or nil
    ride_on(body_of(controller, character))
    if not every_frame then turn_view() end
end

local function safe_tick()
    local ok, problem = pcall(tick)
    if not ok then log_once("The game can't be called as expected, it was probably updated: " .. tostring(problem)) end
end

---------------------------------------------------------------------------
-- The console
---------------------------------------------------------------------------

local function describe(output)
    local function line(text)
        output:Log(text)
        log(text)
    end
    if view then
        try("describing the view", function()
            -- The neck is animated, the hidden head stands still on the body:
            -- how far it is from the neck says how far the body has leaned.
            local neck, head, eyes = view.mesh:GetSocketLocation(FName(NECK_BONE)), view.mesh:GetSocketLocation(FName(HEAD_BONE)), view.lens:K2_GetComponentLocation()
            local function apart(a, b)
                return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 + (a.Z - b.Z) ^ 2)
            end
            line(string.format("eyes: %.1f cm from the top of the neck, the hidden head is read %.1f cm from there, head hidden %s, parts on the head hidden %d of %d",
                apart(eyes, neck), apart(head, neck), tostring(view.mesh:IsBoneHiddenByName(FName(HEAD_BONE))), #view.hidden, #view.parts))
            -- The horse is turned on to here when a key that turns it is let
            -- go: it has to be where the body faces, not where the view looks.
            line(string.format("steering: what the game looks through is turned %.1f degrees from the body it goes with, the view %.1f",
                math.abs(turn_of(view.through:K2_GetActorRotation().Yaw - view.rides:K2_GetActorRotation().Yaw)),
                math.abs(turn_of(view.controller:GetControlRotation().Yaw - view.rides:K2_GetActorRotation().Yaw))))
        end)
    end
    line("game: build " .. tostring(game_build))
    line(string.format("view: %s, turned %s", view and (view.body and "the rider's, in the saddle" or "the rider's, on foot")
        or wanted and "the rider's once the game looks at the character" or "the game's", every_frame and "every frame" or "every tick"))
end

local HELP = {
    "efp view         the view of the rider or the game's camera, as the F5 key",
    "efp debug        what the mod sees, also written to UE4SS.log",
}

RegisterConsoleCommandHandler("efp", function(_, parameters, output)
    local command = parameters[1]
    if command == "view" then
        key_pressed = true
    elseif command == "debug" then
        describe(output)
    else
        for _, text in ipairs(HELP) do output:Log(text) end
    end
    return true
end)

LoopInGameThreadWithDelay(30, safe_tick)
-- The key is pressed outside of the game's own thread: it is acted on in the tick.
if type(RegisterKeyBind) == "function" and type(Key) == "table" and Key[VIEW_KEY] then
    RegisterKeyBind(Key[VIEW_KEY], function() key_pressed = true end)
else
    log("This UE4SS has no keys: the view is changed with `efp view` in the console.")
end
-- A view that is turned on every tick only would stutter.
if type(LoopInGameThreadAfterFrames) == "function" and EngineTickAvailable ~= false then
    every_frame = pcall(LoopInGameThreadAfterFrames, 1, turn_view)
end
log("Started. " .. VIEW_KEY .. " changes the view.")
