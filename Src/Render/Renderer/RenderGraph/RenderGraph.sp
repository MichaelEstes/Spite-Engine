package Renderer

import ECS
import RHI
import Array
import Queue
import HandleSet
import TypeMap
import MurmurHash
import SparseSet

enum UsageFlags: ubyte 
{
    None = 0,
    Read = 1 << 0,
    Write = 1 << 1
}

enum ResourceFlags: uint16
{
    None = 0,
    PerFrame = 1 << 0
}

enum ResourceStorageFlags: uint16
{
    None = 0,
    External = 1 << 0
}

uint HashImageDesc(key: ImageDesc) => MHash<ImageDesc>(key);
uint HashBufferDesc(key: BufferDesc) => MHash<BufferDesc>(key);

bool IsRead(usage: UsageFlags) => usage & UsageFlags.Read;
bool IsWrite(usage: UsageFlags) => usage & UsageFlags.Write;

bool IsExternal(flags: ResourceStorageFlags) => flags & ResourceStorageFlags.External;

int HandleCompare<HandleType>(left: HandleType, right: HandleType)
{
    return left.handle as int - right.handle as int;
}

state ImageHandle
{
    handle: uint32,
}

state BufferHandle
{
    handle: uint32,
}

state ResourceTimeline
{
    firstWrite: uint32 = uint32(-1),
    lastRead: uint32 = uint32(0)
}

state ResourceDesc<Desc>
{
    desc: Desc,
    storageFlags: ResourceStorageFlags,
    flags: ResourceFlags
}


state RenderGraph
{
    device: *GPUDevice,
    commands: *[FrameCount]CommandGroup,
    passes: *Array<RenderPass>,

    activePasses: Array<bool>,
    passOrder: Array<uint32>,
    passQueue: Queue<uint32>,
    passEdges: Array<uint32>,

    beganCommands: Array<QueueType>,

    passData := TypeMap(),

    imageResourceHandles := HandleSet<ResourceDesc<ImageDesc>>(),
    bufferResourceHandles := HandleSet<ResourceDesc<BufferDesc>>(),

    passToImageMatrix: Array<SparseSet<UsageFlags>>,
    passToBufferMatrix: Array<SparseSet<UsageFlags>>,

    imageToPassMatrix := SparseSet<SparseSet<UsageFlags>>(),
    bufferToPassMatrix := SparseSet<SparseSet<UsageFlags>>(),

    imageTimelines := SparseSet<ResourceTimeline>(),
    bufferTimelines := SparseSet<ResourceTimeline>(),

    externalImages := SparseSet<Image>();
    externalBuffers := SparseSet<Buffer>();

    swapchainHandle: ImageHandle,

    currentPass: uint32,
}

RenderGraph::(device: *GPUDevice, passes: *Array<RenderPass>)
{
    this.device = device;
    this.passes = passes;
}

RenderGraph::AddPass(pass: RenderPass)
{
    this.passes.Add(pass);
}

RenderGraph::RemovePass(pass: RenderPass)
{
    this.passes.Remove(pass);
}

RenderGraph::SetPassData<Type>(value: Type)
{
    this.passData.Insert<Type>(value);
}

*Type RenderGraph::GetPassData<Type>()
{
    if (this.passData.Has<Type>())
    {
        return this.passData.Get<Type>();
    }

    return null;
}

RenderGraph::Setup(scene: Scene, rendererEntity: Entity, commands: *[FrameCount]CommandGroup
                   swapchainImageDesc: ImageDesc)
{
    this.commands = commands;

    this.activePasses.Clear();
    this.imageResourceHandles.Clear();
    this.bufferResourceHandles.Clear();
    this.imageTimelines.Clear();
    this.bufferTimelines.Clear();

    this.swapchainHandle = this.RegisterExternalImage(Image(), swapchainImageDesc);

    passCount := this.passes.count;

    if (this.passToImageMatrix.count < passCount)
    {
        for (i := this.passToImageMatrix.count .. passCount)
        {
            this.passToImageMatrix.Add(SparseSet<UsageFlags>());
        }
    }

    if (this.passToBufferMatrix.count < passCount)
    {
        for (i := this.passToBufferMatrix.count .. passCount)
        {
            this.passToBufferMatrix.Add(SparseSet<UsageFlags>());
        }
    }

    for (imageToPass in this.imageToPassMatrix)
    {
        imageToPass.value.Clear();
    }

    for (bufferToPass in this.bufferToPassMatrix)
    {
        bufferToPass.value.Clear();
    }

    for (i .. passCount)
    {
        this.currentPass = i;
        passImages := this.passToImageMatrix[i];
        passBuffers := this.passToBufferMatrix[i];
        passImages.Clear();
        passBuffers.Clear();

        pass := this.passes~[i];
        isActive := pass.Setup(pass, scene, rendererEntity, this);
        this.activePasses.Add(isActive);
    }

    this.Compile();
}

