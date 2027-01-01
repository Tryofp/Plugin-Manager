-- Native standalone Tools features. No Infinite Yield globals or command registry.
local Players=game:GetService("Players")
local UserInputService=game:GetService("UserInputService")
local RunService=game:GetService("RunService")
local Lighting=game:GetService("Lighting")
local LocalPlayer=Players.LocalPlayer
local Features={}

local function notify(title,message)
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification",{Title=title,Text=message,Duration=3})
    end)
end

Features.AntiAFK={
    Name="Anti AFK", Description="Mencegah karakter dianggap idle oleh game.",
    Start=function(context)
        if context.AntiAFKConnection then return true end
        local virtualUser=game:GetService("VirtualUser")
        context.AntiAFKConnection=LocalPlayer.Idled:Connect(function()
            pcall(function() virtualUser:CaptureController(); virtualUser:ClickButton2(Vector2.new(0,0)) end)
        end)
        notify("Anti AFK","Anti AFK aktif.")
        return true
    end,
    Stop=function(context)
        if context.AntiAFKConnection then context.AntiAFKConnection:Disconnect(); context.AntiAFKConnection=nil end
        notify("Anti AFK","Anti AFK dinonaktifkan.")
    end
}

-- Visual Environment uses one-shot local overrides and restores only values it still owns.
local function applyTracked(target, property, value, store)
    local ok, original = pcall(function() return target[property] end)
    if not ok then return end
    local setOK = pcall(function() target[property] = value end)
    if setOK then table.insert(store, {Target=target, Property=property, Original=original, Applied=value}) end
end

local function restoreTracked(store)
    for index = #store, 1, -1 do
        local item = store[index]
        pcall(function()
            if item.Target and item.Target.Parent ~= nil and item.Target[item.Property] == item.Applied then
                item.Target[item.Property] = item.Original
            elseif item.Target == Lighting and item.Target[item.Property] == item.Applied then
                item.Target[item.Property] = item.Original
            end
        end)
    end
    table.clear(store)
end

local visualStores = {}
local function makeVisualFeature(id, name, description, apply)
    local store
    return {
        Name=name,
        Description=description,
        Start=function()
            if store then return true end
            store={}
            visualStores[id]=store
            local ok,err=pcall(function() apply(store) end)
            if not ok then
                restoreTracked(store)
                store=nil
                visualStores[id]=nil
                warn("[Tryo Visual] "..id..": "..tostring(err))
                return false
            end
            notify(name,"Pengaturan visual lokal diaktifkan.")
            return true
        end,
        Stop=function()
            if store then restoreTracked(store); store=nil; visualStores[id]=nil end
            notify(name,"Pengaturan visual dipulihkan.")
        end
    }
end

Features.Fullbright=makeVisualFeature(
    "Fullbright","Brightness & Ambient",
    "Meningkatkan pencahayaan lokal tanpa mengubah waktu atau menghapus efek map.",
    function(store)
        applyTracked(Lighting,"Brightness",2,store)
        applyTracked(Lighting,"Ambient",Color3.fromRGB(200,200,200),store)
        applyTracked(Lighting,"OutdoorAmbient",Color3.fromRGB(200,200,200),store)
    end
)

Features.VisualFog=makeVisualFeature(
    "VisualFog","No Fog",
    "Mengurangi Fog dan Atmosphere secara lokal tanpa menghapus objeknya.",
    function(store)
        applyTracked(Lighting,"FogStart",0,store)
        applyTracked(Lighting,"FogEnd",100000,store)
        for _,effect in ipairs(Lighting:GetChildren()) do
            if effect:IsA("Atmosphere") then
                applyTracked(effect,"Density",0,store)
                applyTracked(effect,"Haze",0,store)
                applyTracked(effect,"Glare",0,store)
            end
        end
    end
)

Features.VisualTime=makeVisualFeature(
    "VisualTime","Daylight",
    "Mengatur ClockTime lokal ke siang hari.",
    function(store) applyTracked(Lighting,"ClockTime",14,store) end
)

Features.VisualShadows=makeVisualFeature(
    "VisualShadows","Disable Shadows",
    "Menonaktifkan GlobalShadows secara lokal.",
    function(store) applyTracked(Lighting,"GlobalShadows",false,store) end
)

