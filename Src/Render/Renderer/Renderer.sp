package Renderer

import RHI
import SDL
import ECS
import Array
import WindowComponent
import ShaderTools

triangleVertexSource := `
#version 460
#pragma shader_stage(vertex)

layout(location = 0) out vec3 outColor;

vec2 positions[3] = vec2[](
    vec2(0.0, -0.5),
    vec2(0.5, 0.5),
    vec2(-0.5, 0.5)
);

vec3 colors[3] = vec3[](
    vec3(1.0, 0.0, 0.0),
    vec3(0.0, 1.0, 0.0),
    vec3(0.0, 0.0, 1.0)
);

void main()
{
    gl_Position = vec4(positions[gl_VertexIndex], 0.0, 1.0);
    outColor = colors[gl_VertexIndex];
}
`;

triangleFragmentSource := `
#version 460
#pragma shader_stage(fragment)

layout(location = 0) in vec3 inColor;
layout(location = 0) out vec4 outColor;

void main()
{
    outColor = vec4(inColor, 1.0);
}
`;

FrameCount := 2;
CommandsCount: uint32 = 3;

state CommandGroup
{
    commands: [CommandsCount]Commands,
}

ref Commands CommandGroup::GetCommands(type: QueueType)
{
    return this.commands[type];
}

state Renderer
{
    renderPasses: Array<RenderPass>,

    window: *SDL.Window,
    device: *GPUDevice,
    commands: [FrameCount]CommandGroup,
    swapchain: Swapchain,

    renderGraph: RenderGraph,

    self: Entity,
    currentFrame: uint32
}

Renderer::(renderPasses: Array<RenderPass>)
{
    this.renderPasses = renderPasses;
}

Renderer::(renderPasses: []RenderPass)
{
    this.renderPasses.FromBuiltin(renderPasses);
    this.renderPasses = this.renderPasses.Copy();
}

Renderer::Destroy()
{

}

uint32 Renderer::Frame() => this.currentFrame % FrameCount;

Renderer::CreateCommands()
{
    device := this.device;
    
    queueTypes := [
        QueueType.Graphics,
        QueueType.Compute,
        QueueType.Transfer
    ];
    
    for (i .. FrameCount)
    {
        for (queueType in queueTypes)
        {
            this.commands[i].GetCommands(queueType) = device.CreateCommands(device, CommandsDesc:{queueType});
        }
    }
}

ref Commands Renderer::GetCommands(type: QueueType)
{
    return this.commands[this.Frame()].GetCommands(type);
}

Renderer::CreateSwapchain()
{
    device := this.device;
    window := this.window;

    windowSize := Window.GetWindowSize(window);
    width := windowSize.width;
    height := windowSize.height;

    swapchainDesc := SwapchainDesc();
    swapchainDesc.window = window;
    swapchainDesc.width = width;
    swapchainDesc.height = height;

    this.swapchain = device.CreateSwapchain(device, swapchainDesc);
}

Renderer::SetupRenderGraph(scene: Scene)
{
    this.renderGraph.Setup(scene, this.self, this.commands@, this.swapchain.GetImage(this.swapchain, 0).desc);
}

