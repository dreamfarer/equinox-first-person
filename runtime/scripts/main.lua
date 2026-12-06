-- Equinox First Person, the part that runs in the game: a UE4SS Lua mod.
--
-- A key changes between the game's camera and the eyes of the character: N,
-- or the one that the player gives it in the game's editor for its keys. The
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
-- another one, the mod asks before it starts, see "The version of the game"
-- below.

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

-- A text as the game shows one.
local function make_text(text)
    if type(FText) == "function" or type(FText) == "table" or type(FText) == "userdata" then
        local ok, result = pcall(FText, text)
        if ok and result then return result end
    end
    return UEHelpers.GetKismetTextLibrary():Conv_StringToText(text)
end

---------------------------------------------------------------------------
-- The version of the game
--
-- The mod uses the game by the names that its parts have in one version of
-- it. After an update of the game, such a name may stand for something else,
-- and what was made for the version before can crash the game. Often it
-- still works. So the mod only starts by itself in a build of the game it
-- was tried with. In any other one, it asks in the main menu whether it is
-- to start all the same, and nothing of this file below here is run unless
-- the player says so.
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

    -- The question is asked as the main menu asks its own: its layout opens
    -- the game's box for a question, which is given its texts then. The main
    -- menu has that box loaded. The game calls ACCEPTED when the first of the
    -- two buttons was pressed, and has closed the box by then. The second
    -- button and the key to go back only close it. The second button is the
    -- one that the game puts the focus on.
    --
    -- The game shows one box at a time. The layout opens its boxes in its
    -- `ModalLayer`, which keeps them in its `WidgetList`: the box that is
    -- shown, those that it was opened over, and one that was closed until it
    -- has faded out. A box that another one is opened over is taken off the
    -- screen as one that is closed is, which puts the game's own words on its
    -- title and its buttons, and it is shown again when the other one is
    -- closed. So the question waits until the main menu holds no box, it is
    -- open for as long as the main menu holds its box, and it is given its
    -- texts again when it is shown again.
    local TITLE = "First person"
    local MENU = "BP_EntryHUD_C" -- the game's HUD of the main menu; `RootLayout` is its layout
    local BOX = "/Game/UserInterface/Widgets/General/WBP_Warning_Popup.WBP_Warning_Popup_C"
    local ACCEPTED = BOX .. ":BndEvt__WBP_Warning_Popup_Button_OK_K2Node_ComponentBoundEvent_3_CommonButtonBaseClicked__DelegateSignature"
    -- A button of that box is as wide as half of the box, which is enough for
    -- about 15 of the capital letters the game writes on it. The colours are
    -- the ones the game gives the two buttons itself.
    local LOAD, KEEP_OFF = "Load mod", "Keep mod off"
    local RED, GREEN = { R = 1.0, G = 0.125, B = 0.135, A = 1.0 }, { R = 0.116, G = 1.0, B = 0.323, A = 1.0 }
    local AFTER = 1    -- seconds from when the main menu is there, and holds no box, to the question
    local SETTLED = 5  -- seconds after which a box that was shown has done no harm
    local GIVE_UP = 300 -- seconds without a main menu

    -- This file is run a second time when the player says that the mod is to
    -- start, with this word: nothing is asked then.
    local AT_OWN_RISK = "at the player's own risk"
    local script = debug.getinfo(1, "S").source:match("^@(.+)$")
    local allowed = (...) == AT_OWN_RISK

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

    if not known and allowed then
        game_build = (game_build or "not known") .. ", which the mod wasn't made for"
    elseif not known then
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
        local NEW = "\r\n\r\nLook for a new version of the mod at github.com/dreamfarer/equinox-first-person/releases."
        local question = reason .. " The mod may work as before, but it <Highlight>may also crash the game</>." .. NEW
        -- What is said where the question can't be asked.
        local refusal = reason .. " The mod stays switched off, so that it can't crash the game." .. NEW

        -- The question is a call into a game the mod doesn't know. Should the
        -- game end by it, the file below is still there at the next start,
        -- and the question isn't tried then: the game doesn't end by it at
        -- every start.
        local mark = folder and folder .. "/notice.txt"
        local left = mark and io.open(mark, "r")
        if left then
            left:close()
            os.remove(mark)
            log("The game ended while this was asked in the main menu the last time: it isn't asked this time.")
            return
        end
        local function unmark()
            if mark then os.remove(mark) end
            mark = nil
        end

        local began, seen_at, shown_at, done = os.clock(), nil, nil, false
        local box, address, accepted = nil, nil, false -- the question while it is open, and whether its first button was pressed
        local stack, aside = nil, false -- what the main menu holds the question in, and whether it was seen off the screen
        local plainly = false -- the question can't be asked: it is only said that the mod is off
        local waits = false -- the main menu was seen with another box

        -- How many boxes the main menu holds in `layer`, and whether the one at
        -- `place` is among them. Fails where the game doesn't tell.
        local function held(layer, place)
            local list = valid(layer) and layer.WidgetList
            local number, found = valid(list) and list:GetArrayNum(), false
            if type(number) ~= "number" then error("the game doesn't tell which boxes its main menu holds", 0) end
            -- Not read beyond its end: UE4SS makes a list longer there.
            for index = 1, place and number or 0 do
                local one = list[index]
                if valid(one) and one:GetAddress() == place then found = true end
            end
            return number, found
        end

        local function write(popup)
            popup["Set Content"](popup, make_text(TITLE), make_text(question))
            popup["Set Accept Button"](popup, make_text(LOAD), RED)
            popup["Set Decline Button"](popup, make_text(KEEP_OFF), GREEN)
        end

        -- Opens the box with the question. Where the game can't ask it, this
        -- fails and leaves no box open.
        local function ask(layout)
            local class = StaticFindObject(BOX)
            if not valid(class) then error("the game doesn't have its box for a question", 0) end
            local layer = layout.ModalLayer
            held(layer)
            RegisterHook(ACCEPTED, function(context)
                if not address then return end
                local ok, pressed = pcall(function() return context:get() end)
                if ok and valid(pressed) and pressed:GetAddress() == address then accepted = true end
            end)
            local popup = layout["Push Modal"](layout, class)
            if not valid(popup) then error("the game didn't open its box for a question", 0) end
            local ok, problem = pcall(function()
                write(popup)
                local _, there = held(layer, popup:GetAddress())
                if not there then error("the game didn't open its box for a question where it holds its boxes", 0) end
                box, address, stack, aside = popup, popup:GetAddress(), layer, false
            end)
            if ok then return end
            -- A box that doesn't say what it asks, or of which the mod can't
            -- tell whether it is open, isn't left open.
            box, address, stack = nil, nil, nil
            pcall(function() popup:DeactivateWidget() end)
            error(problem, 0)
        end

        -- Runs this file again, from its top, as the player said: this time it
        -- is run to its end, which starts the mod.
        local function start()
            local again, problem = loadfile(assert(script, "the mod doesn't know where its file is"))
            if not again then error(problem, 0) end
            again(AT_OWN_RISK)
        end

        local function step()
            local now = os.clock()
            -- The game still runs a moment after it has shown the box.
            if shown_at and now - shown_at >= SETTLED then unmark() end
            if box then
                if not accepted then
                    local told, _, there = pcall(held, stack, address)
                    if told and there and valid(box) then
                        if not box:IsActivated() then
                            aside = true -- it is being closed, or another box was opened over it
                        elseif aside then
                            aside = false
                            if pcall(write, box) then
                                log("Another box was open over the question: it is shown again.")
                            else
                                pcall(function() box:DeactivateWidget() end)
                            end
                        end
                        return
                    end
                end
                box, address, stack, done = nil, nil, nil, true
                unmark()
                if not accepted then return log("The player keeps the mod off.") end
                log("The player lets the mod start in this version of the game.")
                local ok, problem = pcall(start)
                if not ok then log("The mod can't start: " .. tostring(problem)) end
                return
            end
            if shown_at then -- it was said without a question: no answer is waited for
                if now - shown_at >= SETTLED then done = true end
                return
            end
            local hud = FindFirstOf(MENU)
            local layout = valid(hud) and hud.RootLayout
            if not valid(layout) then
                seen_at = nil
                if now - began > GIVE_UP then done = true end
                return
            end
            -- Where the game doesn't tell what its main menu holds, the question
            -- isn't asked, see `ask`, and what is said instead doesn't wait.
            local told, open = pcall(function() return held(layout.ModalLayer) end)
            if told and open > 0 then
                if not waits then log("The main menu shows another box: the mod waits until it is closed.") end
                waits, seen_at = true, nil
                return
            end
            seen_at = seen_at or now
            if now - seen_at < AFTER then return end
            local file = mark and io.open(mark, "w")
            if file then file:close() end
            if not plainly then
                local ok, problem = pcall(ask, layout)
                if ok then
                    shown_at = now
                    return log("Asked in the main menu.")
                end
                -- Should a box have been opened for it, the game takes it off
                -- the screen first: the main menu is given its moment again.
                plainly, seen_at = true, now
                return log("It can't be asked in the main menu: " .. tostring(problem))
            end
            shown_at = now
            layout:ShowMessageBox(make_text(TITLE), make_text(refusal))
            log("Said in the main menu.")
        end
        local loop
        loop = LoopInGameThreadWithDelay(500, function()
            if not done then
                local ok, problem = pcall(step)
                if not ok then
                    -- The game didn't end by it: nothing has to be remembered.
                    unmark()
                    box, address, stack, done = nil, nil, nil, true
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
--
-- The game also turns its view to the player again while the eyes are the
-- view, and then they stay the view: nothing else is shown by that. It does
-- so when the character gets on the horse and at the end of getting off,
-- more than once each time: its controller begins a slow turn of the view to
-- the body the player moves from then on, the server tells the game of the
-- player the same, and the engine looks at a body that the player gets to
-- move (in the game's files: `BeginMountingActor` and `PNMS_PossessPawn` of
-- ThunderPlayerController call `SetViewTargetWithBlend`, over 1 and 0.75
-- seconds, which the server passes on with `ClientSetViewTarget`; the body
-- comes with `ClientRestart`). And it does so for the care of the horse that
-- has a camera of its own, as picking the hooves and brushing: the game looks
-- through that camera meanwhile, and at the character after it
-- (`TeleportPawn` and `EndActivity` of PlayerActivityComponent). Petting has
-- no such camera.
--
-- The view is taken back with the cameras that are there: in the game's own
-- call where the mod can be in that call (TURNS below), so that no frame is
-- drawn in between, and before the next frame otherwise. A turn that the game
-- begins slowly has hardly moved the view in that one frame. Taken back up to
-- a tick later, and with new cameras each time, the view flickered.
--
-- Getting off the horse ends with one frame in which the body isn't drawn
-- where it stands. Until then the character hangs on the saddle, and its body
-- is in a pose that is made for that: one that reaches down to the ground
-- beside the horse. Then the game puts the character on its feet, some way
-- off, a frame before the body gets the pose of one that stands. In that one
-- frame the pose reaches down from there, and the neck is in the ground, as
-- far below where it was as a person is tall. From behind the character it is
-- hardly seen; through its eyes it is a frame from inside the ground. It
-- comes between one and a few frames after the player has the body of the
-- character again.
--
-- So the camera lets go of the neck then, and stays where it is until the
-- body stands as it is drawn. From there it goes to the neck again over a
-- quarter of a second, hanging on it already: the character stands half a
-- metre from where getting off has shown it.
---------------------------------------------------------------------------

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
local KEEP_WORLD, SNAP = 1, 2 -- EAttachmentRule; to keep the place is 1 in EDetachmentRule too
-- The end of getting off, in cm. In the saddle the body of the character is
-- at the place of the character itself, on its feet it is half its height
-- below it: nearer than SEATED it is still placed as in the saddle. And the
-- body stands as it is drawn once the neck has moved less than STEADY against
-- the character from one frame to the next.
local SEATED, STEADY = 5, 10
-- In seconds: how long the camera waits at most for the body to stand, and
-- how long it takes to the neck again.
local HOLD_MOST, GLIDE = 2, 0.25
-- EAutoReceiveInput: the first player. A camera that is for a player keeps
-- the view when that player gets another body to move: the engine doesn't
-- look at the body then (APlayerController::AutoManageActiveCameraTarget, in
-- a game that is the client of a server, as this one always is).
local FOR_PLAYER = 1
-- What a character does, as the game has it: the care of the horse is of
-- this kind, and some of it has a camera of its own.
local ACTIVITY = "/Script/ThunderHorse.Activity"
-- The calls of the game in which it may turn its view to the player: the
-- server turns it, the player gets a body to move, the controller begins to
-- get the character on the horse or takes a body, and what a character does
-- has changed. The mod is in these calls, and takes the view back in them.
local TURNS = {
    "/Script/Engine.PlayerController:ClientSetViewTarget",
    "/Script/Engine.PlayerController:ClientRestart",
    "/Script/AdsMountingSystem.RiderControllerInterface:BeginMountingActor",
    "/Script/AdsMountingSystem.RiderControllerInterface:PNMS_PossessPawn",
    "/Script/ThunderHorse.ActivityComponent:OnRep_CurrentActivity",
}

local key_pressed = false -- the key was pressed since the last tick
local wanted = false      -- first person is switched on
local view = nil          -- while the eyes are the view: { camera, lens, through, rides, controller, character, actor, mesh, body, landing, parts, hidden, headless }
local every_frame = false -- the view is turned and kept on every frame, not only on every tick
local kept, kept_from = 0, nil -- how often the view was taken back from the game and from what the last time, for `efp debug`
local in_call = {}        -- the calls of TURNS that the mod is in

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

-- Whether an actor is something a character does. The game only looks at
-- that for the character of the player.
local activity_class
local function is_activity(actor)
    if not valid(activity_class) then activity_class = StaticFindObject(ACTIVITY) end
    if not valid(activity_class) then return false end
    local ok, result = pcall(function() return actor:IsA(activity_class) end)
    return ok and result == true
end

-- Whether the game looks at the player, with a camera of its own: at the
-- character or the horse, or at what the character does.
local function looks_at_player(controller, target)
    if not valid(target) then return false end
    local address = target:GetAddress()
    for _, name in ipairs({ "Pawn", "OwnedMountCharacter", "PlayerCharacter" }) do
        local ok, actor = pcall(function() return controller[name] end)
        if ok and valid(actor) and actor:GetAddress() == address then return true end
    end
    return is_activity(target)
end

-- Takes the view back when the game has turned it to the player, with the
-- cameras that are there. That also ends a slow turn that the game has begun:
-- while it turns, what it turns to is what it says it looks at. Called on
-- every frame, and in the calls of the game that turn its view.
local function keep_view()
    if not view then return end
    local ok, problem = pcall(function()
        local controller, through = view.controller, view.through
        if not valid(controller) or not valid(through) then return end
        local target = controller:GetViewTarget()
        if not valid(target) or target:GetAddress() == through:GetAddress() then return end
        if not looks_at_player(controller, target) then return end -- something else is shown: the tick lets it
        controller:SetViewTargetWithBlend(through, 0.0, 0, 0.0, false)
        kept = kept + 1
        local named, name = pcall(function() return target:GetFullName() end)
        kept_from = named and type(name) == "string" and name or nil
    end)
    if not ok then log_once("The view can't be kept: " .. tostring(problem)) end
end

local function apart(a, b)
    return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 + (a.Z - b.Z) ^ 2)
