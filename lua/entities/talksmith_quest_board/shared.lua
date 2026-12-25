ENT.Type="anim"
ENT.Base="base_anim"
ENT.PrintName="TalkSmith Quest Board"
ENT.Category="TalkSmith"
ENT.Spawnable=true
ENT.AdminOnly=true
function ENT:Initialize()
    if SERVER then
        self:SetModel("models/props_c17/Frame002a.mdl"); self:PhysicsInit(SOLID_VPHYSICS); self:SetMoveType(MOVETYPE_NONE); self:SetSolid(SOLID_VPHYSICS); self:SetUseType(SIMPLE_USE)
        self:SetNWString("TSQName","Quest board"); self:SetNWBool("TSQShowName",true); self:SetNWFloat("TSQNameOffset",40)
    end
end
function ENT:Use(ply)
    if SERVER and IsValid(ply) and ply:IsPlayer() and ply:GetPos():DistToSqr(self:GetPos())<=(self.TSQAppearance and self.TSQAppearance.distance or 160)^2 then
        TalksmithQuests.Network.OpenOffer(ply,self)
    end
end
if CLIENT then function ENT:Draw() self:DrawModel() end end

-- Same settings as a quest NPC (see TalksmithQuests.BoardDefaults): model,
-- skin, parts, scale, the floating name and the interaction distance.
function ENT:ApplySettings(settings)
    if not SERVER then return end
    self.TSQAppearance=settings
    if self:GetModel()~=settings.model then
        self:SetModel(settings.model)
        self:PhysicsInit(SOLID_VPHYSICS); self:SetMoveType(MOVETYPE_NONE); self:SetSolid(SOLID_VPHYSICS)
    end
    self:SetModelScale(settings.scale,0); self:SetSkin(settings.skin)
    for index=0,self:GetNumBodyGroups()-1 do self:SetBodygroup(index,0) end
    local group=0
    for value in settings.bodygroups:gmatch("%d+") do self:SetBodygroup(group,tonumber(value)); group=group+1 end
    local phys=self:GetPhysicsObject()
    if IsValid(phys) then phys:EnableMotion(false) end
    self:SetNWString("TSQName",settings.name); self:SetNWString("TSQSubtitle",settings.subtitle)
    self:SetNWBool("TSQShowName",settings.show_name); self:SetNWFloat("TSQNameOffset",settings.name_offset)
end
