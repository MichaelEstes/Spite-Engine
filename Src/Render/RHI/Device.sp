package RHI

import Atomic

state GPUDevice
{
    handle: *any,
    allocator: GPUAllocator,
    deviceTimeline: Fence,
    deviceTimelineValue := Atomic<uint64>(0),

    // Device
    WaitIdle: ::(*GPUDevice),
    Destroy: ::(*GPUDevice),
    GetQueue: ::GPUQueue(*GPUDevice, QueueType),
    GetFormatSupport: ::FormatSupportFlags(*GPUDevice, GPUFormat),
    GetMemoryBudget: ::GPUMemoryBudget(*GPUDevice),

    // Memory
    AllocateMemory: ::GPUMemory(*GPUDevice, GPUMemoryDesc),
    FreeMemory: ::(*GPUDevice, GPUMemory),
    MapMemory: ::*byte(*GPUDevice, GPUMemory),
    UnmapMemory: ::(*GPUDevice, GPUMemory),
    FlushMemory: ::(*GPUDevice, GPUMemory, uint64, uint64),
    InvalidateMemory: ::(*GPUDevice, GPUMemory, uint64, uint64),

    // Buffers
    CreateBuffer: ::Buffer(*GPUDevice, BufferDesc),
    DestroyBuffer: ::(*GPUDevice, Buffer),
    GetBufferMemoryRequirements: ::GPUMemoryRequirements(*GPUDevice, Buffer),
    BindBufferMemory: ::(*GPUDevice, Buffer, GPUMemory, uint64),
    GetBufferAddress: ::GPUAddress(*GPUDevice, Buffer),

    // Images
    CreateImage: ::Image(*GPUDevice, ImageDesc),
    DestroyImage: ::(*GPUDevice, Image),
    GetImageMemoryRequirements: ::GPUMemoryRequirements(*GPUDevice, Image),
    BindImageMemory: ::(*GPUDevice, Image, GPUMemory, uint64),
    CreateImageView: ::ImageView(*GPUDevice, ImageViewDesc),
    DestroyImageView: ::(*GPUDevice, ImageView),
    CreateSampler: ::Sampler(*GPUDevice, SamplerDesc),
    DestroySampler: ::(*GPUDevice, Sampler),

    // Binding layouts and sets
    CreateBindingLayout: ::BindingLayout(*GPUDevice, BindingLayoutDesc),
    CreateBindlessLayout: ::BindingLayout(*GPUDevice, BindlessLayoutDesc),
    DestroyBindingLayout: ::(*GPUDevice, BindingLayout),
    CreateDescriptorPool: ::DescriptorPool(*GPUDevice, DescriptorPoolDesc),
    DestroyDescriptorPool: ::(*GPUDevice, DescriptorPool),
    ResetDescriptorPool: ::(*GPUDevice, DescriptorPool),
    CreateBindingSet: ::BindingSet(*GPUDevice, DescriptorPool, BindingLayout, BindingSetDesc),
    DestroyBindingSet: ::(*GPUDevice, DescriptorPool, BindingSet),
    CreateDescriptorTable: ::DescriptorTable(*GPUDevice, BindingLayout),
    DestroyDescriptorTable: ::(*GPUDevice, DescriptorTable),
    WriteDescriptorTable: ::bool(*GPUDevice, DescriptorTable, BindingSetItem),

    // Shaders and pipelines
    CreateShader: ::Shader(*GPUDevice, ShaderDesc),
    DestroyShader: ::(*GPUDevice, Shader),
    CreatePipelineLayout: ::PipelineLayout(*GPUDevice, PipelineLayoutDesc),
    DestroyPipelineLayout: ::(*GPUDevice, PipelineLayout),
    CreateGraphicsPipeline: ::GraphicsPipeline(*GPUDevice, GraphicsPipelineDesc),
    DestroyGraphicsPipeline: ::(*GPUDevice, GraphicsPipeline),
    CreateComputePipeline: ::ComputePipeline(*GPUDevice, ComputePipelineDesc),
    DestroyComputePipeline: ::(*GPUDevice, ComputePipeline),

    // Swapchain
    CreateSwapchain: ::Swapchain(*GPUDevice, SwapchainDesc),
    DestroySwapchain: ::(*GPUDevice, Swapchain),

    // Commands
    CreateCommands: ::Commands(*GPUDevice, CommandsDesc),
    DestroyCommands: ::(*GPUDevice, Commands),
    ResetCommands: ::(*GPUDevice, Commands),

    // Synchronization
    CreateFence: ::Fence(*GPUDevice, uint64),
    DestroyFence: ::(*GPUDevice, Fence),
    GetFenceValue: ::uint64(*GPUDevice, Fence),
    WaitFence: ::bool(*GPUDevice, Fence, uint64, uint64),
    SignalFence: ::(*GPUDevice, Fence, uint64),
}
