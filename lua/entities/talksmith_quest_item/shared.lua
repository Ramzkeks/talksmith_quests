ENT.Type="anim"
ENT.Base="base_anim"
ENT.PrintName="TalkSmith Quest Item"
ENT.Spawnable=false
function ENT:Initialize()
    if SERVER then
        self:SetModel(self.TSQModel or "models/Items/item_item_crate.mdl")
        self:SetModelScale(self.TSQModel and 1 or 0.35,0)
        self:PhysicsInit(SOLID_VPHYSICS); self:SetMoveType(MOVETYPE_NONE); self:SetSolid(SOLID_VPHYSICS); self:SetUseType(SIMPLE_USE)
    end
end
function ENT:CancelPickup()
    local ply=self.TSQOwner
    if IsValid(ply) and ply:GetNWEntity("TSQPickup")==self then ply:SetNWEntity("TSQPickup",NULL) end
    self.TSQPickupStart=nil
end
function ENT:Collect(ply)
    self.TSQConsumed=true
    local ok=TalksmithQuests.Runtime.Emit(ply,"collect",{run=self.TSQRun,objective=self.TSQObjective,item=self.TSQItem,slot=self.TSQSlot,key=TalksmithQuests.Runtime.BootID..":item:"..self:GetCreationID()})
    if ok then self:Remove() else self.TSQConsumed=false end
    return ok
end
function ENT:Use(ply)
    if not SERVER or self.TSQConsumed or ply~=self.TSQOwner or not TalksmithQuests.Runtime.Near(ply,self) then return end
    local duration=self.TSQPickupDuration or 0
    if duration<=0 then self:Collect(ply); return end
    if self.TSQPickupStart then return end
    self.TSQPickupStart=CurTime()
    ply:SetNWFloat("TSQPickupStart",self.TSQPickupStart)
    ply:SetNWFloat("TSQPickupDuration",duration)
    ply:SetNWEntity("TSQPickup",self)
    self:NextThink(CurTime()); return true
end
function ENT:Think()
    if not SERVER or not self.TSQPickupStart then return end
    local ply=self.TSQOwner
    if not IsValid(ply) or not ply:Alive() or not ply:KeyDown(IN_USE) or not TalksmithQuests.Runtime.Near(ply,self) or ply:GetEyeTrace().Entity~=self then self:CancelPickup(); return end
    local data=TalksmithQuests.Progress.Load(ply)
    local run=data and data.runs[self.TSQRun]
    if not run or run.status~="active" or run.paused or run.node~=self.TSQNode then self:CancelPickup(); return end
    if CurTime()-self.TSQPickupStart>=(self.TSQPickupDuration or 0) then
        self:CancelPickup(); self:Collect(ply); return
    end
    self:NextThink(CurTime()+0.05); return true
end
function ENT:OnRemove() if SERVER then self:CancelPickup() end end
if CLIENT then function ENT:Draw() self:DrawModel() end end
