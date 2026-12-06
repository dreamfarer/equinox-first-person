-- Looks through the eyes without the game: the functions of UE4SS and the
-- objects of the game are replaced by stand-ins, then main.lua is run as the
-- game would.
--
--   lua tests/simulate.lua     from the root of the repository, Lua 5.4

local real_type = type
function type(value) -- stand-ins are tables, the game's objects are userdata
    if real_type(value) == "table" and rawget(value, "__object") then return "userdata" end
    return real_type(value)
end

local function object(fields)
    fields.__object = true
    fields.IsValid = fields.IsValid or function() return true end
    fields.GetAddress = function(self) return tostring(self) end
    return fields
end

local printed = {}

-- A body has a root, which what goes with the body hangs on.
local function body(fields)
    local root = object({})
    fields.K2_GetRootComponent = function() return root end
    return object(fields)
end
local heading = 0 -- where the horse faces
local horse = body({
    K2_GetActorRotation = function() return { Pitch = 0, Yaw = heading, Roll = 0 } end,
    GetRider = function() return object({}) end,
    GetFullName = function() return "BP_PlayerMount_C Horse" end,
})
-- The character of the player: a body with a neck and a head, and hair.
local neck_at = { X = 10, Y = 0, Z = 160 } -- the last joint of the neck, in the world
-- As in the game: in the saddle the character hangs on the horse, and its
-- body is placed where the character itself is. On its feet it hangs on
-- nothing, and the body is placed half the height of the character below it.
local actor_at, hangs_on, body_below = { X = 0, Y = 0, Z = 91.5 }, nil, 0
local function copy(place) return { X = place.X, Y = place.Y, Z = place.Z } end
local function head_mesh()
    return object({
        hidden = {},
        K2_GetComponentLocation = function() return { X = actor_at.X, Y = actor_at.Y, Z = actor_at.Z - body_below } end,
        DoesSocketExist = function(_, name) return name:find("BND_", 1, true) == 1 end,
        -- As in the game, a head that isn't drawn isn't animated: it stays
        -- where it was hidden, and only the neck is where the body is.
        GetSocketLocation = function(self, name)
            local at = name == "BND_head" and self.hidden.BND_head and self.head_at or neck_at
            return { X = at.X, Y = at.Y, Z = at.Z }
        end,
        HideBoneByName = function(self, name) self.hidden[name], self.head_at = true, neck_at end,
        UnHideBoneByName = function(self, name) self.hidden[name] = nil end,
        IsBoneHiddenByName = function(self, name) return self.hidden[name] == true end,
        visible = true,
        IsVisible = function(self) return self.visible end,
        SetVisibility = function(self, visible) self.visible = visible end,
        SetCastHiddenShadow = function(self, cast) self.shadow = cast end,
    })
end
local character = body({
    Mesh = head_mesh(), HairSlot = head_mesh(), HatSlot = head_mesh(),
    K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    K2_GetActorLocation = function() return copy(actor_at) end,
    GetAttachParentActor = function() return hangs_on end,
    GetFullName = function() return "BP_PlayerCharacter_C Character" end,
})
hangs_on = horse -- the test begins in the saddle
character.HatSlot.visible = false -- no hat is worn
local looking = { Pitch = 0, Yaw = 0, Roll = 0 } -- where the controller looks
local down = {} -- the keys that the game gets and that are down, as Unreal names them
local controller = object({
    IsInputKeyDown = function(_, key) return down[key.KeyName] == true end,
    OwnedMountCharacter = horse,
    PlayerCharacter = character,
    Pawn = horse,
    view_target = horse,
    GetViewTarget = function(self) return self.view_target end,
    SetViewTargetWithBlend = function(self, target) self.view_target = target end,
    GetControlRotation = function() return looking end,
    SetControlRotation = function(_, rotation) looking = rotation end,
})

-- A camera, as the game puts it into the world. What hangs on something is
-- where that is if its place was snapped to it, and turns with it if its
-- turn was.
local function place(self)
    if self.parent and self.parent.GetSocketLocation then
        local joint, off = self.parent:GetSocketLocation(self.socket), self.root.RelativeLocation
        return { X = joint.X + off.X, Y = joint.Y + off.Y, Z = joint.Z + off.Z }
    end
    return self.let_go_at or self.location
end
local function attach(self, parent, socket, location, rotation)
    local was = self.root and place(self)
    self.parent, self.socket, self.snapped, self.turns = parent, socket, location == 2, rotation == 2
    if self.root then -- an actor: snapped it is at the joint, else it stays where it is and its root says how far off the joint that is
        local off = { X = 0, Y = 0, Z = 0 }
        if location == 1 and parent.GetSocketLocation then
            local joint = parent:GetSocketLocation(socket)
            off = { X = was.X - joint.X, Y = was.Y - joint.Y, Z = was.Z - joint.Z }
        end
        self.root.RelativeLocation = off
    end
    return true
end
local function actor(class, location, rotation)
    local made
    local root = object({
        RelativeLocation = { X = 0, Y = 0, Z = 0 },
        SetAbsolute = function(_, location, rotation) made.absolute = { location, rotation } end,
        K2_SetRelativeLocation = function(self, off) self.RelativeLocation = off end,
    })
    made = object({
        class = class, location = location, rotation = rotation, root = root,
        CameraComponent = object({
            SetConstraintAspectRatio = function(self, constrained) self.constrained = constrained end, SetFieldOfView = function(self, angle) self.angle = angle end,
            SetAbsolute = function(self, location, rotation) self.absolute = { location, rotation } end,
            K2_SetRelativeLocation = function(self, place) self.relative = place end,
            K2_SetWorldRotation = function(self, new) self.rotation = new end,
            K2_GetComponentLocation = function(self) return { X = neck_at.X + self.relative.X, Y = neck_at.Y + self.relative.Y, Z = neck_at.Z + self.relative.Z } end,
            K2_AttachToComponent = attach,
        }),
        K2_GetRootComponent = function() return root end,
        K2_AttachToComponent = attach,
        K2_DetachFromActor = function(self, location)
            if location == 1 then self.let_go_at = place(self) end -- it stays where it is
            self.parent, self.socket, self.snapped = nil, nil, false
        end,
        K2_SetActorRotation = function(self, new) self.rotation = new end,
        -- As in the game: what turns with a body is turned as the body.
        K2_GetActorRotation = function(self)
            for _, mover in ipairs({ horse, character }) do
                if self.turns and self.parent == mover:K2_GetRootComponent() then return mover:K2_GetActorRotation() end
            end
            return self.rotation
        end,
        K2_DestroyActor = function(self) self.IsValid = function() return false end end,
    })
    return made