Features.VisualPostFX=makeVisualFeature(
    "VisualPostFX","Disable Post FX",
    "Menonaktifkan Bloom, Blur, Color Correction, Depth of Field, dan Sun Rays lokal.",
    function(store)
        local supported={
            BloomEffect=true,BlurEffect=true,ColorCorrectionEffect=true,
            DepthOfFieldEffect=true,SunRaysEffect=true
        }
        for _,effect in ipairs(Lighting:GetChildren()) do
            if supported[effect.ClassName] then applyTracked(effect,"Enabled",false,store) end
        end
    end
)

local noFallConnection
Features.NoFallDamage={
    Name="No Fall Damage",
    Description="Melindungi jatuh tinggi berdasarkan jarak turun dari titik puncak, tanpa memperlambat lompatan normal.",
    Start=function()
        if noFallConnection then return true end
        local rayParams=RaycastParams.new()
        rayParams.FilterType=Enum.RaycastFilterType.Exclude
        local trackedCharacter=nil
        local peakY=nil
        local highFallActive=false
        local FALL_DISTANCE_THRESHOLD=8
        noFallConnection=RunService.Heartbeat:Connect(function()
            local character=LocalPlayer.Character
            if not character then
                trackedCharacter=nil
                peakY=nil
                highFallActive=false
                return
            end
            local humanoid=character:FindFirstChildOfClass("Humanoid")
            local root=character:FindFirstChild("HumanoidRootPart")
            if not humanoid or humanoid.Health<=0 or not root or not root:IsA("BasePart") then return end

            if trackedCharacter~=character then
                trackedCharacter=character
                peakY=root.Position.Y
                highFallActive=false
            end

            local grounded=humanoid.FloorMaterial~=Enum.Material.Air
            if grounded then
                peakY=root.Position.Y
                highFallActive=false
                return
            end

            local velocity=root.AssemblyLinearVelocity
            -- Keep the highest airborne position as the reference point.
            if not peakY or root.Position.Y>peakY then
                peakY=root.Position.Y
            end

            if velocity.Y>=-1 then return end

            -- A standard Roblox jump usually drops less than 8 studs from
            -- its apex. Higher jumps and ledge falls cross this threshold.
            if not highFallActive and peakY-root.Position.Y>=FALL_DISTANCE_THRESHOLD then
                highFallActive=true
            end
            if not highFallActive then return end

            rayParams.FilterDescendantsInstances={character}
            local ground=workspace:Raycast(root.Position,Vector3.new(0,-12,0),rayParams)
            local maxDownSpeed=ground and 16 or 35
            if velocity.Y < -maxDownSpeed then
                root.AssemblyLinearVelocity=Vector3.new(velocity.X,-maxDownSpeed,velocity.Z)
            end
        end)
        notify("No Fall Damage","High Fall Protection aktif. Lompatan normal tetap normal.")
        return true
    end,
    Stop=function()
        if noFallConnection then noFallConnection:Disconnect(); noFallConnection=nil end
        notify("No Fall Damage","Perlindungan jatuh dinonaktifkan.")
    end
}

local jumpConnection
Features.InfiniteJump={
    Name="Infinite Jump", Description="Mengizinkan JumpRequest saat karakter masih hidup.",
    Start=function()
        if jumpConnection then return true end
        jumpConnection=UserInputService.JumpRequest:Connect(function()
            local character=LocalPlayer.Character
            local humanoid=character and character:FindFirstChildOfClass("Humanoid")
            if humanoid and humanoid.Health>0 then humanoid:ChangeState(Enum.HumanoidStateType.Jumping) end
        end)
        notify("Infinite Jump","Infinite Jump aktif.")
        return true
    end,
    Stop=function()
        if jumpConnection then jumpConnection:Disconnect(); jumpConnection=nil end
        notify("Infinite Jump","Infinite Jump dinonaktifkan.")
    end
}

local noclipConnection,noclipCharacterConnection
local originalCollision={}
local function restoreCollision()
    for part,canCollide in pairs(originalCollision) do
        if part and part.Parent then pcall(function() part.CanCollide=canCollide end) end
    end
    table.clear(originalCollision)