bool Renderer::Draw(scene: Scene)
{
    frame := this.Frame();
    commands := this.commands[frame]@;

    swapchainImageIndex := uint32(0);
    result := this.swapchain.AcquireNextImage(this.swapchain, swapchainImageIndex@);
    if (result == RHIError.OutOfDate)
    {
        return false;
    }

    swapchainImage := this.swapchain.GetImage(this.swapchain, swapchainImageIndex);
    toEnd := this.renderGraph.Execute(scene, this.self, frame, swapchainImage);

    // DRAW TRIANGLE
    device := this.device;
    compiler := InitShaderCompiler();
    defer delete compiler;

    vertexSpirv := CompileShader(triangleVertexSource, compiler, "TriangleVertex");
    defer delete vertexSpirv;
    vertexShaderDesc := ShaderDesc();
    defer delete vertexShaderDesc;
    for (i .. vertexSpirv.count) vertexShaderDesc.code.Add(vertexSpirv[i]~);
    vertexShader := device.CreateShader(device, vertexShaderDesc);

    fragmentSpirv := CompileShader(triangleFragmentSource, compiler, "TriangleFragment");
    defer delete fragmentSpirv;
    fragmentShaderDesc := ShaderDesc();
    defer delete fragmentShaderDesc;
    for (i .. fragmentSpirv.count) fragmentShaderDesc.code.Add(fragmentSpirv[i]~);
    fragmentShader := device.CreateShader(device, fragmentShaderDesc);

    layoutDesc := PipelineLayoutDesc();
    defer delete layoutDesc;

    pipelineDesc := GraphicsPipelineDesc();
    defer delete pipelineDesc;
    pipelineDesc.shaders.Add(vertexShader);
    pipelineDesc.shaders.Add(fragmentShader);
    pipelineDesc.layout = device.CreatePipelineLayout(device, layoutDesc);
    pipelineDesc.depthStencil.depthTest = false;
    pipelineDesc.depthStencil.depthWrite = false;
    pipelineDesc.blend.Add(BlendAttachment());
    pipelineDesc.colorFormats.Add(this.swapchain.desc.format);

    pipeline := device.CreateGraphicsPipeline(device, pipelineDesc);
    device.DestroyShader(device, vertexShader);
    device.DestroyShader(device, fragmentShader);

    viewDesc := ImageViewDesc();
    viewDesc.image = swapchainImage;
    viewDesc.type = ImageViewType.View2D;
    viewDesc.format = this.swapchain.desc.format;
    viewDesc.aspect = ImageAspectFlags.Color;
    swapchainView := device.CreateImageView(device, viewDesc);

    graphicsCommands := commands.GetCommands(QueueType.Graphics);

    toColorBarrier := ImageBarrier();
    toColorBarrier.image = swapchainImage;
    toColorBarrier.oldLayout = ImageLayout.Undefined;
    toColorBarrier.newLayout = ImageLayout.ColorTarget;
    toColorBarrier.srcStages = PipelineStageFlags.ColorOutput;
    toColorBarrier.srcAccess = AccessFlags.None;
    toColorBarrier.dstStages = PipelineStageFlags.ColorOutput;
    toColorBarrier.dstAccess = AccessFlags.ColorWrite;

    toColorDesc := BarrierDesc();
    defer delete toColorDesc;
    toColorDesc.images.Add(toColorBarrier);
    graphicsCommands.Barrier(graphicsCommands, toColorDesc);

    width := this.swapchain.desc.width;
    height := this.swapchain.desc.height;

    colorAttachment := RenderingAttachment();
    colorAttachment.view = swapchainView;
    colorAttachment.load = LoadOp.Clear;
    colorAttachment.store = StoreOp.Store;

    renderingDesc := RenderingDesc();
    defer delete renderingDesc;
    renderingDesc.area = Rect2D:{0, 0, width, height};
    renderingDesc.colors.Add(colorAttachment);

    graphicsCommands.BeginRendering(graphicsCommands, renderingDesc);
    graphicsCommands.BindGraphicsPipeline(graphicsCommands, pipeline);
    graphicsCommands.SetViewport(graphicsCommands, Viewport:{0.0, 0.0, width as float32, height as float32, 0.0, 1.0});
    graphicsCommands.SetScissor(graphicsCommands, Rect2D:{0, 0, width, height});
    graphicsCommands.SetCullMode(graphicsCommands, CullMode.None);
    graphicsCommands.Draw(graphicsCommands, DrawArgs:{3, 1, 0, 0});
    graphicsCommands.EndRendering(graphicsCommands);

    toPresentBarrier := ImageBarrier();
    toPresentBarrier.image = swapchainImage;
    toPresentBarrier.oldLayout = ImageLayout.ColorTarget;
    toPresentBarrier.newLayout = ImageLayout.Present;
    toPresentBarrier.srcStages = PipelineStageFlags.ColorOutput;
    toPresentBarrier.srcAccess = AccessFlags.ColorWrite;
    toPresentBarrier.dstStages = PipelineStageFlags.None;
    toPresentBarrier.dstAccess = AccessFlags.None;

    toPresentDesc := BarrierDesc();
    defer delete toPresentDesc;
    toPresentDesc.images.Add(toPresentBarrier);
    graphicsCommands.Barrier(graphicsCommands, toPresentDesc);

    for (queueType in toEnd)
    {
        commandBuffer := commands.GetCommands(queueType);
        commandBuffer.End(commandBuffer);
    }

    submitDesc := SubmitDesc();
    defer delete submitDesc;
    for (queueType in toEnd)
    {
        submitDesc.commands.Add(commands.GetCommands(queueType));
    }
    submitDesc.swapchain = this.swapchain@;

    graphicsQueue := device.GetQueue(device, QueueType.Graphics);
    graphicsQueue.Submit(graphicsQueue, submitDesc);
    presentResult := graphicsQueue.Present(graphicsQueue, this.swapchain);

    device.WaitIdle(device);
    device.DestroyImageView(device, swapchainView);
    device.DestroyGraphicsPipeline(device, pipeline);
    device.DestroyPipelineLayout(device, pipelineDesc.layout);

    this.currentFrame += 1;
    return presentResult != RHIError.OutOfDate;
}

RendererComponent := ECS.RegisterComponent<Renderer>(
	ComponentKind.Sparse
    ::(scene: Scene, entity: Entity, renderer: *Renderer)
	{
		renderer.Destroy();
	}
	::(scene: Scene, entity: Entity, renderer: *Renderer)
	{
        InitializeRHIInstance();

        device := GetRHIDevice();

        InitializeRendererEvents(device);

		windowData := scene.GetComponent<WindowData>(entity);
        renderer.window = windowData.window;
        renderer.device = device;
        renderer.self = entity;
        renderer.renderGraph = RenderGraph(renderer.device, renderer.renderPasses@);

        renderer.CreateCommands();
        renderer.CreateSwapchain();

        for (pass in renderer.renderPasses)
        {
            if (pass.Init)
            {
                pass.Init(pass, scene, entity, renderer.renderGraph);
            }
        }
        renderer.SetupRenderGraph(scene);
	}
);

RenderDrawSystem := ECS.RegisterSystem(
	::(scene: Scene, dt: float) 
	{
		for (ec in scene.Iterate<Renderer>())
		{
			renderer := ec.component;
			renderer.Draw(scene);
		}
	},
	SystemStep.Draw
);
