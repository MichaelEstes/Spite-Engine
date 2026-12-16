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

bool IsPerFrame(flags: ResourceFlags) => flags & ResourceFlags.PerFrame;

bool TimelinesDontOverlap(left: ResourceTimeline, right: ResourceTimeline) =>
    left.lastRead < right.firstWrite || right.lastRead < left.firstWrite;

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

state ResourceRequirements
{
    memoryRequirements: GPUMemoryRequirements,
    handle: uint32
}

state SubAllocation
{
    timeline: ResourceTimeline,
    offset: uint32,
    size: uint32
}

state AllocationBucket
{
    size: uint,
    owner: SubAllocation,
    aliasers: Array<SubAllocation>,
    memoryIndex: uint32
    offsetOfNonSuballocatedMemory: uint32
}

AllocationBucket::delete
{
    delete this.aliasers;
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

    images := SparseSet<Image>();
    buffers := SparseSet<Buffer>();

    frameImages := SparseSet<[FrameCount]Image>();
    frameBuffers := SparseSet<[FrameCount]Buffer>();

    memoryAllocations := HandleSet<GPUAllocHandle>();

    swapchainHandle: ImageHandle,

    currentPass: uint32,
    frame: uint32,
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

RenderGraph::HandleAliasing<ResourceType, ResourceDescType, AllocatedResourceType>(
    resourcesBySize: *Array<ResourceRequirements>, 
    allocatedHandles: *Array<uint32>,
    resources: *SparseSet<ResourceType>, 
    frameResources: *SparseSet<[FrameCount]ResourceType>,
    resourceHandles: *HandleSet<ResourceDesc<ResourceDescType>>,
    resourceTimelines: *SparseSet<ResourceTimeline>,

    allocResource: ::AllocatedResourceType(GPUAllocator, *GPUDevice, ResourceType),
    allocResourceNoBind: ::GPUAllocHandle(GPUAllocator, *GPUDevice, ResourceType),
    bindResource: ::(*GPUDevice, ResourceType, GPUMemory, uint64),
)
{
    while (resourcesBySize.count)
    {
        current := resourcesBySize.Pop();

        currentHandle := current.handle;

        if (allocatedHandles.Has(currentHandle)) continue;

        currentMemReq := current.memoryRequirements;
        currentResourceDesc := resourceHandles.Get(currentHandle);
        currentTimeline := resourceTimelines.Get(currentHandle);

        if (IsPerFrame(currentResourceDesc.flags))
        {
            resourcesByFrame := frameResources.Get(currentHandle)~;
            for (resource in resourcesByFrame)
            {
                allocResource(this.device.allocator, this.device, resource);
            }

            continue;
        }

        resource := resources.Get(currentHandle)~;
        gpuAllocHandle := allocResourceNoBind(this.device.allocator, this.device, resource);
        gpuMemoryRegion  := this.device.allocator.GetAllocationMemory(gpuAllocHandle);

        bindResource(this.device, resource, gpuMemoryRegion.memory, gpuMemoryRegion.offset);

        allocValue := this.memoryAllocations.GetNext();
        allocValue.value~ = gpuAllocHandle; 
        allocIndex := allocValue.handle;

        owner := SubAllocation();
        owner.timeline = currentTimeline~;
        owner.size = currentMemReq.size;
        owner.offset = gpuMemoryRegion.offset;

        bucket := AllocationBucket();
        bucket.memoryIndex = allocIndex;
        bucket.size = currentMemReq.size;
        bucket.owner = owner;
        bucket.offsetOfNonSuballocatedMemory = owner.offset;

        for (aliasCandidate in resourcesBySize)
        {   
            currentOffset := owner.offset;
            candidateHandle := aliasCandidate.handle;
            candidateMemReq := aliasCandidate.memoryRequirements;

            if (allocatedHandles.Has(candidateHandle)) continue;

            if ((currentMemReq.flags & candidateMemReq.flags) != currentMemReq.flags)
                continue;
            
            candidateResourceDesc := resourceHandles.Get(candidateHandle);
            if (IsPerFrame(candidateResourceDesc.flags)) continue;

            candidateTimeline := resourceTimelines.Get(candidateHandle)~;

            if (TimelinesDontOverlap(candidateTimeline, owner.timeline))
            {
                candidateResource := resources.Get(candidateHandle)~;
                alignedOffset := align_up(currentOffset, candidateMemReq.alignment);
                padding := alignedOffset - currentOffset;
                candidateSize := padding + candidateMemReq.size;

                // No suballocations, enough size, alias. Still check size here because of alignment
                if (!bucket.aliasers.count && candidateSize <= bucket.size)
                {
                    toAlias := SubAllocation();
                    toAlias.offset = alignedOffset;
                    toAlias.timeline = candidateTimeline;
                    toAlias.size = candidateMemReq.size;
                    bucket.aliasers.Add(toAlias);

                    bindResource(this.device, candidateResource, gpuMemoryRegion.memory, alignedOffset);
                    allocatedHandles.Add(candidateHandle);
                    
                    bucket.offsetOfNonSuballocatedMemory = alignedOffset + candidateMemReq.size;

                    continue;
                }

                aliased := false;

                for (subAllocationIndex .. bucket.aliasers.count)
                {
                    suballocation := bucket.aliasers[subAllocationIndex];
                    suballocationSize := suballocation.size;
                    alignedOffsetAgainstSuballocation := align_up(suballocation.offset, candidateMemReq.alignment);
                    paddingAgainstSuballocation := alignedOffsetAgainstSuballocation - suballocation.offset;
                    
                    candidateSizeAgainstSuballocation := paddingAgainstSuballocation + candidateMemReq.size;
                    remainingSize := owner.size as int - 
                                    (alignedOffsetAgainstSuballocation as int - owner.offset as int);

                    if (candidateSizeAgainstSuballocation > remainingSize) continue;

                    // Candidate doesn't overlap with suballocation
                    if (TimelinesDontOverlap(candidateTimeline, suballocation.timeline))
                    {
                        canAlias := true;
                        suballocationAggrSize := suballocationSize;
                        
                        // Check every other suballocation that touches needed memory for timeline overlap
                        for (nestedSubAllocationIndex .. bucket.aliasers.count)
                        {
                            if (nestedSubAllocationIndex == subAllocationIndex) continue;

                            nextAllocation := bucket.aliasers[nestedSubAllocationIndex];
                            
                            // Suballocation doesn't overlap with needed memory, right side
                            if (nextAllocation.offset >= alignedOffsetAgainstSuballocation + candidateMemReq.size) continue;
                            // Suballocation doesn't overlap with needed memory, left side
                            if (nextAllocation.offset + nextAllocation.size <= alignedOffsetAgainstSuballocation) continue;

                            suballocationAddedSize := nextAllocation.offset as int + nextAllocation.size as int - 
                                                      (alignedOffsetAgainstSuballocation as int + suballocationAggrSize as int);

                            if (TimelinesDontOverlap(candidateTimeline, nextAllocation.timeline))
                            {
                                if (suballocationAddedSize > 0) suballocationAggrSize += suballocationAddedSize;
                                continue;
                            }
                            else
                            {
                                // Memory in this block is being used by resource with conflicting timeline
                                canAlias = false;
                                break;
                            }
                        }

                        // No timeline overlap for all overlapping suballocations touching the needed memory
                        if (canAlias)
                        {
                            // Maybe check if allocation memory is contiguous with non suballocated start and add that memory to suballocationAggrSize

                            // Can fit in suballocation memory, alias
                            if (candidateSizeAgainstSuballocation <= suballocationAggrSize)
                            {
                                toAlias := SubAllocation();
                                toAlias.offset = alignedOffsetAgainstSuballocation;
                                toAlias.timeline = candidateTimeline;
                                toAlias.size = candidateMemReq.size;
                                bucket.aliasers.Add(toAlias);

                                bindResource(this.device, candidateResource, gpuMemoryRegion.memory, alignedOffsetAgainstSuballocation);
                                allocatedHandles.Add(candidateHandle);

                                bucket.offsetOfNonSuballocatedMemory = Math.Max(
                                    bucket.offsetOfNonSuballocatedMemory,
                                    alignedOffsetAgainstSuballocation + candidateMemReq.size
                                );

                                aliased = true;
                                break;
                            }
                        }
                    }
                }

                // Check if memory can fit in a new suballocation
                if (!aliased)
                {
                    nonSuballocatedStart := align_up(bucket.offsetOfNonSuballocatedMemory, candidateMemReq.alignment);
                    nonSuballocatedRemaining := owner.size as int - (nonSuballocatedStart as int - owner.offset as int);

                    if (candidateMemReq.size <= nonSuballocatedRemaining)
                    {
                        toAlias := SubAllocation();
                        toAlias.offset = nonSuballocatedStart;
                        toAlias.timeline = candidateTimeline;
                        toAlias.size = candidateMemReq.size;
                        bucket.aliasers.Add(toAlias);

                        bindResource(this.device, candidateResource, gpuMemoryRegion.memory, nonSuballocatedStart);
                        allocatedHandles.Add(candidateHandle);

                        bucket.offsetOfNonSuballocatedMemory = nonSuballocatedStart + candidateMemReq.size;
                    }
                }
            }
        }
    }
}

RenderGraph::Compile()
{
    log "Compiling Rendergraph";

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

    for (orderedIndex .. this.passOrder.count)
    {
        passIndex := this.passOrder[orderedIndex];
        for (imageResource in this.passToImageMatrix[passIndex])
        {
            handle := imageResource.key;
            usage := imageResource.value~;
            if (!this.imageTimelines.Has(handle))
            {
                this.imageTimelines.Insert(handle, ResourceTimeline());
            }

            timeline := this.imageTimelines.Get(handle);
            if (IsRead(usage) && orderedIndex > timeline.lastRead)
            {
                timeline.lastRead = orderedIndex;
            }

            if (IsWrite(usage) && orderedIndex < timeline.firstWrite)
            {
                timeline.firstWrite = orderedIndex;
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
            if (IsRead(usage) && orderedIndex > timeline.lastRead)
            {
                timeline.lastRead = orderedIndex;
            }

            if (IsWrite(usage) && orderedIndex < timeline.firstWrite)
            {
                timeline.firstWrite = orderedIndex;
            }
        }
    }

    resourceReqComp := ::int(left: ResourceRequirements, right: ResourceRequirements)
    {
        return left.memoryRequirements.size as int - right.memoryRequirements.size as int;
    };

    imagesBySize := Array<ResourceRequirements>();
    for (imageHandle in this.imageResourceHandles)
    {
        handle := imageHandle.handle;
        descValue := imageHandle.value;
        desc := descValue.desc;
        storageFlags := descValue.storageFlags;
        flags := descValue.flags;

        if (IsExternal(storageFlags)) continue;

        memoryRequirements := GPUMemoryRequirements();

        if (IsPerFrame(flags))
        {
            images := [FrameCount]Image;
            for (i .. FrameCount)
            {
                images[i] = this.device.CreateImage(this.device, desc);
            }
            this.frameImages.Insert(handle, images);
            memoryRequirements = this.device.GetImageMemoryRequirements(this.device, images[0]);
        }
        else
        {
            image := this.device.CreateImage(this.device, desc);
            this.images.Insert(handle, image);
            memoryRequirements = this.device.GetImageMemoryRequirements(this.device, image);
        }

        imagesBySize.SortedInsert(
            ResourceRequirements:{memoryRequirements, handle}, 
            resourceReqComp
        );
    }

    buffersBySize := Array<ResourceRequirements>();
    for (bufferHandle in this.bufferResourceHandles)
    {
        handle := bufferHandle.handle;
        descValue := bufferHandle.value;
        desc := descValue.desc;
        storageFlags := descValue.storageFlags;
        flags := descValue.flags;

        if (IsExternal(storageFlags)) continue;

        memoryRequirements := GPUMemoryRequirements();

        if (IsPerFrame(flags))
        {
            buffers := [FrameCount]Buffer;
            for (i .. FrameCount)
            {
                buffers[i] = this.device.CreateBuffer(this.device, desc);
            }
            this.frameBuffers.Insert(handle, buffers);
            memoryRequirements = this.device.GetBufferMemoryRequirements(this.device, buffers[0]);
        }
        else
        {
            buffer := this.device.CreateBuffer(this.device, desc);
            this.buffers.Insert(handle, buffer);
            memoryRequirements = this.device.GetBufferMemoryRequirements(this.device, buffer);
        }

        buffersBySize.SortedInsert(
            ResourceRequirements:{memoryRequirements, handle}, 
            resourceReqComp
        );
    }

    allocatedHandles := Array<uint32>();

    defer 
    {
        delete imagesBySize;
        delete buffersBySize;
        delete allocatedHandles;
    }

    this.HandleAliasing<Image, ImageDesc, AllocatedImage>(
        imagesBySize@,
        allocatedHandles@,
        this.images@,
        this.frameImages@,
        this.imageResourceHandles@,
        this.imageTimelines@,
        this.device.allocator.AllocImage,
        this.device.allocator.AllocImageNoBind,
        this.device.BindImageMemory
    );

    allocatedHandles.Clear();

    this.HandleAliasing<Buffer, BufferDesc, AllocatedBuffer>(
        buffersBySize@,
        allocatedHandles@,
        this.buffers@,
        this.frameBuffers@,
        this.bufferResourceHandles@,
        this.bufferTimelines@,
        this.device.allocator.AllocBuffer,
        this.device.allocator.AllocBufferNoBind,
        this.device.BindBufferMemory
    );
}

ref Array<QueueType> RenderGraph::Execute(scene: Scene, rendererEntity: Entity, frame: uint32, swapchainImage: Image)
{
    this.frame = frame;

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
    imageResource := this.imageResourceHandles.Get(handle.handle);
    if (IsPerFrame(imageResource.flags))
    {
        return this.frameImages.Get(handle.handle)~[this.frame];
    }
    else if (IsExternal(imageResource.storageFlags))
    {
        return this.externalImages.Get(handle.handle)~;
    }

    return this.images.Get(handle.handle)~;
}

Buffer RenderGraph::UseBuffer(handle: BufferHandle)
{
    bufferResource := this.bufferResourceHandles.Get(handle.handle);
    if (IsPerFrame(bufferResource.flags))
    {
        return this.frameBuffers.Get(handle.handle)~[this.frame];
    }
    else if (IsExternal(bufferResource.storageFlags))
    {
        return this.externalBuffers.Get(handle.handle)~;
    }

    return this.buffers.Get(handle.handle)~;
}