end
local function applyNoclip(character)
    if not character then return end
    for _,object in ipairs(character:GetDescendants()) do
        if object:IsA("BasePart") then
            if originalCollision[object]==nil then originalCollision[object]=object.CanCollide end
            object.CanCollide=false
        end
    end
end
Features.Noclip={
    Name="Noclip", Description="Menonaktifkan tabrakan karakter secara lokal.",
    Start=function()
        if noclipConnection then return true end
        applyNoclip(LocalPlayer.Character)
        noclipCharacterConnection=LocalPlayer.CharacterAdded:Connect(function(character) task.wait(0.25); applyNoclip(character) end)
        noclipConnection=RunService.Stepped:Connect(function() applyNoclip(LocalPlayer.Character) end)
        notify("Noclip","Noclip aktif.")
        return true
    end,
    Stop=function()
        if noclipConnection then noclipConnection:Disconnect(); noclipConnection=nil end
        if noclipCharacterConnection then noclipCharacterConnection:Disconnect(); noclipCharacterConnection=nil end
        restoreCollision()
        notify("Noclip","Noclip dinonaktifkan.")
    end
}

local walkSpeedCharacterConnection
local walkSpeedPropertyConnection
local walkSpeedOriginals = {}
local walkSpeedContext
local walkSpeedActive = false
local walkSpeedBindToken = 0
local walkSpeedHumanoid

local function disconnectWalkSpeedProperty()
    if walkSpeedPropertyConnection then
        walkSpeedPropertyConnection:Disconnect()
        walkSpeedPropertyConnection=nil
    end
    walkSpeedHumanoid=nil
end

local function applyWalkSpeedTarget()
    local context=walkSpeedContext
    local humanoid=walkSpeedHumanoid
    if not walkSpeedActive or not context or not humanoid or not humanoid.Parent then return end
    local target=math.clamp(tonumber(context.WalkSpeedTarget) or 32,16,100)
    if humanoid.WalkSpeed~=target then
        pcall(function() humanoid.WalkSpeed=target end)
    end
end

local function bindWalkSpeedCharacter(character, token)
    task.spawn(function()
        local humanoid=character and character:WaitForChild("Humanoid",10)
        if not humanoid or not humanoid:IsA("Humanoid") then return end
        if not walkSpeedActive or token~=walkSpeedBindToken or LocalPlayer.Character~=character then return end

        disconnectWalkSpeedProperty()
        if walkSpeedOriginals[humanoid]==nil then
            walkSpeedOriginals[humanoid]=humanoid.WalkSpeed
        end
        walkSpeedHumanoid=humanoid
        applyWalkSpeedTarget()

        -- Match Infinite Yield loopws: react immediately whenever the game changes WalkSpeed.
        walkSpeedPropertyConnection=humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
            if not walkSpeedActive or walkSpeedHumanoid~=humanoid then return end
            applyWalkSpeedTarget()
        end)
    end)
end

local function restoreWalkSpeeds()
    walkSpeedActive=false
    walkSpeedBindToken=walkSpeedBindToken+1
    if walkSpeedCharacterConnection then
        walkSpeedCharacterConnection:Disconnect()
        walkSpeedCharacterConnection=nil
    end
    disconnectWalkSpeedProperty()
    for humanoid,speed in pairs(walkSpeedOriginals) do
        if humanoid and humanoid.Parent then
            pcall(function() humanoid.WalkSpeed=speed end)
        end
    end
    table.clear(walkSpeedOriginals)
    if walkSpeedContext then walkSpeedContext.WalkSpeedApply=nil end
    walkSpeedContext=nil
end