RenderGraph::SetUsageFlag(
    key: uint32, flag: UsageFlags, 
    passToResourceMatrix: *Array<SparseSet<UsageFlags>>,
    resourceToPassMatrix: *SparseSet<SparseSet<UsageFlags>>
)
{
    if (!resourceToPassMatrix.Has(key))
    {
        resourceToPassMatrix.Insert(key, SparseSet<UsageFlags>());
    }

    passSet := passToResourceMatrix~[this.currentPass];
    resourceSet := resourceToPassMatrix.Get(key);


    if (!passSet.Has(key))
    {
        passSet.Insert(key, UsageFlags.None);
    }

    passSet.Get(key)~ |= flag;

    if (!resourceSet.Has(this.currentPass))
    {
        resourceSet.Insert(this.currentPass, UsageFlags.None)
    }

    resourceSet.Get(this.currentPass)~ |= flag;
}

ImageHandle RenderGraph::RegisterExternalImage(image: Image, imageDesc: ImageDesc)
{
    handle := this.imageResourceHandles.Emplace(
        ResourceDesc<ImageDesc>:{imageDesc, ResourceStorageFlags.External, ResourceFlags.None}
    );
    this.externalImages.Insert(handle, image);
    return ImageHandle:{handle};
}

ImageHandle RenderGraph::RegisterImage(imageDesc: ImageDesc, flags: ResourceFlags = ResourceFlags.None)
{
    handle := this.imageResourceHandles.Emplace(
        ResourceDesc<ImageDesc>:{imageDesc, ResourceStorageFlags.None, flags}
    );
    return ImageHandle:{handle};
}

RenderGraph::ReadImage(handle: ImageHandle)
{
    this.SetUsageFlag(
        handle.handle, UsageFlags.Read, 
        this.passToImageMatrix@, this.imageToPassMatrix@
    );
}

RenderGraph::WriteImage(handle: ImageHandle)
{
    this.SetUsageFlag(
        handle.handle, UsageFlags.Write, 
        this.passToImageMatrix@, this.imageToPassMatrix@
    );
}

BufferHandle RenderGraph::RegisterExternalBuffer(buffer: Buffer, bufferDesc: BufferDesc)
{
    handle := this.bufferResourceHandles.Emplace(
        ResourceDesc<BufferDesc>:{bufferDesc, ResourceStorageFlags.External, ResourceFlags.None}
    );
    this.externalBuffers.Insert(handle, buffer);
    return BufferHandle:{handle};
}

BufferHandle RenderGraph::RegisterBuffer(bufferDesc: BufferDesc, flags: ResourceFlags = ResourceFlags.None)
{
    handle := this.bufferResourceHandles.Emplace(
        ResourceDesc<BufferDesc>:{bufferDesc, ResourceStorageFlags.None, flags}
    );
    return BufferHandle:{handle};
}

RenderGraph::ReadBuffer(handle: BufferHandle)
{
    this.SetUsageFlag(
        handle.handle, UsageFlags.Read, 
        this.passToBufferMatrix@, this.bufferToPassMatrix@
    );
}

RenderGraph::WriteBuffer(handle: BufferHandle)
{
    this.SetUsageFlag(
        handle.handle, UsageFlags.Write, 
        this.passToBufferMatrix@, this.bufferToPassMatrix@
    );
}

