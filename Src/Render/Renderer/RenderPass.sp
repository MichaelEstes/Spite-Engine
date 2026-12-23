package Renderer

import ECS

state RenderPass
{
    name: string,
    Init: ::bool(RenderPass, Scene, Entity, RenderGraph),
    Setup: ::bool(RenderPass, Scene, Entity, RenderGraph),
    Execute: ::(RenderPass, Scene, Entity, RenderGraph),
    Destroy: ::(RenderPass, Scene, Entity, RenderGraph),
    Resize: ::(RenderPass, Scene, Entity, RenderGraph),
    data: *any
}