end

-- Hangs the camera on the neck, at the joint itself.
local function to_neck(camera, mesh)
    camera:K2_AttachToComponent(mesh, FName(NECK_BONE), SNAP, KEEP_WORLD, KEEP_WORLD, false)
end

-- The end of getting off, while `view.landing` is there: { held, pose, from,
-- off, over }. The camera lets go of the neck before the game puts the
-- character on its feet, stays where it is until the body stands as it is
-- drawn, and goes to the neck again from there. Called on every frame. The
-- calls of the game that the mod is in only make it let go, `only_let_go`:
-- the player gets the body of the character back in one of them, and that is
-- before the frame in which nothing may be drawn from the neck.
local function land(only_let_go)
    local landing = view and view.landing
    if not landing or landing.over then return end
    local ok, problem = pcall(function()
        local actor, mesh, camera = view.actor, view.mesh, view.camera
        if not valid(actor) or not valid(mesh) or not valid(camera) then return end
        local now = os.clock()
        if landing.from then
            if only_let_go then return end
            -- To the neck again: what the camera is off it gets less, slowly
            -- at both ends.
            local left = 1 - math.min(1, (now - landing.from) / GLIDE)
            left = left * left * (3 - 2 * left)
            camera:K2_GetRootComponent():K2_SetRelativeLocation({ X = landing.off.X * left, Y = landing.off.Y * left, Z = landing.off.Z * left }, false, {}, true)
            landing.over = left == 0
            return
        end
        local at = actor:K2_GetActorLocation()
        local seated = apart(at, mesh:K2_GetComponentLocation()) < SEATED
        if not landing.held then
            if not seated then
                landing.over = true -- on its feet already
                return
            end
            local pawn = view.controller.Pawn
            if (valid(pawn) and pawn:GetAddress() == view.character) or not valid(actor:GetAttachParentActor()) then
                camera:K2_DetachFromActor(KEEP_WORLD, KEEP_WORLD, KEEP_WORLD)
                landing.held = now
            end
            return
        end
        if only_let_go then return end
        -- Where the neck is from the character says which pose the body is in.
        local neck = mesh:GetSocketLocation(FName(NECK_BONE))
        local pose = { X = neck.X - at.X, Y = neck.Y - at.Y, Z = neck.Z - at.Z }
        local stands = not seated and landing.pose ~= nil and apart(pose, landing.pose) < STEADY
        landing.pose = pose
        if stands or now - landing.held > HOLD_MOST then
            -- On the neck again, but not at it yet: the game says how far off
            -- it the camera is, as the joint has it.
            camera:K2_AttachToComponent(mesh, FName(NECK_BONE), KEEP_WORLD, KEEP_WORLD, KEEP_WORLD, false)
            local off = camera:K2_GetRootComponent().RelativeLocation
            landing.from, landing.off = now, { X = off.X, Y = off.Y, Z = off.Z }
        end
    end)
    if not ok then
        log_once("The camera can't wait for the body at the end of getting off: " .. tostring(problem))
        landing.over = true
        pcall(function() to_neck(view.camera, view.mesh) end)
    end