RenderGraph::Compile()
{
    this.passOrder.Clear();
    this.passQueue.Clear();

    this.passEdges.Clear();
    this.passEdges.ExpandTo(this.activePasses.count);
    for (i .. this.activePasses.count)
    {
        this.passEdges.Add(0);
    }

    for (passIndex .. this.activePasses.count)
    {
        if (!this.activePasses[passIndex]) continue;

        hasRead := false;
        for (imageResource in this.passToImageMatrix[passIndex])
        {
            usage := imageResource.value~;
            if (IsRead(usage))
            {
                hasRead = true;
                this.passEdges[passIndex] += 1;
            }
        }

        for (bufferResource in this.passToBufferMatrix[passIndex])
        {
            usage := bufferResource.value~;
            if (IsRead(usage))
            {
                hasRead = true;
                this.passEdges[passIndex] += 1;
            }
        }

        if (!hasRead) this.passQueue.Enqueue(passIndex);
    }

    while (this.passQueue.count)
    {
        passIndex := this.passQueue.Dequeue();
        this.passOrder.Add(passIndex);

        for (imageResource in this.passToImageMatrix[passIndex])
        {
            handle := imageResource.key;
            for (pass in this.imageToPassMatrix.Get(handle))
            {
                usage := pass.value~;
                if (!IsRead(usage)) continue;

                edgePassIndex := pass.key;
                if (!this.activePasses[edgePassIndex]) continue;

                this.passEdges[edgePassIndex] -= 1;

                if (this.passEdges[edgePassIndex] == 0)
                {
                    this.passQueue.Enqueue(edgePassIndex);
                }
            }
        }

        for (bufferResource in this.passToBufferMatrix[passIndex])
        {
            handle := bufferResource.key;
            for (pass in this.bufferToPassMatrix.Get(handle))
            {
                usage := pass.value~;
                if (!IsRead(usage)) continue;

                edgePassIndex := pass.key;
                if (!this.activePasses[edgePassIndex]) continue;

                this.passEdges[edgePassIndex] -= 1;

                if (this.passEdges[edgePassIndex] == 0)
                {
                    this.passQueue.Enqueue(edgePassIndex);
                }
            }
        }
    }

    for (passIndex in this.passOrder)
    {
        for (imageResource in this.passToImageMatrix[passIndex])
        {
            handle := imageResource.key;
            usage := imageResource.value~;
            if (!this.imageTimelines.Has(handle))
            {
                this.imageTimelines.Insert(handle, ResourceTimeline());
            }

            timeline := this.imageTimelines.Get(handle);
            if (IsRead(usage) && passIndex > timeline.lastRead)
            {
                timeline.lastRead = passIndex;
            }

            if (IsWrite(usage) && passIndex < timeline.firstWrite)
            {
                timeline.firstWrite = passIndex;
            }
        }

        for (bufferResource in this.passToBufferMatrix[passIndex])
        {
            handle := bufferResource.key;
            usage := bufferResource.value~;
            if (!this.bufferTimelines.Has(handle))
            {
                this.bufferTimelines.Insert(handle, ResourceTimeline());
            }

            timeline := this.bufferTimelines.Get(handle);
            if (IsRead(usage) && passIndex > timeline.lastRead)
            {
                timeline.lastRead = passIndex;
            }

            if (IsWrite(usage) && passIndex < timeline.firstWrite)
            {
                timeline.firstWrite = passIndex;
            }
        }
    }
}

ref Array<QueueType> RenderGraph::Execute(scene: Scene, rendererEntity: Entity, frame: uint32, swapchainImage: Image)
{
    this.beganCommands.Clear();
    graphicsCommands := this.commands~[frame].GetCommands(QueueType.Graphics);

    this.externalImages.Insert(this.swapchainHandle.handle, swapchainImage);

    graphicsCommands.Begin(graphicsCommands);
    this.beganCommands.Add(QueueType.Graphics);
    for (passIndex in this.passOrder)
    {
        this.currentPass = passIndex;
        pass := this.passes~[passIndex];
        pass.Execute(pass, scene, rendererEntity, this);
    }

    return this.beganCommands;
}

Image RenderGraph::UseImage(handle: ImageHandle)
{
    return Image();
}

Buffer RenderGraph::UseBuffer(handle: ImageHandle)
{
    return Buffer();
}