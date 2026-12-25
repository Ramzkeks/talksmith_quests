local Q=TalksmithQuests
Q.Templates={
    wait="Simple errand",talk="Talk to an NPC",collect="Collecting and delivery",hunt="Clear the area",area="Wait in an area"
}
Q.Localize(Q.Templates, true)
function Q.FromTemplate(kind,id,author,pos)
    local d=Q.Definitions.New(id,author)
    d.meta.title=Q.Templates[kind] or d.meta.title
    local stage=d.nodes.stage
    if kind=="talk" then
        stage.objectives={{id="talk",type="talk",title=Q.L("Talk to the Quest Giver"),target=1,actor="giver"}}
    elseif kind=="collect" then
        stage.objectives={{id="collect",type="collect",title=Q.L("Collect the supplies"),target=3,item="supplies",placement=Q.Placement(pos)}}
        local delivery=Q.NewNode("Stage",560,80); delivery.title=Q.L("Delivery")
        delivery.objectives={{id="deliver",type="deliver",title=Q.L("Hand over the supplies"),target=3,item="supplies",actor="giver"}}
        stage.edges.done="delivery"; delivery.edges.done="reward"; d.nodes.delivery=delivery; d.nodes.reward.x=840; d.nodes.success.x=1120
    elseif kind=="hunt" then
        stage.objectives={{id="kill",type="kill",title=Q.L("Kill 3 zombies"),target=3,class="npc_zombie",owned=true}}
        stage.events.enter={}
        for i=1,3 do stage.events.enter[i]={id="spawn",params={class="npc_zombie",x=pos.x+i*64,y=pos.y+128,z=pos.z,cleanup="exit"}} end
    elseif kind=="area" then
        stage.objectives={{id="stay",type="stay",title=Q.L("Stay in the area for 10 seconds"),target=10,placement=Q.Placement(pos)}}
    end
    return d
end
