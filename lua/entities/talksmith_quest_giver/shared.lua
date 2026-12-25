ENT.Type="anim"
ENT.Base="base_anim"
ENT.PrintName="TalkSmith Quest Giver"
ENT.Category="TalkSmith"
ENT.Spawnable=true
ENT.AdminOnly=true
ENT.AutomaticFrameAdvance=true
function ENT:Initialize()
    if SERVER then self:SetModel("models/Humans/Group01/male_02.mdl"); self:SetSolid(SOLID_BBOX); self:SetCollisionBounds(Vector(-16,-16,0),Vector(16,16,72)); self:SetMoveType(MOVETYPE_NONE); self:SetUseType(SIMPLE_USE); self:ResetSequence("idle_all_01") end
end
function ENT:Use(ply) if SERVER and IsValid(ply) and ply:IsPlayer() and ply:GetPos():DistToSqr(self:GetPos())<=(self.TSQAppearance and self.TSQAppearance.distance or 160)^2 then TalksmithQuests.Network.OpenOffer(ply,self) end end
if CLIENT then function ENT:Draw() self:DrawModel() end end

function ENT:ApplySettings(settings)
    if not SERVER then return end
    self.TSQAppearance=settings
    self:SetModel(settings.model); self:SetModelScale(settings.scale,0); self:SetSkin(settings.skin)
    self:SetCollisionBounds(Vector(-16,-16,0)*settings.scale,Vector(16,16,72)*settings.scale)
    for index=0,self:GetNumBodyGroups()-1 do self:SetBodygroup(index,0) end
    local group=0
    for value in settings.bodygroups:gmatch("%d+") do self:SetBodygroup(group,tonumber(value)); group=group+1 end
    self:StartIdleAnimation()
    self:SetNWString("TSQName",settings.name); self:SetNWString("TSQSubtitle",settings.subtitle)
    self:SetNWBool("TSQShowName",settings.show_name); self:SetNWFloat("TSQNameOffset",settings.name_offset)
end

function ENT:StartIdleAnimation()
    local settings=self.TSQAppearance or {}
    local names=settings.sequences or {}
    local name=#names>0 and names[math.random(#names)] or settings.sequence or ""
    local sequence=name~="" and self:LookupSequence(name) or -1
    if sequence<0 then sequence=self:SelectWeightedSequence(ACT_IDLE) end
    if sequence<0 then
        for _,candidate in ipairs({"idle_all_01","idle_subtle","idle_unarmed","idle01","idle"}) do
            sequence=self:LookupSequence(candidate)
            if sequence>=0 then break end
        end
    end
    self.TSQNextIdle=nil
    if sequence>=0 then
        self:ResetSequence(sequence); self:SetCycle(0); self:SetPlaybackRate(1)
        self.TSQNextIdle=CurTime()+math.max(self:SequenceDuration(sequence),0.2)
    end
end

function ENT:Think()
    if SERVER then
        if self.TSQNextIdle and CurTime()>=self.TSQNextIdle then self:StartIdleAnimation() end
        self:NextThink(CurTime()+0.05)
        return true
    end
end
