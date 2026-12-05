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
})
-- The character of the player: a body with a neck and a head, and hair.
local neck_at = { X = 10, Y = 0, Z = 160 } -- the last joint of the neck, in the world
local function head_mesh()
    return object({
        hidden = {},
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
})
character.HatSlot.visible = false -- no hat is worn
local looking = { Pitch = 0, Yaw = 0, Roll = 0 } -- where the controller looks
local controller = object({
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
local function attach(self, parent, socket, location, rotation)
    self.parent, self.socket, self.snapped, self.turns = parent, socket, location == 2, rotation == 2
    return true
end
local function actor(class, location, rotation)
    return object({
        class = class, location = location, rotation = rotation,
        CameraComponent = object({
            SetConstraintAspectRatio = function(self, constrained) self.constrained = constrained end, SetFieldOfView = function(self, angle) self.angle = angle end,
            SetAbsolute = function(self, location, rotation) self.absolute = { location, rotation } end,
            K2_SetRelativeLocation = function(self, place) self.relative = place end,
            K2_SetWorldRotation = function(self, new) self.rotation = new end,
            K2_GetComponentLocation = function(self) return { X = neck_at.X + self.relative.X, Y = neck_at.Y + self.relative.Y, Z = neck_at.Z + self.relative.Z } end,
            K2_AttachToComponent = attach,
        }),
        K2_GetRootComponent = function(self)
            return object({ SetAbsolute = function(_, location, rotation) self.absolute = { location, rotation } end })
        end,
        K2_AttachToComponent = attach,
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
end
local spawned = {} -- the cameras of the mod, in the order it made them
local world = object({ SpawnActor = function(_, class, location, rotation)
    spawned[#spawned + 1] = actor(class, location, rotation)
    return spawned[#spawned]
end })

local commands, loop, frame, keys = {}, nil, nil, {}
function RegisterConsoleCommandHandler(name, callback) commands[name] = callback end
function LoopInGameThreadWithDelay(_, callback)
    loop = callback
    return 1 -- what UE4SS knows the loop by
end
-- A loop that was ended isn't called again.
function CancelDelayedAction(handle)
    if handle == 1 then loop = nil end
end
function LoopInGameThreadAfterFrames(_, callback) frame = callback end
Key = { F5 = 0x74 }
function RegisterKeyBind(key, callback) keys[key] = callback end
function FName(name) return name end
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
function StaticFindObject(path)
    if path:find("Default__GameVersion", 1, true) and game.version then return game.version end
    return object({ path = path })
end
function FindFirstOf(name)
    if name == "BP_EntryHUD_C" then return game.menu end
    return controller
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

-- F5: the view of the rider. A camera hangs between the eyes of the character
-- and looks where the controller does, as far as a person in the saddle can.
-- The game looks through a second camera, which sees the same.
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
keys[Key.F5]()
expect(not eyes(), "the key is acted on in the tick, not when it is pressed")
loop()
local through = eyes()
expect(through and through.class.path == "/Script/Engine.CameraActor", "F5 makes a camera of the mod the view")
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
loop()
looking = { Pitch = 0, Yaw = 170, Roll = 0 }
frame()
expect(eyes() == through and near(lens.rotation.Yaw, 170) and near(camera.rotation.Yaw, 170), "on foot the view turns all the way around, and the head with it")
expect(through.parent == character:K2_GetRootComponent() and through.turns, "on foot, what the game looks through goes with the character")
horse.GetRider = rider
controller.Pawn = horse
loop()
expect(through.parent == horse:K2_GetRootComponent() and #spawned == 2, "and back in the saddle with the horse again, without a new camera")

-- What the game shows instead is left alone, and the head is back for it.
local cutscene = object({})
controller.view_target = cutscene
loop()
expect(controller.view_target == cutscene and not camera:IsValid() and not through:IsValid(), "a cutscene of the game keeps the view, and both cameras of the mod are gone")
expect(not character.Mesh.hidden.BND_head, "the head is drawn in a cutscene")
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

-- The mod only starts in a build of the game it was tried with. In another
-- one, UE4SS gets nothing from it but the loop that says so in the main
-- menu, once, with the message box of the game's layout there.
do
    local NOTICE = MOD .. "notice.txt"
    local OTHER = "99999-20270101T0000000000Z"
    local shown = {}
    local menu = object({ RootLayout = object({ ShowMessageBox = function(_, header, body) shown[#shown + 1] = { header = header, body = body } end }) })
    -- The mod waits by the clock of the computer.
    local cpu, real_clock = 0, os.clock
    function os.clock() return cpu end
    -- Starts the game again with the mod in it. The game names this build and
    -- version, or nothing; the script of the mod is at `path`.
    local function start(build, version, path)
        commands, loop, frame, keys, shown, printed = {}, nil, nil, {}, {}, {}
        game.menu = nil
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
    local view_before = controller.view_target

    console("debug")
    expect(started() and not said("Not started") and said("> game: build " .. game.build), "in the game it was made for, the mod has started and names the build")

    start(OTHER, "1.11.0")
    expect(not started() and next(keys) == nil and frame == nil and loop ~= nil, "in another build of the game, the mod gives UE4SS no command and no key, and isn't called on every frame")
    expect(said("Not started") and said(game.made_for) and said(OTHER) and said("version 1.11.0") and not said("Started."), "the log says which game the mod was made for and which one this is")
    wait(3)
    expect(loop ~= nil, "the mod waits for the main menu")
    cpu = cpu + 400
    wait(1)
    expect(loop == nil and #shown == 0, "and not for ever")
    start(OTHER, "1.11.0")
    game.menu = object({}) -- the main menu before it has its layout
    wait(3)
    expect(#shown == 0 and not exists(NOTICE), "nothing is said before the main menu is there")
    game.menu = menu
    loop()
    expect(#shown == 0, "the main menu is given a moment first")
    wait(2)
    expect(#shown == 1 and shown[1].header == "First person", "then the game's message box of the main menu says it")
    expect(shown[1].body:find("The game is version 1.11.0 now, and this version of the mod was made for version " .. game.made_for .. ".", 1, true)
        and shown[1].body:find("stays switched off", 1, true) and shown[1].body:find("github.com/dreamfarer/equinox-first-person/releases", 1, true),
        "it names both versions, says that the mod is off and where a new one is, not: " .. shown[1].body)
    expect(not shown[1].body:find("[<>]"), "nothing in it is read as a style by the game's text")
    expect(exists(NOTICE), "while the message is new, a file says that it is being shown")
    wait(6)
    expect(not exists(NOTICE) and loop == nil, "the file goes when the game is still running a moment later, and the loop ends")
    expect(#shown == 1 and controller.view_target == view_before and not started(), "it is said once, and the mod does nothing else")

    -- A new build with the number of the version before.
    start(OTHER, game.made_for)
    game.menu = menu
    wait(2)
    expect(#shown == 1 and shown[1].body:find("The game was updated since this version of the mod was made.", 1, true) and not shown[1].body:find("now", 1, true),
        "a build that is new under the same number is an update too, not: " .. shown[1].body)

    -- The game ended while the message was new: the start after that leaves
    -- it out, and the one after that says it again.
    expect(exists(NOTICE), "the game ends with the message on the screen")
    start(OTHER, "1.11.0")
    expect(loop == nil and not started() and not exists(NOTICE) and said("it isn't said this time"), "the next start doesn't say it and doesn't start the mod either")
    start(OTHER, "1.11.0")
    game.menu = menu
    wait(2)
    expect(#shown == 1, "the start after that says it again")
    wait(6)

    -- A main menu that has changed too.
    local asked = 0
    start(OTHER, "1.11.0")
    game.menu = object({ RootLayout = object({ ShowMessageBox = function()
        asked = asked + 1
        error("the game has no such message box")
    end }) })
    wait(10)
    expect(asked == 1 and loop == nil and said("It can't be said in the main menu") and not exists(NOTICE), "a main menu that can't say it is asked once and only costs a line in the log")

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
        "the file alone says that the game is another one, and it is said without a folder to remember it in")
    build_file("<b>\n")
    start(nil, nil, ELSEWHERE)
    expect(not started() and said("build_id.txt: ?b?") and not said("<b>"), "a file with anything else in it is another build, and isn't logged as it is")
    os.remove("tests/build_id.txt")
    start(nil, nil, ELSEWHERE)
    game.menu = menu
    wait(2)
    expect(not started() and #shown == 1 and shown[1].body:find("can't find out which version of the game this is", 1, true),
        "a game that names no build anywhere isn't one the mod was tried with")
    os.clock = real_clock
end
real_print("simulate.lua: all passed")