end
local spawned = {} -- the cameras of the mod, in the order it made them
local world = object({ SpawnActor = function(_, class, location, rotation)
    spawned[#spawned + 1] = actor(class, location, rotation)
    return spawned[#spawned]
end })

local commands, loop, frame, keys = {}, nil, nil, {}
function RegisterConsoleCommandHandler(name, callback) commands[name] = callback end
-- The loops that UE4SS runs for the mod, by what it knows each by. `loop` is
-- the one that was begun last, while it runs.
local loops, begun = {}, 0
function LoopInGameThreadWithDelay(_, callback)
    begun = begun + 1
    loops[begun], loop = callback, callback
    return begun
end
-- A loop that was ended isn't called again.
function CancelDelayedAction(handle)
    if loops[handle] == loop then loop = nil end
    loops[handle] = nil
end
function LoopInGameThreadAfterFrames(_, callback) frame = callback end
Key = { F5 = 0x74 }
function RegisterKeyBind(key, callback) keys[key] = callback end
-- A name of the game is its text here.
function FName(name) return name end
function string:ToString() return self end
-- A list of the game, as UE4SS gives it to a mod: one that is written to
-- beyond its end is made longer.
local function list_of(items)
    return setmetatable({ GetArrayNum = function() return #items end }, {
        __index = function(_, index) return items[index] end,
        __newindex = function(_, index, value) items[index] = value end,
    })
end
-- The game as the mod finds it when it starts: `version` is the game's
-- settings object of its version, and `menu` the HUD of its main menu while
-- the player is there.
local game = {}
-- That settings object, of a game that names this build and version.
function game.says(build, version)
    local major, minor, hotfix = version:match("^(%d+)%.(%d+)%.(%d+)$")
    return object({ Build = { ToString = function() return build end },
        Major = tonumber(major), Minor = tonumber(minor), Hotfix = tonumber(hotfix) })
end
-- What Unreal has that isn't from a file: the mod makes its key there.
local OWN = "/Engine/Transient"
local own = {}
-- The keys of the game. The key settings of the player hold a row for every
-- key of a context they were told about: the key that the game gives it, and
-- the one the player chose, which the game saves (`game.saved`). The editor
-- of the game for its keys has a list of contexts, and makes a row for every
-- key in it when it is opened; an editor gets its list from the first of its
-- kind (`game.editor`) when the game makes it. `game.keys` are the key
-- settings, of a game that has them.
local EDITOR = "/Game/UserInterface/Widgets/Keybinding/WBP_Keybinding"
local OPENED = EDITOR .. ".WBP_Keybinding_C:BP_OnActivated"
local function key_settings()
    local rows = {}
    return object({
        told = {},
        rows = rows,
        RegisterInputMappingContext = function(self, context)
            self.told[#self.told + 1] = context
            for _, mapping in ipairs(context.mappings) do
                local name = mapping.action.PlayerMappableKeySettings.Name
                rows[name] = { MappingName = name, DefaultKey = { KeyName = mapping.Key.KeyName }, CurrentKey = { KeyName = game.saved[name] or mapping.Key.KeyName } }
            end
            return false -- as the game's own does, whatever it has done
        end,
        GetCurrentKeyProfile = function()
            return object({ K2_FindKeyMapping = function(_, found, wanted)
                local row = rows[wanted.MappingName] or { MappingName = "None", CurrentKey = { KeyName = "None" } }
                for field, value in pairs(row) do found[field] = value end
            end })
        end,
    })
end
-- The game's own context, with its key for the radio.
local function game_context()
    local settings = object({ Name = "RadioToggle", DisplayName = "Toggle Radio ON/OFF", BindingCategory = { TagName = "UI.KeybindCategory.Gameplay" } })
    return object({ mappings = { { action = object({ PlayerMappableKeySettings = settings }), Key = { KeyName = "V" } } } })
end
-- An editor, with the contexts in its list. Opened, it makes its rows from
-- them, and UE4SS calls who listens to that after it.
local function editor_with(contexts)
    local items = {}
    for index, context in ipairs(contexts) do items[index] = context end
    return object({
        items = items,
        InputMappingContext = list_of(items),
        rows = {},
        made = 0, -- how often it has made its rows
        SetUp = function(self)
            self.rows, self.made = {}, self.made + 1
            for _, context in ipairs(items) do
                if not game.keys.rows[context.mappings[1].action.PlayerMappableKeySettings.Name] then game.keys:RegisterInputMappingContext(context) end
                for _, mapping in ipairs(context.mappings) do
                    local settings = mapping.action.PlayerMappableKeySettings
                    self.rows[#self.rows + 1] = { label = settings.DisplayName, heading = settings.BindingCategory.TagName, key = game.keys.rows[settings.Name].CurrentKey.KeyName }
                end
            end
        end,
    })
end
function game.new_keys()
    game.saved = game.saved or {}
    game.keys = key_settings()
    game.editor = editor_with({ game_context() })
end
game.new_keys()
function StaticFindObject(path)
    if path:find("Default__GameVersion", 1, true) and game.version then return game.version end
    if path == game.missing then return object({ IsValid = function() return false end }) end
    if path == OWN then return object({ path = path }) end
    if path:find(OWN .. ".", 1, true) == 1 then return own[path] or object({ IsValid = function() return false end }) end
    if path == EDITOR .. ".Default__WBP_Keybinding_C" then return game.editor or object({ IsValid = function() return false end }) end
    if path:find("Default__SubsystemBlueprintLibrary", 1, true) then
        return object({ GetLocalPlayerSubSystemFromPlayerController = function(_, player, class)
            assert(player == controller and class.path == "/Script/EnhancedInput.EnhancedInputLocalPlayerSubsystem")
            return object({ UserSettings = game.keys })
        end })
    end
    return object({ path = path })
end
-- Something that Unreal makes for a mod. A context lists its actions with
-- their keys.
function StaticConstructObject(class, outer, name, flags)
    local made = object({ class = class, outer = outer, name = name, flags = flags })
    if class.path == "/Script/EnhancedInput.InputMappingContext" then
        made.mappings = {}
        made.Mappings = list_of(made.mappings)
        made.MapKey = function(self, action, key) self.mappings[#self.mappings + 1] = { action = action, Key = key } end
    end
    own[outer.path .. "." .. name] = made
    return made
end
-- `game.nobody`: the player is in the main menu, where there is no
-- controller of a player with a character.
function FindFirstOf(name)
    if name == "BP_EntryHUD_C" then return game.menu end
    if game.nobody then return nil end
    return controller
end
-- A file of Lua, as Lua reads it: the script of the mod is the only one.
function loadfile(path)
    game.loaded = path
    return load(game.source, "@" .. path)
end
-- The calls of the game that the mod is in: what it wants called before the
-- game's own function and after it. `game.unknown` is a call that this game
-- doesn't have.
local hooks = {}
function RegisterHook(name, before, after)
    if name == game.unknown then error("no function with that name was found") end
    hooks[name] = { before = before, after = after }
    return 1, 2 -- what UE4SS knows the two by
end
package.loaded.UEHelpers = {
    GetWorld = function() return world end,
    GetKismetTextLibrary = function() return { Conv_StringToText = function(_, text) return text end } end,
}
local real_print = print
function print(text) printed[#printed + 1] = text end

local file = assert(io.open("runtime/scripts/main.lua", "r"))
-- The mod finds its folder two above its script: here that is tests.
local MOD = "tests/"
game.source = file:read("a")
local chunk = assert(load(game.source, "@" .. MOD .. "scripts/main.lua"))
file:close()
-- The mod only starts in the game it was tried with: the game of the test
-- names the version and the build that main.lua was made for.
game.made_for = assert(game.source:match('\n    local MADE_FOR = "(%d+%.%d+%.%d+)"'), "main.lua names the version of the game it was made for")
game.build = assert(game.source:match('\n    local BUILDS = { %["([^"]+)"%] = true'), "main.lua names the build of the game it was tried with")
game.version = game.says(game.build, game.made_for)
os.remove(MOD .. "notice.txt") -- what a run that failed has left
os.remove("tests/build_id.txt")
chunk()

local output = { Log = function(_, text) printed[#printed + 1] = "> " .. text end }
local function console(...) commands.efp("", { ... }, output) end

local function expect(condition, what)
    if not condition then
        for _, text in ipairs(printed) do real_print(text) end
        error("FAILED: " .. what, 2)
    end
end
local function near(value, wanted) return math.abs(value - wanted) < 0.01 end
local function said(text)
    for _, line in ipairs(printed) do if line:find(text, 1, true) then return true end end
end

-- The player presses a key that the game gets: it is down for a frame.
local function press_key(name)
    local pass = frame or loop -- a UE4SS that knows no frames: the mod asks for the key in its tick
    pass()
    down[name] = true
    pass()
    down[name] = nil
    pass()
end
local VIEW_KEY = "N"
-- The game opens an editor for its keys: the editor makes its rows, and
-- UE4SS calls who listens to that after it.
local ROW = "Toggle First Person"
local function open_editor(editor)
    editor:SetUp()
    hooks[OPENED].before({ get = function() return editor end })
end
local function row_of(editor)
    for _, row in ipairs(editor.rows) do
        if row.label == ROW then return row end
    end
end

-- The key: the view of the rider. A camera hangs between the eyes of the
-- character and looks where the controller does, as far as a person in the
-- saddle can. The game looks through a second camera, which sees the same.
local function eyes()
    local target = controller.view_target
    return target ~= horse and target ~= character and target:IsValid() and target or nil
end
-- The camera at the eyes, of which `through` is the one the game looks through.
local function head_of(through)
    local lens = through.CameraComponent.parent
    for _, made in ipairs(spawned) do
        if made.CameraComponent == lens then return made end
    end
end
loop()
expect(not eyes() and not character.Mesh.hidden.BND_head, "the view is the game's until the key is pressed")
press_key(VIEW_KEY)
expect(not eyes(), "the key is acted on in the tick, not when it is pressed")
loop()
local through = eyes()
expect(through and through.class.path == "/Script/Engine.CameraActor", "the key makes a camera of the mod the view")
local camera = head_of(through)
expect(camera and camera ~= through and #spawned == 2, "it isn't the camera at the eyes, but a second one with its lens on that one's")
expect(camera.parent == character.Mesh and camera.socket == "BND_neck3" and camera.snapped, "the camera at the eyes hangs on the last joint of the neck, which the game animates")
expect(camera.absolute[1] == false and camera.absolute[2] == true, "it goes with the joint but doesn't turn with it")
local lens = camera.CameraComponent
expect(near(lens.relative.X, 6.8) and lens.relative.Y == 0 and near(lens.relative.Z, 6.3), "the lens is where the eyes are from that joint")
expect(lens.absolute[1] == false and lens.absolute[2] == true, "and is turned on its own")
local sight = through.CameraComponent
expect(sight.snapped and sight.turns and sight.socket == "None" and not sight.absolute, "the lens the game looks through is where that lens is, and turned as it is")
expect(sight.constrained == false and sight.angle == 90, "it fills the screen")
expect(through.parent == horse:K2_GetRootComponent() and through.turns and through.socket == "None" and not through.absolute,
    "what the game looks through goes with the horse in the saddle, and turns as the horse does")
expect(character.Mesh.hidden.BND_head, "the own head isn't drawn")
expect(not character.HairSlot.visible and character.HairSlot.shadow, "nor the hair, which still throws its shadow")

looking = { Pitch = 20, Yaw = 60, Roll = 0 }
frame()
expect(near(lens.rotation.Pitch, 20) and near(lens.rotation.Yaw, 60) and lens.rotation.Roll == 0, "the view looks where the controller does")
expect(near(camera.rotation.Pitch, 20) and near(camera.rotation.Yaw, 60), "and the head turns with it")
-- The game turns the horse on to where the camera it looks through is turned,
-- when a key that turns the horse is let go: that is where the horse faces
-- already, wherever the rider looks.
expect(near(through:K2_GetActorRotation().Yaw, 0) and near(through.rotation.Yaw, 0), "looking around doesn't turn what the game looks through")
heading = 30
frame()
expect(near(through:K2_GetActorRotation().Yaw, 30), "it turns with the horse")
expect(near(lens.rotation.Yaw, 60), "and the view stays where the rider looks")
heading = 0
neck_at = { X = 60, Y = 0, Z = 150 } -- the body leans forward at a gallop
console("debug")
expect(said("eyes: 9.3 cm from the top of the neck, the hidden head is read 51.0 cm from there"), "the camera is carried by the neck: the head that isn't drawn stands still")
expect(said("steering: what the game looks through is turned 0.0 degrees from the body it goes with, the view 60.0"), "and the horse isn't steered by where the rider looks")
expect(said("view: the rider's, in the saddle, turned every frame"), "the mod says whose view it is")
neck_at = { X = 10, Y = 0, Z = 160 }
looking = { Pitch = 340, Yaw = 200, Roll = 0 } -- the game also gives angles from 0 to 360
frame()
expect(near(lens.rotation.Pitch, -20) and near(lens.rotation.Yaw, -110), "the view turns as far as head and eyes do, not: " .. lens.rotation.Yaw)
expect(near(camera.rotation.Yaw, -80), "the head as far as the neck lets it")
expect(near(looking.Yaw, -110) and near(looking.Pitch, -20), "the controller is kept where the view is")
looking = { Pitch = 89, Yaw = 150, Roll = 0 }
frame()
expect(near(lens.rotation.Pitch, 85) and near(lens.rotation.Yaw, 110), "up and to the other side as well")
expect(near(camera.rotation.Pitch, 60) and near(camera.rotation.Yaw, 80), "with the head")
looking = { Pitch = -89, Yaw = 0, Roll = 0 }
frame()
expect(near(lens.rotation.Pitch, -80) and near(camera.rotation.Pitch, -50), "and down, which brings the eyes forward")

-- On foot a person turns around: only up and down is limited.
local rider = horse.GetRider
horse.GetRider = function() return nil end
controller.Pawn = character
hangs_on, body_below = nil, 91.5
loop()
looking = { Pitch = 0, Yaw = 170, Roll = 0 }
frame()
expect(eyes() == through and near(lens.rotation.Yaw, 170) and near(camera.rotation.Yaw, 170), "on foot the view turns all the way around, and the head with it")
expect(through.parent == character:K2_GetRootComponent() and through.turns, "on foot, what the game looks through goes with the character")
horse.GetRider = rider
controller.Pawn = horse
hangs_on, body_below = horse, 0
loop()
expect(through.parent == horse:K2_GetRootComponent() and #spawned == 2, "and back in the saddle with the horse again, without a new camera")
expect(camera.parent == character.Mesh and camera.snapped, "the camera at the eyes was on the neck all the while")

-- The game turns its view to the player again when the character gets on the
-- horse and is off it, and for care of the horse that has a camera of its
-- own. The eyes stay the view, with the cameras that are there, and the head
-- stays off the screen.
local SERVER_TURNS, NEW_BODY, CARE = "/Script/Engine.PlayerController:ClientSetViewTarget",
    "/Script/Engine.PlayerController:ClientRestart", "/Script/ThunderHorse.ActivityComponent:OnRep_CurrentActivity"
local GETS_ON, TAKES_BODY = "/Script/AdsMountingSystem.RiderControllerInterface:BeginMountingActor",
    "/Script/AdsMountingSystem.RiderControllerInterface:PNMS_PossessPawn"
-- The game looks at something else from now on: in a call that the mod is
-- in, or in one of its own.
local function game_turns(target, call)
    if call then hooks[call].before() end
    controller.view_target = target
    if call then hooks[call].after() end
end
local function still_eyes()
    return eyes() == through and #spawned == 2 and camera:IsValid() and character.Mesh.hidden.BND_head and not character.HairSlot.visible
end
expect(hooks[SERVER_TURNS] and hooks[NEW_BODY] and hooks[GETS_ON] and hooks[TAKES_BODY] and hooks[CARE], "the mod is in the calls of the game that turn its view")
expect(through.AutoActivateForPlayer == 1 and camera.AutoActivateForPlayer == nil,
    "what the game looks through is a camera for the player: the engine leaves the view at it when the player gets another body")
game_turns(horse, GETS_ON)
expect(still_eyes(), "when the controller turns the view to the horse that the character gets on, the eyes are the view again before that call is over")
game_turns(horse, SERVER_TURNS)
expect(still_eyes(), "and so they are when the server turns it")
game_turns(horse, NEW_BODY)
expect(still_eyes(), "when the player gets the horse to move")
game_turns(character, TAKES_BODY)
expect(still_eyes(), "and when the controller takes the character again, off the horse")
game_turns(horse)
expect(not eyes(), "a turn of the game's own is seen by the mod afterwards")
frame()
expect(still_eyes(), "before the next frame, the eyes are the view again")
game_turns(character)
loop()
expect(still_eyes(), "and in the tick, for a UE4SS that knows no frames")
local care = object({
    IsA = function(_, class) return class.path == "/Script/ThunderHorse.Activity" end,
    GetFullName = function() return "BP_Activity_MountCarePickHooves_C Care" end,
})
game_turns(care, CARE)
expect(still_eyes(), "care of the horse that has a camera of its own is seen through the eyes too")
game_turns(character)
frame()
expect(still_eyes(), "and so is the end of it")
console("debug")
expect(said("kept: the view was taken back from the game 8 times, the last time from BP_PlayerCharacter_C Character, the mod is in 5 of the game's 5 calls that turn it"),
    "the mod says how often the game has turned its view, and to what the last time")

-- Getting off the horse ends with a frame in which the game has put the
-- character on its feet, but its body is still in the pose of getting off:
-- the neck is in the ground. The camera lets go of the neck before that frame,
-- and goes to it again when the body stands. The places are those that the
-- game had, in cm; a frame is what the mod does before it, then what the game
-- does in it, then what is drawn.
do
    local SADDLE, GROUND = { X = 32532.5, Y = -15510.7, Z = -3389.1 }, { X = 32429.3, Y = -15513.7, Z = -3460.0 } -- the character on the horse, and on its feet
    local BESIDE = { X = 32475.1, Y = -15500.5, Z = -3398.8 } -- the neck at the end of getting off, beside the horse
    local BURIED = { X = 32371.8, Y = -15503.1, Z = -3561.1 } -- the neck in that one frame
    local STANDS = { X = 32428.0, Y = -15513.7, Z = -3408.1 } -- the neck of the character that stands
    local before = { neck = neck_at, actor = actor_at, clock = os.clock }
    local now = os.clock()
    function os.clock() return now end
    local function far(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 + (a.Z - b.Z) ^ 2) end
    local function drawn_from(where) return far(place(camera), where) < 0.01 end
    local function saddle()
        horse.GetRider, controller.Pawn, hangs_on, body_below = rider, horse, horse, 0
        actor_at, neck_at = copy(SADDLE), copy(BESIDE)
        loop()
    end
    -- The rider gets off: the horse has no rider any more, and at the end
    -- the player has the body of the character again.
    local function gets_off()
        horse.GetRider = function() return nil end
        loop()
        frame()
        expect(camera.parent == character.Mesh and drawn_from(BESIDE), "while the rider gets off, the camera is on the neck")
        frame()
        controller.Pawn = character
        hooks[NEW_BODY].before()
        hooks[NEW_BODY].after()
    end

    saddle()
    gets_off()
    expect(camera.parent == nil and drawn_from(BESIDE), "the camera lets go of the neck when the player has the body of the character again, and stays where it is")
    hangs_on = nil -- off the horse, still placed as in the saddle
    for _ = 1, 3 do
        frame()
        neck_at.Y = neck_at.Y + 0.6 -- the pose of getting off still moves a little
        expect(camera.parent == nil and drawn_from(BESIDE), "it waits there, for as many frames as the game takes")
    end
    frame()
    actor_at, body_below, neck_at = copy(GROUND), 91.5, copy(BURIED) -- on its feet, in the pose of getting off
    expect(drawn_from(BESIDE), "the frame in which the neck is in the ground isn't drawn from the neck")
    frame()
    neck_at = copy(STANDS) -- the pose of a character that stands
    expect(drawn_from(BESIDE), "nor is the frame after it, in which the body gets its pose")
    frame()
    expect(camera.parent == nil, "a pose counts when it has lasted from one frame to the next")
    frame()
    expect(camera.parent == character.Mesh and camera.socket == "BND_neck3" and drawn_from(BESIDE), "then the camera hangs on the neck again, still where it was")
    now = now + 0.125
    frame()
    expect(far(place(camera), BESIDE) > 20 and far(place(camera), STANDS) > 20 and near(far(place(camera), BESIDE) + far(place(camera), STANDS), far(BESIDE, STANDS)),
        "and goes to the neck on a straight line, half way after half the time")
    neck_at.X = neck_at.X + 30 -- the character walks on
    local on_the_way = far(place(camera), neck_at)
    now = now + 0.2
    frame()
    expect(drawn_from(neck_at) and on_the_way > 20, "after a quarter of a second it is at the neck, wherever that has gone")
    neck_at.X = neck_at.X + 30
    now = now + 5
    frame()
    loop()
    expect(camera.parent == character.Mesh and drawn_from(neck_at), "and stays on it from then on")
    expect(eyes() == through and #spawned == 2 and character.Mesh.hidden.BND_head, "all of that with the cameras that were there")

    -- A game that never puts the character on its feet: the camera doesn't
    -- wait for ever.
    saddle()
    expect(camera.parent == character.Mesh and drawn_from(neck_at), "in the saddle again, the camera is on the neck")
    gets_off()
    frame()
    expect(camera.parent == nil, "the camera waits")
    now = now + 2.5
    frame()
    now = now + 1
    frame()
    expect(camera.parent == character.Mesh and drawn_from(neck_at), "but not longer than two seconds")
    now = now + 5
    frame()
    loop()
    expect(camera.parent == character.Mesh and drawn_from(neck_at), "and it doesn't let go again while the character hangs on the horse")

    -- The rider is in the saddle again before the character stood.
    saddle()
    gets_off()
    expect(camera.parent == nil, "the camera has let go")
    saddle()
    frame()
    expect(camera.parent == character.Mesh and camera.snapped and drawn_from(BESIDE), "a rider who is in the saddle again has the camera on the neck again")

    -- A character that is on its feet when the player gets its body: there is
    -- nothing to wait for.
    gets_off()
    saddle()
    horse.GetRider = function() return nil end
    loop()
    actor_at, body_below, neck_at, hangs_on = copy(GROUND), 91.5, copy(STANDS), nil
    controller.Pawn = character
    hooks[NEW_BODY].after()
    frame()
    expect(camera.parent == character.Mesh and drawn_from(STANDS), "a character that stands already keeps the camera on its neck")

    saddle()
    neck_at, actor_at, os.clock = before.neck, before.actor, before.clock
    loop()
    frame()
end

-- What the game shows instead is left alone, and the head is back for it.
local cutscene = object({})
game_turns(cutscene, SERVER_TURNS)
frame()
expect(controller.view_target == cutscene and through:IsValid(), "a view that isn't the player's isn't taken back")
loop()
expect(controller.view_target == cutscene and not camera:IsValid() and not through:IsValid(), "a cutscene of the game keeps the view, and both cameras of the mod are gone")
expect(not character.Mesh.hidden.BND_head, "the head is drawn in a cutscene")
hooks[NEW_BODY].after()
frame()
expect(controller.view_target == cutscene and #spawned == 2, "and nothing is taken from it while it lasts")
controller.view_target = horse
loop()
through = eyes()
camera = through and head_of(through)
expect(camera and character.Mesh.hidden.BND_head, "after it the view is the rider's again")

console("view")
loop()
expect(controller.view_target == horse and not camera:IsValid() and not through:IsValid(), "the view goes back to the game's camera")
expect(not character.Mesh.hidden.BND_head and character.HairSlot.visible and not character.HairSlot.shadow, "the head and the hair are drawn again")
expect(not character.HatSlot.visible, "what the game had hidden stays hidden")

console()
expect(said("> efp view"), "without a command the console lists them")

-- A game that doesn't let the second camera go with the body: the mod gives
-- up, takes its cameras out of the world again and leaves the head alone.
do
    local made = #spawned
    local root = horse.K2_GetRootComponent
    horse.K2_GetRootComponent = function() error("the game has no such root") end
    character.Mesh.hidden.BND_head = true -- by the game itself
    console("view")
    loop()
    expect(#spawned == made + 2 and not spawned[made + 1]:IsValid() and not spawned[made + 2]:IsValid(), "cameras that can't be the view don't stay in the world")
    expect(controller.view_target == horse and character.HairSlot.visible, "and the view stays the game's, with the hair drawn")
    expect(character.Mesh.hidden.BND_head, "a head that the mod didn't hide isn't shown by it")
    expect(said("going with the body the game would look at failed") and said("the view through the eyes failed"), "the log says what didn't work")
    character.Mesh.hidden.BND_head = nil
    horse.K2_GetRootComponent = root
    console("view")
    loop()
    expect(not eyes(), "the view is the game's after that")
end

-- The key is one of the game's. The mod makes a context with it, tells the
-- key settings of the player about it, and puts it into the list of the
-- game's editor for its keys, which has a row for it then. The key of the row
-- changes the view: the one that the player gave it there.
do
    -- The mod reads the key again by the clock of the computer. The clock of
    -- this test is ahead of every clock that a test above has shown the mod.
    local real_clock, now = os.clock, os.clock() + 1000
    function os.clock() return now end
    local function later(seconds)
        now = now + seconds
        loop()
    end
    local NAME = "EquinoxFirstPersonView"
    local context = game.keys.told[1]
    local mapping = context and context.mappings[1]
    local settings = mapping and mapping.action.PlayerMappableKeySettings
    expect(#game.keys.told == 1 and #context.mappings == 1 and mapping.Key.KeyName == VIEW_KEY, "the key settings of the player were told once, about a context with one key")
    expect(context.class.path == "/Script/EnhancedInput.InputMappingContext" and mapping.action.class.path == "/Script/EnhancedInput.InputAction"
        and settings.class.path == "/Script/ThunderHorse.ThunderPlayerMappableKeySettings", "it is made of what the game's own keys are made of")
    expect(settings.Name == NAME and settings.DisplayName == ROW and settings.BindingCategory.TagName == "UI.KeybindCategory.Gameplay",
        "the key has a name that its row is saved by, one that the row shows, and the heading of the game that the row is under")
    for _, made in ipairs({ context, mapping.action, settings }) do
        expect(made.outer.path == "/Engine/Transient" and made.flags == 0x80, "Unreal keeps what the mod made")
    end
    expect(said(VIEW_KEY .. " changes the view, as the game's key settings have it."), "the log says which key it is")
    keys[Key.F5]()
    loop()
    expect(not eyes(), "the key of UE4SS doesn't change the view while the game's keys are used")

    local first = game.editor
    later(1)
    later(1)
    expect(#first.items == 2 and first.items[2] == context and #game.keys.told == 1, "what an editor gets its list from has the context in it once, and the key settings aren't told again")
    local editor = editor_with(first.items)
    open_editor(editor)
    expect(editor.made == 1 and #editor.rows == 2 and row_of(editor).key == VIEW_KEY and row_of(editor).heading == "UI.KeybindCategory.Gameplay",
        "an editor that the game makes has the row when it is opened, under Gameplay, and makes its rows once")
    local before = editor_with({ first.items[1] })
    open_editor(before)
    expect(before.made == 2 and #before.items == 2 and row_of(before), "an editor that the game made before is given the row when it is opened: it makes its rows again")
    open_editor(before)
    expect(before.made == 3 and #before.items == 2 and row_of(before), "and it has the row by itself from then on")

    -- The player gives the row another key.
    game.keys.rows[NAME].CurrentKey = { KeyName = "K" }
    down.K = true
    later(1)
    frame()
    loop()
    expect(not eyes() and said("K changes the view, as the game's key settings have it."), "a key that is down when it becomes the key of the row isn't pressed by that")
    down.K = nil
    press_key(VIEW_KEY)
    loop()
    expect(not eyes(), "the key that the row had doesn't change the view any more")
    press_key("K")
    loop()
    expect(eyes(), "the key that the player gave the row changes the view")
    press_key("K")
    loop()
    expect(not eyes(), "and changes it back")
    game.keys.rows[NAME].CurrentKey = { KeyName = "None" }
    later(1)
    press_key("K")
    loop()
    console("debug")
    expect(not eyes() and said("No key changes the view") and said("> key: none, from the game's key settings"), "a row without a key: no key changes the view, and the mod says so")
    game.keys.rows[NAME].CurrentKey = { KeyName = VIEW_KEY }
    later(1)
    os.clock = real_clock
end

-- The mod only starts by itself in a build of the game it was tried with. In
-- another one, UE4SS gets nothing from it but the loop that asks in the main
-- menu, with the game's box for a question, whether it is to start all the
-- same. It starts when the player says so, and otherwise does nothing.
do
    local NOTICE = MOD .. "notice.txt"
    local OTHER = "99999-20270101T0000000000Z"
    local BOX = "/Game/UserInterface/Widgets/General/WBP_Warning_Popup.WBP_Warning_Popup_C"
    local ACCEPTED = BOX .. ":BndEvt__WBP_Warning_Popup_Button_OK_K2Node_ComponentBoundEvent_3_CommonButtonBaseClicked__DelegateSignature"
    -- The boxes that the main menu has shown: a question has two buttons, a
    -- message has none that the mod writes on. `held` are the ones that the
    -- main menu holds, in the order it opened them in: it shows the last of
    -- them, and holds a box until that one is closed.
    local shown, held, beyond = {}, {}, false
    -- The game takes a box off the screen, to close it or because it opens
    -- another one over it: a question has the game's own words on its title
    -- and its buttons after that, and still its text.
    local function off(box)
        box.open = false
        if box.class then box.header, box.accept, box.decline = "Are you sure?", "Yes", "No" end
    end
    local function hold(box)
        if held[#held] then off(held[#held]) end
        held[#held + 1], box.open = box, true
        return box
    end
    -- A box is closed: the game shows the one under it again.
    local function close(box)
        local top = held[#held] == box
        off(box)
        for index = #held, 1, -1 do
            if held[index] == box then table.remove(held, index) end
        end
        if top and held[#held] then held[#held].open = true end
    end
    local function question(class)
        shown[#shown + 1] = hold(object({
            class = class,
            ["Set Content"] = function(self, header, body) self.header, self.body = header, body end,
            ["Set Accept Button"] = function(self, text, colour) self.accept, self.accept_colour = text, colour end,
            ["Set Decline Button"] = function(self, text, colour) self.decline, self.decline_colour = text, colour end,
            IsActivated = function(self) return self.open end,
            DeactivateWidget = close,
        }))
        return shown[#shown]
    end
    -- What the main menu holds its boxes in, as UE4SS gives a list of the
    -- game to a mod: one that is read beyond its end is made longer.
    local layer = object({ WidgetList = setmetatable(object({ GetArrayNum = function() return #held end }), {
        __index = function(_, index)
            if real_type(index) ~= "number" then return nil end
            if index < 1 or index > #held then beyond = true end
            return held[index]
        end,
    }) })
    local function main_menu(push)
        return object({ RootLayout = object({
            ModalLayer = layer,
            ShowMessageBox = function(_, header, body) shown[#shown + 1] = hold({ header = header, body = body }) end,
            ["Push Modal"] = push,
        }) })
    end
    local menu = main_menu(function(_, class) return question(class) end)
    -- A button of a question is pressed: the game closes the box, and for
    -- its first button, UE4SS calls who listens to it after that.
    local function press(box, first)
        close(box)
        if first and hooks[ACCEPTED] then hooks[ACCEPTED].before({ get = function() return box end }) end
    end
    -- The mod waits by the clock of the computer.
    local cpu, real_clock = 0, os.clock
    function os.clock() return cpu end
    -- Starts the game again with the mod in it. The game names this build and
    -- version, or nothing; the script of the mod is at `path`.
    local function start(build, version, path)
        commands, loop, loops, frame, keys, hooks, shown, printed = {}, nil, {}, nil, {}, {}, {}, {}
        game.menu, game.loaded, held = nil, nil, {}
        game.version = build and game.says(build, version)
        assert(load(game.source, "@" .. (path or MOD .. "scripts/main.lua")))()
    end
    local function started() return commands.efp ~= nil end
    -- UE4SS calls the loop of a mod that didn't start twice a second.
    local function wait(seconds)
        for _ = 1, seconds * 2 do
            cpu = cpu + 0.5
            if loop then loop() end
        end
    end
    local function exists(path)
        local found = io.open(path, "r")
        if found then found:close() end
        return found ~= nil
    end
    -- The game is another one, and the mod has asked in the main menu.
    local function asked(version)
        start(OTHER, version or "1.11.0")
        game.menu = menu
        wait(2)
        return shown[1]
    end
    local view_before = controller.view_target

    console("debug")
    expect(started() and not said("Not started") and said("> game: build " .. game.build) and not said("wasn't made for"),
        "in the game it was made for, the mod has started and names the build")

    start(OTHER, "1.11.0")
    expect(not started() and next(keys) == nil and next(hooks) == nil and frame == nil and loop ~= nil,
        "in another build of the game, the mod gives UE4SS no command and no key, and isn't called on every frame")
    expect(said("Not started") and said(game.made_for) and said(OTHER) and said("version 1.11.0") and not said("Started."), "the log says which game the mod was made for and which one this is")
    wait(3)
    expect(loop ~= nil, "the mod waits for the main menu")
    cpu = cpu + 400
    wait(1)
    expect(loop == nil and #shown == 0, "and not for ever")
    start(OTHER, "1.11.0")
    game.menu = object({}) -- the main menu before it has its layout
    wait(3)
    expect(#shown == 0 and not exists(NOTICE), "nothing is asked before the main menu is there")
    game.menu = menu
    loop()
    expect(#shown == 0, "the main menu is given a moment first")
    wait(2)
    local box = shown[1]
    expect(#shown == 1 and box.class.path == BOX and box.open and box.header == "First person", "then the main menu asks, with the game's box for a question")
    expect(box.body:find("The game is version 1.11.0 now, and this version of the mod was made for version " .. game.made_for .. ".", 1, true)
        and box.body:find("<Highlight>may also crash the game</>", 1, true) and box.body:find("github.com/dreamfarer/equinox-first-person/releases", 1, true),
        "it names both versions, says what may happen and where a new version is, not: " .. box.body)
    expect(not box.body:gsub("<Highlight>may also crash the game</>", "", 1):find("[<>]"), "nothing else in it is read as a style by the game's text")
    expect(box.accept == "Load mod" and box.decline == "Keep mod off", "the first button loads the mod, and the one with the focus keeps it off")
    expect(box.accept_colour.R > 0.9 and box.accept_colour.G < 0.2 and box.decline_colour.G > 0.9 and box.decline_colour.R < 0.2, "in the game's red and green")
    expect(exists(NOTICE), "while the question is new, a file says that it is being asked")
    wait(6)
    expect(not exists(NOTICE), "the file goes when the game is still running a moment later")
    wait(60)
    expect(loop ~= nil and #shown == 1 and not started(), "the mod waits for the answer, and nothing of it has started")
    -- The game opens a box of its own over the question, or another mod
    -- does: the game takes the question off the screen for as long.
    local over = question(box.class)
    wait(1)
    expect(loop ~= nil and not box.open and box.header == "Are you sure?" and not said("The player keeps the mod off"), "a box that is opened over the question isn't an answer")
    press(over, true)
    expect(box.open and box.accept == "Yes", "the game shows the question again, with its own words on the buttons")
    wait(1)
    expect(loop ~= nil and not started(), "and the first button of another box isn't an answer either")
    expect(box.header == "First person" and box.accept == "Load mod" and box.decline == "Keep mod off" and said("Another box was open over the question"),
        "the question says what it asks again")

    -- The player keeps the mod off.
    press(box, false)
    wait(1)
    expect(loop == nil and not started() and said("The player keeps the mod off"), "the other button ends the loop")
    hold(box) -- the game uses the box again, for a question of its own
    press(box, true)
    wait(1)
    expect(#shown == 2 and controller.view_target == view_before and not started() and next(keys) == nil and game.loaded == nil,
        "it is asked once, and the mod does nothing else")
    box = asked()
    box.IsValid = function() return false end
    wait(1)
    expect(loop == nil and not started(), "a box that is gone without an answer keeps the mod off too")

    -- The player lets the mod start.
    box = asked()
    expect(exists(NOTICE), "the question is new")
    local asking = loop
    press(box, true)
    expect(not started(), "the mod doesn't start in the call of the game that says so")
    wait(1)
    expect(started() and said("Started.") and game.loaded == MOD .. "scripts/main.lua", "the first button starts the mod: its file is run again")
    expect(not exists(NOTICE) and loop ~= nil and loop ~= asking and loops[1] == nil and keys[Key.F5] and frame, "the loop that asked has ended, and UE4SS has the loop, the key and the frames of the mod")
    local command = commands.efp
    asking()
    expect(commands.efp == command and #shown == 1, "what asked does nothing after that")
    console("debug")
    expect(said("> game: build " .. OTHER .. ", which the mod wasn't made for"), "the mod says that it runs in a game it wasn't made for")
    press_key(VIEW_KEY)
    loop()
    expect(eyes(), "and it works as in the game it was made for")
    console("view")
    loop()
    expect(controller.view_target == horse, "the view is the game's again")
    box = asked()
    hooks[ACCEPTED].before({ get = function() return box end })
    wait(1)
    expect(started() and box.open, "the first button is the answer, whatever the box says about itself then")

    -- A new build with the number of the version before.
    box = asked(game.made_for)
    expect(#shown == 1 and box.body:find("The game was updated since this version of the mod was made.", 1, true) and not box.body:find("now", 1, true),
        "a build that is new under the same number is an update too, not: " .. box.body)

    -- The game ended while the question was new: the start after that leaves
    -- it out, and the one after that asks again.
    expect(exists(NOTICE), "the game ends with the question on the screen")
    start(OTHER, "1.11.0")
    expect(loop == nil and not started() and not exists(NOTICE) and said("it isn't asked this time"), "the next start doesn't ask and doesn't start the mod either")
    box = asked()
    expect(#shown == 1 and box.accept, "the start after that asks again")
    press(box, false)
    wait(1)
    expect(not exists(NOTICE), "an answer says that the game is still running, too")

    -- A game that can't ask the question: the mod stays off and says so, with
    -- the message box of the main menu.
    local function told(why)
        local message = shown[#shown]
        expect(message and not message.accept and message.header == "First person", why)
        expect(message.body:find("The game is version 1.11.0 now", 1, true) and message.body:find("stays switched off", 1, true)
            and message.body:find("github.com/dreamfarer/equinox-first-person/releases", 1, true) and not message.body:find("[<>]"),
            "it names both versions, says that the mod is off and where a new version is, in plain text, not: " .. message.body)
        wait(6)
        expect(loop == nil and not exists(NOTICE) and not started() and next(keys) == nil, "and that is all the mod does")
    end
    start(OTHER, "1.11.0")
    game.menu = main_menu(nil) -- a layout that opens no box of a class
    wait(2)
    expect(#shown == 0 and said("It can't be asked in the main menu"), "the question can't be asked")
    wait(1)
    expect(#shown == 1, "a moment later")
    told("the main menu says it instead")
    game.missing = BOX -- the game has no such box
    start(OTHER, "1.11.0")
    game.menu = menu
    wait(3)
    expect(#shown == 1 and next(hooks) == nil, "no box is opened that isn't the game's box for a question")
    told("it is said instead")
    game.missing = nil
    game.unknown = ACCEPTED -- the first button can't be listened to
    start(OTHER, "1.11.0")
    game.menu = menu
    wait(3)
    expect(#shown == 1, "no question is asked whose answer wouldn't be heard")
    told("it is said instead")
    game.unknown = nil
    start(OTHER, "1.11.0")
    game.menu = main_menu(function(_, class)
        local opened = question(class)
        opened["Set Decline Button"] = function() error("the game has no such button") end
        return opened
    end)
    wait(2)
    box = shown[1]
    expect(#shown == 1 and box.open == false, "a box that can't be written on is closed again")
    wait(1)
    expect(#shown == 2, "and a moment later")
    press(box, true)
    told("it is said instead")
    expect(game.loaded == nil, "the button of the box that was closed starts nothing")

    -- A main menu that has changed too.
    local tried = 0
    start(OTHER, "1.11.0")
    game.menu = object({ RootLayout = object({ ShowMessageBox = function()
        tried = tried + 1
        error("the game has no such message box")
    end }) })
    wait(10)
    expect(tried == 1 and loop == nil and said("It can't be said in the main menu") and not exists(NOTICE), "a main menu that can't say it is asked once and only costs two lines in the log")

    -- The main menu shows a box already, its own or the question of another
    -- mod: the game shows one box at a time, so the question waits.
    start(OTHER, "1.11.0")
    game.menu = menu
    loop() -- the main menu shows no box yet
    local first = question(object({}))
    wait(5)
    local times = 0
    for _, line in ipairs(printed) do
        if line:find("The main menu shows another box", 1, true) then times = times + 1 end
    end
    expect(#shown == 1 and first.open and not first.header and not exists(NOTICE) and times == 1, "nothing is opened over a box that the main menu shows, which costs one line in the log")
    press(first, false)
    loop()
    expect(#shown == 1, "when that box is closed, the main menu is given its moment first")
    wait(2)
    box = shown[2]
    expect(#shown == 2 and box.open and box.header == "First person" and first.header == "Are you sure?" and exists(NOTICE), "then it is asked")
    press(box, true)
    wait(1)
    expect(started(), "and the answer counts")
    game.missing = BOX
    start(OTHER, "1.11.0")
    game.menu = menu
    first = question(object({}))
    wait(5)
    expect(#shown == 1, "what is said where the question can't be asked isn't opened over a box either")
    press(first, false)
    wait(4)
    expect(#shown == 2, "it is said when that box is closed")
    told("with the message box of the main menu")
    game.missing = nil

    -- A game that doesn't tell which boxes its main menu holds: the mod
    -- couldn't tell whether its question is open, so it doesn't ask it.
    for _, of in ipairs({ false, object({}) }) do
        start(OTHER, "1.11.0")
        game.menu = main_menu(function(_, class) return question(class) end)
        game.menu.RootLayout.ModalLayer = of or nil
        wait(4)
        expect(#shown == 1 and not shown[1].class and said("the game doesn't tell which boxes its main menu holds"), "no question is asked of which the mod couldn't tell whether it is open")
        told("it is said instead")
    end
    start(OTHER, "1.11.0")
    game.menu = main_menu(function(_, class)
        local opened = question(class)
        table.remove(held) -- the game opens it somewhere else than where it holds its boxes
        return opened
    end)
    wait(2)
    box = shown[1]
    expect(#shown == 1 and box.open == false, "a question that the main menu doesn't hold is closed again")
    wait(2)
    expect(#shown == 2, "and a moment later")
    told("it is said instead")

    -- The game shows the question again after another box, and the question
    -- can't be written on any more.
    box = asked()
    over = question(box.class)
    wait(1)
    box["Set Content"] = function() error("the game has no such text") end
    press(over, false)
    wait(2)
    expect(not box.open and loop == nil and not started() and said("The player keeps the mod off"), "a question that can't say what it asks again is closed, and the mod stays off")
    -- The question is closed, and the game opens a box of its own at once.
    box = asked()
    press(box, false)
    question(object({}))
    wait(1)
    expect(loop == nil and said("The player keeps the mod off"), "a question that was closed is over, whatever the main menu shows then")
    expect(not beyond, "the mod never reads the list of boxes beyond its end")

    -- What the game says and what build_id.txt in its folder says both count.
    -- The folder of the game is the one above the folder that Binaries is in:
    -- with the script at this path, that is tests.
    local ELSEWHERE = "tests/game/Binaries/Mods/EquinoxFirstPerson/scripts/main.lua"
    local function build_file(text)
        local written = assert(io.open("tests/build_id.txt", "wb"))
        written:write(text)
        written:close()
    end
    build_file("\239\187\191" .. game.build .. "\r\n")
    start(nil, nil, ELSEWHERE)
    expect(started() and not said("Not started"), "the file of the game is enough when the game says nothing")
    start(game.build, game.made_for, ELSEWHERE)
    expect(started(), "the mod starts when both name the build it was tried with")
    start(OTHER, "1.11.0", ELSEWHERE)
    expect(not started() and said("Not started"), "the mod doesn't start when the game names another build than its file")
    build_file(OTHER .. "\n")
    start(game.build, game.made_for, ELSEWHERE)
    expect(not started() and said("Not started"), "and not when the file names another build than the game")
    start(nil, nil, ELSEWHERE)
    game.menu = menu
    wait(2)
    expect(not started() and #shown == 1 and shown[1].body:find("The game was updated since", 1, true),
        "the file alone says that the game is another one, and it is asked without a folder to remember it in")
    press(shown[1], true)
    wait(1)
    expect(started() and game.loaded == ELSEWHERE, "the mod starts from where its file is")
    console("debug")
    expect(said("> game: build " .. OTHER .. ", which the mod wasn't made for"), "and names the build of the file")
    build_file("<b>\n")
    start(nil, nil, ELSEWHERE)
    expect(not started() and said("build_id.txt: ?b?") and not said("<b>"), "a file with anything else in it is another build, and isn't logged as it is")
    os.remove("tests/build_id.txt")
    start(nil, nil, ELSEWHERE)
    game.menu = menu
    wait(2)
    expect(not started() and #shown == 1 and shown[1].body:find("can't find out which version of the game this is", 1, true),
        "a game that names no build anywhere isn't one the mod was tried with")
    press(shown[1], true)
    wait(1)
    console("debug")
    expect(started() and said("> game: build not known, which the mod wasn't made for"), "it starts there too when the player says so")

    -- The eyes stay the view where the mod can't be in a call of the game, or
    -- in none of them, or isn't called on every frame: the view is taken
    -- back before the next frame then, or in the next tick.
    local function through_eyes()
        loop() -- the key is read
        press_key(VIEW_KEY)
        loop()
        return eyes()
    end
    local function back_to_game()
        console("view")
        loop()
        expect(controller.view_target == horse, "the view is the game's again")
    end
    start(game.build, game.made_for)
    expect(next(hooks) == nil, "the mod isn't in a call of the game before the eyes are the view")
    game.unknown = CARE
    local made = #spawned
    local seen = through_eyes()
    expect(seen and hooks[SERVER_TURNS] and hooks[NEW_BODY] and hooks[GETS_ON] and hooks[TAKES_BODY] and not hooks[CARE]
        and said("The mod can't be in the game's call " .. CARE), "a call that the game doesn't have costs a line in the log")
    game_turns(care)
    frame()
    expect(eyes() == seen and #spawned == made + 2, "and what is done in it is seen before the next frame")
    console("debug")
    expect(said("the mod is in 4 of the game's 5 calls that turn it"), "the mod says in how many calls it is")
    back_to_game()
    game.unknown = nil

    local register = RegisterHook
    RegisterHook = nil
    start(game.build, game.made_for)
    made = #spawned
    seen = through_eyes()
    game_turns(horse)
    frame()
    expect(seen and eyes() == seen and next(hooks) == nil and #spawned == made + 2, "a UE4SS that lets no mod into a call of the game: the eyes are the view again before the next frame")
    back_to_game()
    RegisterHook = register

    EngineTickAvailable = false
    start(game.build, game.made_for)
    made = #spawned
    seen = through_eyes()
    game_turns(horse)
    loop()
    expect(seen and frame == nil and eyes() == seen and #spawned == made + 2, "a UE4SS that knows no frames: the eyes are the view again in the next tick")
    console("debug")
    expect(said("turned every tick") and said("taken back from the game 1 times"), "and the mod says so")
    back_to_game()
    EngineTickAvailable = nil

    -- The game saves the key that the player gave the row: it is the key
    -- again when the game is started again.
    game.saved = { EquinoxFirstPersonView = "K" }
    game.new_keys()
    start(game.build, game.made_for)
    expect(not through_eyes(), "the key that the mod comes with isn't the key of a player who chose another one")
    press_key("K")
    loop()
    expect(eyes() and said("K changes the view, as the game's key settings have it."), "the key that the game saved is")
    back_to_game()
    game.saved = {}

    -- The editor is also opened from the main menu, before there is a
    -- character: it has the row there, and tells the key settings itself.
    game.new_keys()
    game.nobody = true
    start(game.build, game.made_for)
    wait(3)
    local menu_editor = editor_with(game.editor.items)
    expect(#game.editor.items == 2 and #game.keys.told == 0 and not said("changes the view") and not said("can't be used"),
        "in the main menu the editor has the context in its list, and no key is read")
    open_editor(menu_editor)
    expect(menu_editor.made == 1 and row_of(menu_editor) and row_of(menu_editor).key == VIEW_KEY and game.keys.told[2] == game.editor.items[2],
        "an editor that is opened in the main menu has the row, and tells the key settings about its contexts")
    game.keys.rows.EquinoxFirstPersonView.CurrentKey = { KeyName = "K" }
    game.saved = { EquinoxFirstPersonView = "K" } -- the game saves it
    game.nobody = nil
    wait(2)
    expect(not through_eyes() and said("K changes the view, as the game's key settings have it."), "the key that the player gave the row there is the key in the world")
    press_key("K")
    loop()
    expect(eyes(), "and changes the view")
    back_to_game()
    game.saved = {}

    -- The game loads its editor when it likes.
    game.new_keys()
    local first = game.editor
    game.editor = nil
    start(game.build, game.made_for)
    expect(through_eyes() and not hooks[OPENED] and not said("failed"), "the key is the game's before the game has loaded its editor")
    back_to_game()
    game.editor = first
    wait(1)
    expect(#first.items == 2 and hooks[OPENED], "and the editor gets the row once it is loaded")

    -- An editor that has no such list, as after an update of the game.
    game.new_keys()
    game.editor.InputMappingContext = nil
    start(game.build, game.made_for)
    expect(through_eyes() and said("the row in the game's editor for its keys failed") and not said("can't be used"), "without the row, the key is still the one of the game's key settings")
    back_to_game()

    -- A game whose keys can't be used: the key of UE4SS changes the view, as
    -- it did before the row. The mod tries the game's keys again after a while.
    game.new_keys()
    local settings = game.keys
    game.keys = nil
    start(game.build, game.made_for)
    expect(not through_eyes() and said("The game's keys can't be used: the game has no key settings for the player") and said("F5 changes the view instead."),
        "a game without key settings for the player: the log says which key it is instead")
    keys[Key.F5]()
    loop()
    console("debug")
    expect(eyes() and said("> key: F5, the game's keys can't be used"), "the key of UE4SS changes the view there")
    back_to_game()
    game.keys = settings
    wait(6)
    keys[Key.F5]()
    loop()
    expect(not eyes() and through_eyes(), "the game's key is the key once the game's keys can be used")
    back_to_game()

    for path in pairs(own) do own[path] = nil end
    local construct = StaticConstructObject
    StaticConstructObject = nil
    game.new_keys()
    start(game.build, game.made_for)
    expect(not through_eyes() and said("The game's keys can't be used"), "a UE4SS that can't make anything in the game")
    keys[Key.F5]()
    loop()
    expect(eyes(), "the key of UE4SS changes the view there too")
    back_to_game()
    StaticConstructObject = construct

    local ask = controller.IsInputKeyDown
    controller.IsInputKeyDown = function() error("the game has no such call") end
    game.new_keys()
    start(game.build, game.made_for)
    expect(not through_eyes() and said("The game's keys can't be used: ") and said("the game has no such call"), "a controller that can't be asked for a key")
    wait(6)
    keys[Key.F5]()
    loop()
    expect(eyes(), "the key of UE4SS changes the view from then on")
    back_to_game()
    controller.IsInputKeyDown = ask

    local bind = RegisterKeyBind
    RegisterKeyBind = nil
    game.new_keys()
    game.keys = nil
    start(game.build, game.made_for)
    loop()
    expect(said("This UE4SS has no keys either: the view is changed with `efp view` in the console."), "a UE4SS without keys, in a game whose keys can't be used: the log names the console")
    RegisterKeyBind = bind
    game.new_keys()
    os.clock = real_clock
end
real_print("simulate.lua: all passed")
