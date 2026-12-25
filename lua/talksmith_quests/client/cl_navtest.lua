local Q = TalksmithQuests

-- Draws the path of NPCs driven by talksmith_quest_nav_* test commands:
-- teal line and dots for the planned path, yellow for the current segment.
local paths = {}

net.Receive("tsq_nav_debug", function()
    local index = net.ReadUInt(16)
    local points = {}
    for i = 1, net.ReadUInt(8) do
        points[i] = net.ReadVector()
    end
    local hasTarget = net.ReadBool()
    local target = net.ReadVector()
    paths[index] = { points = points, target = hasTarget and target or nil, expires = CurTime() + 60 }
end)

hook.Add("PostDrawTranslucentRenderables", "TalksmithQuests.NavTest", function(depth, skybox)
    if skybox or not next(paths) then
        return
    end
    local accent = Q.Theme and Q.Theme.blue or Color(78, 164, 176)
    local current = Color(210, 162, 72)
    render.SetColorMaterial()
    for index, path in pairs(paths) do
        local npc = Entity(index)
        if CurTime() > path.expires or not IsValid(npc) then
            paths[index] = nil
        else
            local previous = npc:GetPos() + Vector(0, 0, 4)
            for _, point in ipairs(path.points) do
                render.DrawLine(previous, point + Vector(0, 0, 4), accent, true)
                render.DrawSphere(point + Vector(0, 0, 4), 4, 8, 8, accent)
                previous = point + Vector(0, 0, 4)
            end
            if path.target then
                render.DrawLine(npc:GetPos() + Vector(0, 0, 8), path.target + Vector(0, 0, 8), current, true)
                render.DrawSphere(path.target + Vector(0, 0, 8), 7, 10, 10, current)
            end
        end
    end
end)