end

-- Goes into the calls of the game that may turn its view to the player, to
-- take the view back right after them: no frame is drawn in between. A call
-- that the mod can't be in only means that the view is taken back before the
-- next frame instead.
local function watch_turns()
    if type(RegisterHook) ~= "function" then return end
    for _, name in ipairs(TURNS) do
        if not in_call[name] then
            -- Of the two functions, UE4SS calls the first one before the
            -- game's own and the second one after it.
            local ok, problem = pcall(RegisterHook, name, function() end, function()
                keep_view()
                land(true)
            end)
            in_call[name] = ok
            if not ok then log_once("The mod can't be in the game's call " .. name .. ": " .. tostring(problem)) end
        end
    end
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
        view = { camera = camera, controller = controller, character = character:GetAddress(), actor = character, mesh = mesh, parts = {}, hidden = {} }
        local lens = camera.CameraComponent
        view.lens = lens
        -- The camera goes with the joint but doesn't turn with it: `turn_view`
        -- turns it as the head, and the lens to where the view looks.
        camera:K2_GetRootComponent():SetAbsolute(false, true, true)
        to_neck(camera, mesh)
        lens:SetAbsolute(false, true, false)
        lens:K2_SetRelativeLocation({ X = EYES_AHEAD, Y = 0, Z = EYES_ABOVE }, false, {}, true)

        -- What the game looks through: its lens sits on the lens at the eyes,
        -- the camera itself goes with the body.
        local through = world:SpawnActor(class, mesh:GetSocketLocation(FName(NECK_BONE)), { Pitch = 0, Yaw = 0, Roll = 0 })
        if not valid(through) then error("the game didn't put a second camera into the world", 0) end
        view.through = through
        -- A game that doesn't take this still has the view taken back from
        -- it, in the call in which the player gets a body.
        try("a camera for the player", function() through.AutoActivateForPlayer = FOR_PLAYER end)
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
        watch_turns() -- from the first time on that the eyes are the view
        return true
    end)
