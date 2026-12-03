package RHI

import Array

enum IndexType: uint32
{
    UInt16,
    UInt32
}

enum LoadOp: uint32
{
    Load,
    Clear,
    DontCare
}

enum StoreOp: uint32
{
    Store,
    DontCare
}

state ClearValue
{
    color: [4]float32,
    depth: float32 = 1.0,
    stencil: uint32
}

state RenderingAttachment
{
    view: ImageView,
    load: LoadOp,
    store: StoreOp,
    clear: ClearValue
}

state Rect2D
{
    x: int32,
    y: int32,
    width: uint32,
    height: uint32
}

state Viewport
{
    x: float32,
    y: float32,
    width: float32,
    height: float32,
    minDepth: float32,
    maxDepth: float32 = 1.0
}

state RenderingDesc
{
    area: Rect2D,
    colors: Array<RenderingAttachment>,
    depth: RenderingAttachment,
    stencil: RenderingAttachment
}

RenderingDesc::delete
{
    delete this.colors;
}

state VertexBufferBinding
{
    buffer: Buffer,
    offset: uint64
}

state DrawArgs
{
    vertexCount: uint32,
    instanceCount: uint32 = 1,
    firstVertex: uint32,
    firstInstance: uint32
}

state DrawIndexedArgs
{
    indexCount: uint32,
    instanceCount: uint32 = 1,
    firstIndex: uint32,
    vertexOffset: int32,
    firstInstance: uint32
}

state BufferCopyRegion
{
    srcOffset: uint64,
    dstOffset: uint64,
    size: uint64
}

state ImageCopyRegion
{
    srcSubresource: ImageSubresource,
    srcOffset: [3]int32,
    dstSubresource: ImageSubresource,
    dstOffset: [3]int32,
    extent: [3]uint32
}

state BufferImageCopyRegion
{
    bufferOffset: uint64,
    bufferRowLength: uint32,
    bufferImageHeight: uint32,
    imageSubresource: ImageSubresource,
    imageOffset: [3]int32,
    imageExtent: [3]uint32
}

state ImageBlitRegion
{
    srcSubresource: ImageSubresource,
    srcMin: [3]int32,
    srcMax: [3]int32,
    dstSubresource: ImageSubresource,
    dstMin: [3]int32,
    dstMax: [3]int32
}

state CommandsDesc
{
    queue: QueueType
}

state Commands
{
    handle: *any,
    queue: QueueType,

    // Recording
    Begin: ::(Commands),
    End: ::(Commands),

    // Synchronization
    Barrier: ::(Commands, BarrierDesc),

    // Rendering
    BeginRendering: ::(Commands, RenderingDesc),
    EndRendering: ::(Commands),

    // State
    BindGraphicsPipeline: ::(Commands, GraphicsPipeline),
    BindComputePipeline: ::(Commands, ComputePipeline),
    BindGraphicsBindingSet: ::(Commands, GraphicsPipeline, BindingSet, uint32),
    BindComputeBindingSet: ::(Commands, ComputePipeline, BindingSet, uint32),
    BindGraphicsDescriptorTable: ::(Commands, GraphicsPipeline, DescriptorTable, uint32),
    BindComputeDescriptorTable: ::(Commands, ComputePipeline, DescriptorTable, uint32),
    GraphicsPushConstants: ::(Commands, GraphicsPipeline, *byte, uint32, uint32),
    ComputePushConstants: ::(Commands, ComputePipeline, *byte, uint32, uint32),
    SetViewport: ::(Commands, Viewport),
    SetScissor: ::(Commands, Rect2D),
    SetCullMode: ::(Commands, CullMode),
    SetStencilReference: ::(Commands, uint32),
    SetBlendConstants: ::(Commands, [4]float32),

    // Geometry
    BindVertexBuffers: ::(Commands, uint32, Array<VertexBufferBinding>),
    BindIndexBuffer: ::(Commands, Buffer, uint64, IndexType),

    // Draws
    Draw: ::(Commands, DrawArgs),
    DrawIndexed: ::(Commands, DrawIndexedArgs),
    DrawIndirect: ::(Commands, Buffer, uint64, uint32, uint32),
    DrawIndexedIndirect: ::(Commands, Buffer, uint64, uint32, uint32),
    DrawIndirectCount: ::(Commands, Buffer, uint64, Buffer, uint64, uint32, uint32),
    DrawIndexedIndirectCount: ::(Commands, Buffer, uint64, Buffer, uint64, uint32, uint32),
    DispatchMesh: ::(Commands, uint32, uint32, uint32),
    DispatchMeshIndirect: ::(Commands, Buffer, uint64, uint32, uint32),

    // Compute
    Dispatch: ::(Commands, uint32, uint32, uint32),
    DispatchIndirect: ::(Commands, Buffer, uint64),

    // Transfer
    CopyBuffer: ::(Commands, Buffer, Buffer, Array<BufferCopyRegion>),
    CopyImage: ::(Commands, Image, Image, Array<ImageCopyRegion>),
    CopyBufferToImage: ::(Commands, Buffer, Image, Array<BufferImageCopyRegion>),
    CopyImageToBuffer: ::(Commands, Image, Buffer, Array<BufferImageCopyRegion>),
    BlitImage: ::(Commands, Image, Image, Array<ImageBlitRegion>, Filter),
    ResolveImage: ::(Commands, Image, Image, ImageSubresource),
    UpdateBuffer: ::(Commands, Buffer, uint64, *byte, uint64),
    FillBuffer: ::(Commands, Buffer, uint64, uint64, uint32),
    ClearColorImage: ::(Commands, Image, ImageSubresource, ClearValue),
    ClearDepthStencilImage: ::(Commands, Image, ImageSubresource, ClearValue),

    // Debug
    BeginMarker: ::(Commands, string),
    EndMarker: ::(Commands),
    InsertMarker: ::(Commands, string),
}
