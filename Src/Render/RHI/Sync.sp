package RHI

import Array

state Fence
{
    handle: *any
}

state FenceSubmit
{
    fence: Fence,
    value: uint64,
    stages: PipelineStageFlags
}

enum AccessFlags: uint64
{
    None = 0,
    IndirectArgument = 1 << 0,
    IndexBuffer = 1 << 1,
    VertexBuffer = 1 << 2,
    UniformBuffer = 1 << 3,
    ShaderRead = 1 << 5,
    ShaderWrite = 1 << 6,
    ColorRead = 1 << 7,
    ColorWrite = 1 << 8,
    DepthStencilRead = 1 << 9,
    DepthStencilWrite = 1 << 10,
    CopyRead = 1 << 11,
    CopyWrite = 1 << 12,
    HostRead = 1 << 13,
    HostWrite = 1 << 14,
    AccelerationStructureRead = 1 << 21,
    AccelerationStructureWrite = 1 << 22
}

state MemoryBarrier
{
    srcStages: PipelineStageFlags,
    srcAccess: AccessFlags,
    dstStages: PipelineStageFlags,
    dstAccess: AccessFlags
}

state BufferBarrier
{
    buffer: Buffer,
    offset: uint64,
    size: uint64,

    srcStages: PipelineStageFlags,
    srcAccess: AccessFlags,
    dstStages: PipelineStageFlags,
    dstAccess: AccessFlags,

    srcQueue: QueueType,
    dstQueue: QueueType
}

state ImageBarrier
{
    image: Image,
    subresource: ImageSubresource,

    oldLayout: ImageLayout,
    newLayout: ImageLayout,

    srcStages: PipelineStageFlags,
    srcAccess: AccessFlags,
    dstStages: PipelineStageFlags,
    dstAccess: AccessFlags,

    srcQueue: QueueType,
    dstQueue: QueueType
}

state BarrierDesc
{
    memory: Array<MemoryBarrier>,
    buffers: Array<BufferBarrier>,
    images: Array<ImageBarrier>
}

BarrierDesc::delete
{
    delete this.memory;
    delete this.buffers;
    delete this.images;
}
