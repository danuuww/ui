local Creator = require("../modules/Creator")
local New = Creator.New
local Tween = Creator.Tween

local Element = {}

function Element:New(Config)
    local Config_Window = Config.Window

    local ProgressBar = {
        __type = "ProgressBar",
        Value = math.clamp(tonumber(Config.Value) or 0, 0, 1),
        Height = Config.Height or 5,
        Radius = Config.Radius or 99,
        ShowKnob = Config.ShowKnob ~= false,
        Callback = Config.Callback,
        UIElements = {},
    }

    local Padding = 0

    local Container = New("Frame", {
        Size = UDim2.new(1, 0, 0, Config.Height or 5),
        BackgroundTransparency = 1,
        Parent = Config.Parent,
    })

    local Track = Creator.NewRoundFrame(ProgressBar.Radius, "Squircle", {
        Size = UDim2.new(1, 0, 1, 0),
        ThemeTag = {
            ImageColor3 = "Outline",
        },
        ImageTransparency = 0.84,
        Parent = Container,
        Name = "Track",
    })

    local Fill = Creator.NewRoundFrame(ProgressBar.Radius, "Squircle", {
        Size = UDim2.new(ProgressBar.Value, 0, 1, 0),
        ThemeTag = {
            ImageColor3 = "Primary",
        },
        ImageTransparency = 0,
        Parent = Container,
        Name = "Fill",
    })

    local Knob
    if ProgressBar.ShowKnob then
        Knob = Creator.NewRoundFrame(99, "Squircle", {
            Size = UDim2.new(0, 13, 0, 13),
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(ProgressBar.Value, 0, 0.5, 0),
            ThemeTag = {
                ImageColor3 = "Primary",
            },
            ImageTransparency = 0,
            Parent = Container,
            Name = "Knob",
        })
    end

    ProgressBar.UIElements.Container = Container
    ProgressBar.UIElements.Track = Track
    ProgressBar.UIElements.Fill = Fill
    ProgressBar.UIElements.Knob = Knob
    ProgressBar.ElementFrame = Container

    function ProgressBar:Set(Value, NoAnim)
        Value = math.clamp(tonumber(Value) or 0, 0, 1)
        ProgressBar.Value = Value
        local Duration = NoAnim and 0 or 0.18
        if Duration > 0 then
            Tween(Fill, Duration, { Size = UDim2.new(Value, 0, 1, 0) }):Play()
            if Knob then
                Tween(Knob, Duration, { Position = UDim2.new(Value, 0, 0.5, 0) }):Play()
            end
        else
            Fill.Size = UDim2.new(Value, 0, 1, 0)
            if Knob then
                Knob.Position = UDim2.new(Value, 0, 0.5, 0)
            end
        end
    end

    function ProgressBar:Get()
        return ProgressBar.Value
    end

    if ProgressBar.Callback then
        Container.InputBegan:Connect(function(Input)
            if Input.UserInputType ~= Enum.UserInputType.MouseButton1
                and Input.UserInputType ~= Enum.UserInputType.Touch then
                return
            end
            local Relative = math.clamp(
                (Input.Position.X - Container.AbsolutePosition.X) / math.max(Container.AbsoluteSize.X, 1),
                0, 1
            )
            ProgressBar:Set(Relative)
            Creator.SafeCallback(ProgressBar.Callback, Relative)
        end)
    end

    return ProgressBar.__type, ProgressBar
end

return Element