end

---------------------------------------------------------------------------
-- The key
--
-- The key that changes the view is one of the game's keys. It has a row in
-- the game's editor for its keys (Settings, Controls, Keybinding), under
-- Gameplay, where the player gives it another key as any key of the game is
-- given one. The game saves that choice with its own, and says in the editor
-- when two rows have the same key.
--
-- The game keeps its keys as Unreal's Enhanced Input does. A context lists
-- actions with the key of each, and the key settings of the player hold the
-- key that was chosen instead. The editor has a list of contexts, and makes
-- a row for every key in them that is on the keyboard or the mouse and has
-- the game's settings for a key, with one of the game's headings (in the
-- game's files: `SetUp` and `SetupKeys` of WBP_Keybinding go through its
-- `InputMappingContext`). So the mod makes a context with one action and its
-- key, tells the key settings of the player about it as the editor does for
-- the game's own, and puts it into that list: into the one that an editor
-- gets its list from when the game makes it, and into an editor that was made
-- before that, which makes its rows again then. The game makes the rows
-- whenever the editor is opened. The list is seen to from when the mod
-- starts: the editor is also opened from the main menu, where there is no
-- character yet, and tells the key settings about the context itself then.
--
-- The game isn't given that context for its input: a mod can't be called
-- when the game finds an action pressed. Instead the mod reads from the key
-- settings which key the row has, as the row itself does (`GetCurrentKey` of
-- WBP_Keybinding_PC), and asks the controller of the player on every frame
-- whether that key is down. The controller knows of the keys that the game
-- gets, as the game's own keys do: not of one that is typed into the chat or
-- pressed in a menu.
--
-- The editor takes no F key for a row, and not some other keys, unless it is
-- the key that the row has from the game (`KeyBanlist` of WBP_Keybinding_PC).
-- So the key is one that the editor takes for every row, and that the game
-- doesn't use: a player who gave it away can choose it again.
--
-- Where the game's keys can't be used, as after an update of the game, the
-- view is changed with the key of UE4SS that changed it before the row.
---------------------------------------------------------------------------