Features.WalkSpeed = {
    Name = "WalkSpeed",
    Description = "Mempertahankan kecepatan pilihan saat game mengubah WalkSpeed dan memasangnya kembali setelah respawn.",
    Start = function(context)
        if walkSpeedActive then
            walkSpeedContext=context
            context.WalkSpeedApply=applyWalkSpeedTarget
            applyWalkSpeedTarget()
            return true
        end
        walkSpeedActive=true
        walkSpeedContext=context
        context.WalkSpeedTarget=math.clamp(tonumber(context.WalkSpeedTarget) or 32,16,100)
        context.WalkSpeedApply=applyWalkSpeedTarget
        walkSpeedBindToken=walkSpeedBindToken+1
        local token=walkSpeedBindToken

        walkSpeedCharacterConnection=LocalPlayer.CharacterAdded:Connect(function(character)
            bindWalkSpeedCharacter(character,token)
        end)
        if LocalPlayer.Character then
            bindWalkSpeedCharacter(LocalPlayer.Character,token)
        end
        notify("WalkSpeed","Loop WalkSpeed aktif: "..tostring(context.WalkSpeedTarget))
        return true
    end,
    Stop = function()
        restoreWalkSpeeds()
        notify("WalkSpeed","Kecepatan karakter dipulihkan.")
    end
}

local InspectorPlayers = game:GetService("Players")
local InspectorWorkspace = game:GetService("Workspace")
local InspectorInput = game:GetService("UserInputService")
local InspectorHttp = game:GetService("HttpService")
local InspectorMarketplace = game:GetService("MarketplaceService")
local InspectorPlayer = InspectorPlayers.LocalPlayer
local inspectorController

local function inspectorMake(className, props, parent)
    local object = Instance.new(className)
    for key, value in pairs(props or {}) do object[key] = value end
    object.Parent = parent
    return object
end
local function inspectorCorner(parent, radius)
    inspectorMake("UICorner", {CornerRadius = UDim.new(0, radius or 8)}, parent)
end
local function inspectorPath(instance)
    local ok, path = pcall(function() return instance:GetFullName() end)
    return ok and path or instance.Name
end
local function inspectorMapName()
    local ok, info = pcall(function() return InspectorMarketplace:GetProductInfo(game.PlaceId) end)
    local name = ok and info and info.Name or ("Place_" .. tostring(game.PlaceId))
    return tostring(name):gsub('[%z\1-\31<>:"/\\|?*]', "_")
end
local function inspectorSerialize(instance)
    local data = {Name=instance.Name, ClassName=instance.ClassName, Path=inspectorPath(instance), Properties={}, Children={}}
    pcall(function()
        if instance:IsA("BasePart") then
            data.Properties.Position={instance.Position.X,instance.Position.Y,instance.Position.Z}
            data.Properties.Size={instance.Size.X,instance.Size.Y,instance.Size.Z}
            data.Properties.Anchored=instance.Anchored
            data.Properties.CanCollide=instance.CanCollide
            data.Properties.CanTouch=instance.CanTouch
        elseif instance:IsA("Model") then
            data.Properties.PrimaryPart=instance.PrimaryPart and instance.PrimaryPart.Name or nil
        end
    end)
    for _,child in ipairs(instance:GetChildren()) do
        table.insert(data.Children,{Name=child.Name,ClassName=child.ClassName})
    end
    return data
end

