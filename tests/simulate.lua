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

local horse = object({
    K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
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
local character = object({ Mesh = head_mesh(), HairSlot = head_mesh(), HatSlot = head_mesh() })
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

-- A camera, as the game puts it into the world.
local function actor(class, location, rotation)
    return object({
        class = class, location = location, rotation = rotation,
        CameraComponent = object({
            SetConstraintAspectRatio = function(self, constrained) self.constrained = constrained end, SetFieldOfView = function(self, angle) self.angle = angle end,
            SetAbsolute = function(self, location, rotation) self.absolute = { location, rotation } end,
            K2_SetRelativeLocation = function(self, place) self.relative = place end,
            K2_SetWorldRotation = function(self, new) self.rotation = new end,
            K2_GetComponentLocation = function(self) return { X = neck_at.X + self.relative.X, Y = neck_at.Y + self.relative.Y, Z = neck_at.Z + self.relative.Z } end,
        }),
        K2_GetRootComponent = function(self)
            return object({ SetAbsolute = function(_, location, rotation) self.absolute = { location, rotation } end })
        end,
        K2_AttachToComponent = function(self, parent, socket, location) self.parent, self.socket, self.snapped = parent, socket, location == 2 end,
        K2_SetActorRotation = function(self, new) self.rotation = new end,
        K2_DestroyActor = function(self) self.IsValid = function() return false end end,
    })
end
local world = object({ SpawnActor = function(_, class, location, rotation) return actor(class, location, rotation) end })

local commands, loop, frame, keys = {}, nil, nil, {}
function RegisterConsoleCommandHandler(name, callback) commands[name] = callback end
function LoopInGameThreadWithDelay(_, callback) loop = callback end
function LoopInGameThreadAfterFrames(_, callback) frame = callback end
Key = { F5 = 0x74 }
function RegisterKeyBind(key, callback) keys[key] = callback end
function FName(name) return name end
function StaticFindObject(path) return object({ path = path }) end
function FindFirstOf() return controller end
package.loaded.UEHelpers = { GetWorld = function() return world end }
local real_print = print
function print(text) printed[#printed + 1] = text end

local file = assert(io.open("runtime/scripts/main.lua", "r"))
local chunk = assert(load(file:read("a"), "@runtime/scripts/main.lua"))
file:close()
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
local function eyes()
    local target = controller.view_target
    return target ~= horse and target ~= character and target:IsValid() and target or nil
end
loop()
expect(not eyes() and not character.Mesh.hidden.BND_head, "the view is the game's until the key is pressed")
keys[Key.F5]()
expect(not eyes(), "the key is acted on in the tick, not when it is pressed")
loop()
local camera = eyes()
expect(camera and camera.class.path == "/Script/Engine.CameraActor", "F5 makes a camera of the mod the view")
expect(camera.parent == character.Mesh and camera.socket == "BND_neck3" and camera.snapped, "the camera hangs on the last joint of the neck, which the game animates")
expect(camera.absolute[1] == false and camera.absolute[2] == true, "it goes with the joint but doesn't turn with it")
local lens = camera.CameraComponent
expect(near(lens.relative.X, 6.8) and lens.relative.Y == 0 and near(lens.relative.Z, 6.3), "the lens is where the eyes are from that joint")
expect(lens.absolute[1] == false and lens.absolute[2] == true, "and is turned on its own")
expect(lens.constrained == false and lens.angle == 90, "the camera fills the screen")
expect(character.Mesh.hidden.BND_head, "the own head isn't drawn")
expect(not character.HairSlot.visible and character.HairSlot.shadow, "nor the hair, which still throws its shadow")

looking = { Pitch = 20, Yaw = 60, Roll = 0 }
frame()
expect(near(lens.rotation.Pitch, 20) and near(lens.rotation.Yaw, 60) and lens.rotation.Roll == 0, "the view looks where the controller does")
expect(near(camera.rotation.Pitch, 20) and near(camera.rotation.Yaw, 60), "and the head turns with it")
neck_at = { X = 60, Y = 0, Z = 150 } -- the body leans forward at a gallop
console("debug")
expect(said("eyes: 9.3 cm from the top of the neck, the hidden head is read 51.0 cm from there"), "the camera is carried by the neck: the head that isn't drawn stands still")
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
expect(eyes() == camera and near(lens.rotation.Yaw, 170) and near(camera.rotation.Yaw, 170), "on foot the view turns all the way around, and the head with it")
horse.GetRider = rider
controller.Pawn = horse

-- What the game shows instead is left alone, and the head is back for it.
local cutscene = object({})
controller.view_target = cutscene
loop()
expect(controller.view_target == cutscene and not camera:IsValid(), "a cutscene of the game keeps the view")
expect(not character.Mesh.hidden.BND_head, "the head is drawn in a cutscene")
controller.view_target = horse
loop()
camera = eyes()
expect(camera and character.Mesh.hidden.BND_head, "after it the view is the rider's again")

console("view")
loop()
expect(controller.view_target == horse and not camera:IsValid(), "the view goes back to the game's camera")
expect(not character.Mesh.hidden.BND_head and character.HairSlot.visible and not character.HairSlot.shadow, "the head and the hair are drawn again")
expect(not character.HatSlot.visible, "what the game had hidden stays hidden")

console()
expect(said("> efp view"), "without a command the console lists them")
real_print("simulate.lua: all passed")