local VIEW_KEY = "N"   -- the key until the player chooses another one, as Unreal names it
local SPARE_KEY = "F5" -- the key of UE4SS, for where the game's keys can't be used
-- What the game's key settings save the choice of the player by. With
-- another name here, everyone has the key above again.
local KEY_NAME = "EquinoxFirstPersonView"
local KEY_LABEL = "Toggle First Person" -- the row, named as the game names its own
local KEY_HEADING = "UI.KeybindCategory.Gameplay"
local EDITOR = "/Game/UserInterface/Widgets/Keybinding/WBP_Keybinding"
local OPENED = EDITOR .. ".WBP_Keybinding_C:BP_OnActivated"
local OWN = "/Engine/Transient" -- where Unreal has what isn't from a file
-- EObjectFlags, RF_MarkAsRootSet: Unreal keeps what was made with it, also
-- while nothing of the game uses it.
local KEPT = 0x80
local FIRST = 0 -- EPlayerMappableKeySlot: a row has one key
-- In seconds: how long after the key was read it is read again, and after
-- it couldn't be read, and how long after no player was found one is looked
-- for again.
local READ_AFTER, TRIED_AFTER, LOOKED_AFTER = 0.25, 5, 1

local has_spare = type(RegisterKeyBind) == "function" and type(Key) == "table" and Key[SPARE_KEY] ~= nil
local key = nil         -- while the game's keys are used: { name, at }, the key of the row and what the controller is asked for; a row without a key has neither
local key_down = nil    -- whether that key was down when the controller was asked the last time
local spare = false     -- the game's keys can't be used: the key of UE4SS changes the view
local context = nil     -- the context of the mod, with its key
local told = nil        -- the key settings that were told about the context
local in_editor = false -- the mod is in the call of the game that opens its editor
local read_at = 0       -- when the key is read the next time
local look_at = 0       -- when the player is looked for the next time, while there is none