Features.MobileInspector = {
    Name = "Mobile Click Inspector",
    Description = "Explorer Workspace bertingkat, pilih objek dari tree atau layar, dan tampilkan Highlight.",
    Start = function()
        if inspectorController then return true end
        local self={Connections={},Selected=nil,Active=true,Expanded={[InspectorWorkspace]=true}}
        inspectorController=self
        local gui=inspectorMake("ScreenGui",{Name="TryoMobileInspector",ResetOnSpawn=false,DisplayOrder=999990,ZIndexBehavior=Enum.ZIndexBehavior.Sibling})
        local parent
        pcall(function() parent=game:GetService("CoreGui") end)
        local parentOK=false
        if parent then parentOK=pcall(function() gui.Parent=parent end) end
        if not parentOK then gui.Parent=InspectorPlayer:WaitForChild("PlayerGui") end
        self.Gui=gui

        local frame=inspectorMake("Frame",{Name="Panel",Size=UDim2.fromOffset(330,430),Position=UDim2.new(1,-342,0.5,-215),BackgroundColor3=Color3.fromRGB(25,33,49),BackgroundTransparency=0.08,BorderSizePixel=0,Active=true},gui)
        inspectorCorner(frame,10)
        inspectorMake("UIStroke",{Color=Color3.fromRGB(110,145,190),Transparency=0.35},frame)
        local top=inspectorMake("Frame",{Size=UDim2.new(1,0,0,34),BackgroundColor3=Color3.fromRGB(43,73,108),BorderSizePixel=0,Active=true},frame)
        inspectorCorner(top,9)
        inspectorMake("TextLabel",{BackgroundTransparency=1,Position=UDim2.fromOffset(10,0),Size=UDim2.new(1,-75,1,0),Text="MOBILE INSPECTOR  /  WORKSPACE",TextColor3=Color3.fromRGB(245,248,255),Font=Enum.Font.GothamBold,TextSize=10,TextXAlignment=Enum.TextXAlignment.Left},top)
        local close=inspectorMake("TextButton",{Size=UDim2.fromOffset(27,25),Position=UDim2.new(1,-31,0,4),Text="×",TextSize=18,Font=Enum.Font.GothamBold,TextColor3=Color3.new(1,1,1),BackgroundColor3=Color3.fromRGB(160,70,90),BorderSizePixel=0},top)
        inspectorCorner(close,6)
        local status=inspectorMake("TextLabel",{BackgroundTransparency=1,Position=UDim2.fromOffset(9,37),Size=UDim2.new(1,-18,0,17),Text="Workspace • ketuk nama untuk memilih, panah untuk buka folder",TextColor3=Color3.fromRGB(110,220,240),Font=Enum.Font.Gotham,TextSize=8,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd},frame)
        local search=inspectorMake("TextBox",{Position=UDim2.fromOffset(9,57),Size=UDim2.new(1,-18,0,27),BackgroundColor3=Color3.fromRGB(15,21,33),TextColor3=Color3.fromRGB(235,240,250),PlaceholderText="Cari nama di Workspace...",PlaceholderColor3=Color3.fromRGB(130,145,165),Text="",ClearTextOnFocus=false,Font=Enum.Font.Gotham,TextSize=10,BorderSizePixel=0},frame)
        inspectorCorner(search,6)
        local tree=inspectorMake("ScrollingFrame",{Position=UDim2.fromOffset(9,89),Size=UDim2.new(1,-18,0,190),BackgroundColor3=Color3.fromRGB(15,21,32),BackgroundTransparency=0.08,BorderSizePixel=0,ScrollBarThickness=5,CanvasSize=UDim2.new()},frame)
        inspectorCorner(tree,6)
        local treeLayout=inspectorMake("UIListLayout",{Padding=UDim.new(0,1),SortOrder=Enum.SortOrder.LayoutOrder},tree)
        local info=inspectorMake("TextLabel",{BackgroundColor3=Color3.fromRGB(15,21,32),BackgroundTransparency=0.08,Position=UDim2.fromOffset(9,285),Size=UDim2.new(1,-18,0,64),Text="Belum ada objek dipilih.",TextColor3=Color3.fromRGB(235,239,248),Font=Enum.Font.Gotham,TextSize=9,TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top,BorderSizePixel=0},frame)
        inspectorCorner(info,6)
        inspectorMake("UIPadding",{PaddingLeft=UDim.new(0,7),PaddingTop=UDim.new(0,5),PaddingRight=UDim.new(0,5)},info)
        local path=inspectorMake("TextLabel",{BackgroundTransparency=1,Position=UDim2.fromOffset(10,352),Size=UDim2.new(1,-20,0,27),Text="Path: -",TextColor3=Color3.fromRGB(125,240,190),Font=Enum.Font.Gotham,TextSize=8,TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top},frame)
        local function inspectorHighlight(instance)
            if self.Highlight then self.Highlight:Destroy(); self.Highlight=nil end
            if not instance then return end
            local adornee=nil
            if instance:IsA("BasePart") or instance:IsA("Model") then
                adornee=instance
            elseif instance:IsA("Folder") or instance:IsA("Workspace") then
                adornee=instance:FindFirstChildWhichIsA("BasePart",true)
                if not adornee then adornee=instance:FindFirstChildWhichIsA("Model",true) end
            end
            if adornee then
                local h=Instance.new("Highlight")
                h.Name="TryoInspectorSelection"
                h.Adornee=adornee
                h.FillColor=Color3.fromRGB(40,170,255)
                h.FillTransparency=0.72
                h.OutlineColor=Color3.fromRGB(100,220,255)
                h.OutlineTransparency=0
                h.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
                h.Parent=InspectorWorkspace
                self.Highlight=h
            end
        end
        local function selectObject(instance, source)
            if not instance or not instance.Parent and instance~=InspectorWorkspace then return end
            self.Selected=instance
            inspectorHighlight(instance)
            local children={}
            for _,child in ipairs(instance:GetChildren()) do
                table.insert(children,child.Name.." ("..child.ClassName..")")
            end
            info.Text=string.format("Name: %s\nClass: %s\nChildren: %s",instance.Name,instance.ClassName,#children>0 and table.concat(children,", ") or "None")
            path.Text="Path: "..inspectorPath(instance)
            status.Text=(source or "Dipilih").." • "..instance.ClassName
        end
        local function refreshTree()
            for _,child in ipairs(tree:GetChildren()) do
                if child:IsA("Frame") then child:Destroy() end
            end
            local query=string.lower(search.Text or "")
            local order=0
            local function addNode(instance,depth)
                if query~="" and not string.find(string.lower(instance.Name),query,1,true) then
                    local hasMatch=false
                    for _,desc in ipairs(instance:GetDescendants()) do
                        if string.find(string.lower(desc.Name),query,1,true) then hasMatch=true; break end
                    end
                    if not hasMatch then return end
                end
                order=order+1
                local row=inspectorMake("Frame",{Size=UDim2.new(1,-3,0,23),BackgroundColor3=(self.Selected==instance and Color3.fromRGB(42,82,119) or Color3.fromRGB(27,37,54)),BackgroundTransparency=0.12,BorderSizePixel=0,LayoutOrder=order},tree)
                local children=instance:GetChildren()
                local expandable=#children>0
                local toggle=inspectorMake("TextButton",{Position=UDim2.fromOffset(depth*13+2,1),Size=UDim2.fromOffset(20,21),Text=expandable and (self.Expanded[instance] and "▾" or "▸") or " ",TextColor3=Color3.fromRGB(150,205,245),BackgroundTransparency=1,Font=Enum.Font.GothamBold,TextSize=12,BorderSizePixel=0},row)
                local choose=inspectorMake("TextButton",{Position=UDim2.fromOffset(depth*13+22,1),Size=UDim2.new(1,-depth*13-25,1,-2),Text=instance.Name.."  ["..instance.ClassName.."]",TextColor3=Color3.fromRGB(225,235,248),BackgroundTransparency=1,Font=Enum.Font.Gotham,TextSize=9,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd,BorderSizePixel=0},row)
                toggle.Activated:Connect(function()
                    if expandable then self.Expanded[instance]=not self.Expanded[instance]; refreshTree() end
                end)
                choose.Activated:Connect(function() selectObject(instance,"Tree") ; refreshTree() end)
                if self.Expanded[instance] then
                    table.sort(children,function(a,b) return string.lower(a.Name)<string.lower(b.Name) end)
                    for _,child in ipairs(children) do addNode(child,depth+1) end
                end
            end
            addNode(InspectorWorkspace,0)
            tree.CanvasSize=UDim2.new(0,0,0,treeLayout.AbsoluteContentSize.Y+4)
        end
        local function button(text,x,width,callback)
            local b=inspectorMake("TextButton",{Position=UDim2.fromOffset(x,389),Size=UDim2.fromOffset(width,29),Text=text,TextColor3=Color3.fromRGB(245,248,255),Font=Enum.Font.GothamBold,TextSize=8,BackgroundColor3=Color3.fromRGB(65,86,125),BorderSizePixel=0},frame)
            inspectorCorner(b,6)
            b.Activated:Connect(callback)
        end
        button("COPY PATH",9,82,function()
            if not self.Selected then status.Text="Pilih objek dahulu."; return end
            if type(setclipboard)=="function" and pcall(setclipboard,inspectorPath(self.Selected)) then status.Text="Full path berhasil disalin."
            else status.Text="Clipboard tidak tersedia." end
        end)
        button("EXPORT JSON",96,92,function()
            if not self.Selected then status.Text="Pilih objek dahulu."; return end
            if type(writefile)~="function" or type(isfolder)~="function" or type(makefolder)~="function" then status.Text="File API tidak tersedia."; return end
            local ok,result=pcall(function()
                local folder="MobileInspectorExports"
                if not isfolder(folder) then makefolder(folder) end
                local safePart=tostring(self.Selected.Name):gsub('[%z\1-\31<>:"/\\|?*]',"_")
                local file=string.format("%s/%s_%s_%s.json",folder,inspectorMapName(),safePart,os.date("%H%M%S"))
                writefile(file,InspectorHttp:JSONEncode(inspectorSerialize(self.Selected)))
                return file
            end)
            status.Text=ok and ("Saved: "..result) or ("Export gagal: "..tostring(result))
        end)
        button("CLEAR",194,82,function()
            self.Selected=nil
            if self.Highlight then self.Highlight:Destroy(); self.Highlight=nil end
            info.Text="Belum ada objek dipilih."
            path.Text="Path: -"
            status.Text="Pilihan dibersihkan."
            refreshTree()
        end)

        local dragging,dragInput,dragStart,startPos=false,nil,nil,nil
        local actionName="TryoInspectorDrag_"..tostring(InspectorPlayer.UserId)
        local function sink() return Enum.ContextActionResult.Sink end
        table.insert(self.Connections,top.InputBegan:Connect(function(input)
            if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then
                dragging=true; dragInput=input; dragStart=input.Position; startPos=frame.Position
                pcall(function() game:GetService("ContextActionService"):BindActionAtPriority(actionName,sink,false,3000,Enum.UserInputType.MouseButton1,Enum.UserInputType.Touch) end)
            end
        end))
        table.insert(self.Connections,InspectorInput.InputChanged:Connect(function(input)
            if not dragging then return end
            local matches=input==dragInput or (dragInput and dragInput.UserInputType==Enum.UserInputType.MouseButton1 and input.UserInputType==Enum.UserInputType.MouseMovement)
            if matches then
                local delta=input.Position-dragStart
                frame.Position=UDim2.new(startPos.X.Scale,startPos.X.Offset+delta.X,startPos.Y.Scale,startPos.Y.Offset+delta.Y)
            end
        end))
        table.insert(self.Connections,InspectorInput.InputEnded:Connect(function(input)
            if dragging and (input==dragInput or input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch) then
                dragging=false; dragInput=nil
                pcall(function() game:GetService("ContextActionService"):UnbindAction(actionName) end)
            end
        end))
        table.insert(self.Connections,InspectorInput.TouchTapInWorld:Connect(function(position,processed)
            if not self.Active or processed then return end
            local camera=InspectorWorkspace.CurrentCamera
            if not camera then return end
            local ray=camera:ViewportPointToRay(position.X,position.Y)
            local params=RaycastParams.new()
            params.FilterType=Enum.RaycastFilterType.Exclude
            if InspectorPlayer.Character then params.FilterDescendantsInstances={InspectorPlayer.Character} end
            local result=InspectorWorkspace:Raycast(ray.Origin,ray.Direction*500,params)
            if result and result.Instance then
                local selected=result.Instance
                selectObject(selected,"Tap layar")
                local parentNode=selected.Parent
                while parentNode and parentNode~=InspectorWorkspace do
                    self.Expanded[parentNode]=true
                    parentNode=parentNode.Parent
                end
                refreshTree()
            end
        end))
        table.insert(self.Connections,search:GetPropertyChangedSignal("Text"):Connect(refreshTree))
        close.Activated:Connect(function()
            if inspectorController then Features.MobileInspector.Stop() end
        end)
        refreshTree()
        return true
    end,
    Stop = function()
        local self=inspectorController
        if not self then return end
        self.Active=false
        for _,connection in ipairs(self.Connections) do pcall(function() connection:Disconnect() end) end
        pcall(function() game:GetService("ContextActionService"):UnbindAction("TryoInspectorDrag_"..tostring(InspectorPlayer.UserId)) end)
        if self.Highlight then pcall(function() self.Highlight:Destroy() end) end
        if self.Gui then self.Gui:Destroy() end
        inspectorController=nil
    end
}

return Features
