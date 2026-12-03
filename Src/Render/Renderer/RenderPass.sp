package Renderer

import ECS

state RenderPass
{
    name: string,
    Init: ::bool(RenderPass, Scene, Entity),
    Setup: ::bool(RenderPass, Scene, Entity, RenderGraph),
    Execute: ::(RenderPass, Scene, Entity, RenderGraph),
    Destroy: ::(RenderPass, Scene, Entity),
    Resize: ::(RenderPass, Scene, Entity),
    data: *any
}