local function part(path, what)
    local found = StaticFindObject(path)
    if not valid(found) then error("the game has no " .. what, 0) end
    return found
end

-- Something of the mod's own, of a class of the game. It is found where it
-- was made before: UE4SS can start a mod again.
local function own(class, name)
    local found = StaticFindObject(OWN .. "." .. name)
    if valid(found) then return found end
    found = StaticConstructObject(part(class, "class " .. class), part(OWN, "place for what isn't from a file"), FName(name), KEPT)
    if not valid(found) then error("the game didn't make something of its class " .. class, 0) end
    return found
end

-- The context of the mod: one action with its key. The action has the game's
-- settings for a key, which name the row and the heading it is under.
local function key_context()
    if valid(context) then return context end
    local action = own("/Script/EnhancedInput.InputAction", "EquinoxFirstPersonView")
    local settings = own("/Script/ThunderHorse.ThunderPlayerMappableKeySettings", "EquinoxFirstPersonViewKey")
    settings.Name = FName(KEY_NAME)
    settings.DisplayName = make_text(KEY_LABEL)
    settings.BindingCategory = { TagName = FName(KEY_HEADING) }
    action.PlayerMappableKeySettings = settings
    local made = own("/Script/EnhancedInput.InputMappingContext", "EquinoxFirstPersonKeys")
    if made.Mappings:GetArrayNum() == 0 then made:MapKey(action, { KeyName = FName(VIEW_KEY) }) end
    context = made
    return made
end

-- Puts the context into the list of an editor, unless it is in it. Says
-- whether it was put there now.
local function list_in(owner, made)
    local list, address = owner.InputMappingContext, made:GetAddress()
    local number = list:GetArrayNum()
    for index = 1, number do
        local one = list[index]
        if valid(one) and one:GetAddress() == address then return false end
    end
    list[number + 1] = made -- UE4SS makes a list longer that is written to beyond its end
    return true
end

-- Gives the editor the row, once the game has loaded its editor.
local function show_in_editor(made)
    local first = StaticFindObject(EDITOR .. ".Default__WBP_Keybinding_C") -- what an editor gets its list from
    if not valid(first) then return end
    list_in(first, made)
    if in_editor or type(RegisterHook) ~= "function" then return end
    in_editor = true -- tried once: a call that the game doesn't have isn't there later either
    -- UE4SS calls this after the game has opened its editor and made the rows.
    RegisterHook(OPENED, function(opened)
        local ok, problem = pcall(function()
            local editor = opened:get()
            if valid(editor) and valid(context) and list_in(editor, context) then editor:SetUp() end
        end)
        if not ok then log_once("An editor that the game made before can't be given the row: " .. tostring(problem)) end
    end)
end

-- The key that the row has, as Unreal names it, from the key settings of the
-- player: nil for a row without a key. Fails where the game's keys can't be
-- used.
local function read_key(controller, made)
    local library = part("/Script/Engine.Default__SubsystemBlueprintLibrary", "way to the input of a player")
    local input = library:GetLocalPlayerSubSystemFromPlayerController(controller,
        part("/Script/EnhancedInput.EnhancedInputLocalPlayerSubsystem", "input of a player that has key settings"))
    local settings = valid(input) and input.UserSettings
    if not valid(settings) then error("the game has no key settings for the player", 0) end
    -- Whether the key settings took it is seen below, not by what this call
    -- says: the editor doesn't go by that either.
    if told ~= settings:GetAddress() then
        settings:RegisterInputMappingContext(made)
        told = settings:GetAddress()
    end
    local profile = settings:GetCurrentKeyProfile()
    if not valid(profile) then error("the game's key settings have no keys of the player", 0) end
    local row = {}
    profile:K2_FindKeyMapping(row, { MappingName = FName(KEY_NAME), Slot = FIRST, NewKey = { KeyName = FName(VIEW_KEY) } })
    if not row.MappingName or row.MappingName:ToString() ~= KEY_NAME then
        told = nil -- they are told again the next time
        error("the game's key settings don't hold the key of the mod", 0)
    end
    local name = row.CurrentKey.KeyName:ToString()
    return name ~= "None" and name or nil
end

local function without_game_keys(problem)
    key, key_down, spare = nil, nil, true
    log_once("The game's keys can't be used: " .. tostring(problem))
    log_once(has_spare and SPARE_KEY .. " changes the view instead." or "This UE4SS has no keys either: the view is changed with `efp view` in the console.")
end

-- Sees to the row, and reads the key from the game's key settings, a few
-- times a second: the game may have loaded its editor, and the player may
-- have given the row another key. Called on every tick.
local function check_key()
    local now = os.clock()
    if now < read_at then return end
    read_at = now + READ_AFTER
    local NOBODY = false -- there is no character to look through the eyes of: the key isn't read
    local ok, name = pcall(function()
        local made = key_context()
        -- Without the row the key is still the one of the key settings.
        try("the row in the game's editor for its keys", function() show_in_editor(made) end)
        -- To look for a player that isn't there costs time.
        if not valid(controller_cache) then
            if now < look_at then return NOBODY end
            look_at = now + LOOKED_AFTER
        end
        local controller = get_controller()
        if not controller or not valid(controller.PlayerCharacter) then return NOBODY end
        return read_key(controller, made)
    end)
    if not ok then
        read_at = now + TRIED_AFTER
        return without_game_keys(name)
    end
    if name == NOBODY then return end
    if key and key.name == name and not spare then return end
    key, key_down, spare = { name = name, at = name and { KeyName = FName(name) } }, nil, false
    log(name and name .. " changes the view, as the game's key settings have it." or "No key changes the view: its row in the game's editor for its keys has none.")
end

-- Takes the key as pressed when the controller of the player says that it is
-- down and didn't say so before. Called on every frame.
local function watch_key()
    local controller = controller_cache
    if not key or not key.at or not valid(controller) then
        key_down = nil
        return
    end
    local ok, down = pcall(function() return controller:IsInputKeyDown(key.at) end)
    if not ok then
        read_at = math.huge -- what can't be asked for isn't read either
        return without_game_keys(down)
    end
    if down == true and key_down == false then key_pressed = true end
    key_down = down == true
end

local tried = -100
local function tick()
    check_key()
    if not every_frame then watch_key() end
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
    -- The eyes of this character are there to look through.
    local intact = view ~= nil and valid(view.camera) and valid(view.through) and valid(view.mesh)
        and view.character == character:GetAddress() and valid(view.controller) and view.controller:GetAddress() == controller:GetAddress()
    -- Also here, for a UE4SS that doesn't call the mod on every frame.
    if intact then keep_view() end
    local target = try("what the game looks at", function() return controller:GetViewTarget() end)
    local through_eyes = intact and valid(target) and target:GetAddress() == view.through:GetAddress()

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
    if riding then
        if view.landing then
            -- In the saddle again, wherever the camera was on its way.
            if view.landing.held and not view.landing.over then try("the camera on the neck", function() to_neck(view.camera, view.mesh) end) end
            view.landing = nil
        end
    elseif not view.landing and valid(try("what the character hangs on", function() return character:GetAttachParentActor() end)) then
        view.landing = {} -- getting off: the horse has no rider any more, and the character still hangs on it
    end
    ride_on(body_of(controller, character))
    if not every_frame then
        land()
        turn_view()
    end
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
    line("key: " .. (key and (key.name or "none") .. ", from the game's key settings"
        or spare and (has_spare and SPARE_KEY or "none") .. ", the game's keys can't be used" or "not read yet"))
    line(string.format("view: %s, turned %s", view and (view.body and "the rider's, in the saddle" or "the rider's, on foot")
        or wanted and "the rider's once the game looks at the character" or "the game's", every_frame and "every frame" or "every tick"))
    -- How often the game has turned its view to the player while the eyes
    -- were the view, and in how many of its calls that do so the mod is.
    local calls = 0
    for _, name in ipairs(TURNS) do
        if in_call[name] then calls = calls + 1 end
    end
    line(string.format("kept: the view was taken back from the game %d times%s, the mod is in %d of the game's %d calls that turn it",
        kept, kept_from and ", the last time from " .. kept_from or "", calls, #TURNS))
end

local HELP = {
    "efp view         the view of the rider or the game's camera, as the key for it",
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
-- The key of UE4SS only counts where the game's keys can't be used. It is
-- pressed outside of the game's own thread: it is acted on in the tick.
if has_spare then
    RegisterKeyBind(Key[SPARE_KEY], function()
        if spare then key_pressed = true end
    end)
end
-- A view that is turned on every tick only would stutter, and one that is
-- taken back from the game on every tick only would flicker.
if type(LoopInGameThreadAfterFrames) == "function" and EngineTickAvailable ~= false then
    every_frame = pcall(LoopInGameThreadAfterFrames, 1, function()
        watch_key()
        keep_view()
        land()
        turn_view()
    end)
end
log("Started. The view is changed with the key that its row has in the game's editor for its keys: " .. VIEW_KEY .. " until it is given another one.")
