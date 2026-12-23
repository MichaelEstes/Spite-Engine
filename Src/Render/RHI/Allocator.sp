package RHI

import Array
import HandleSet
import SpinLock
import Atomic

enum GPUAllocationKind: ubyte
{
    Buffer,
    Image
}

DefaultGPUBlockSize: uint64 = 256 * 1024 * 1024;
MaxGPUBlocks := 64;
InvalidGPUIndex := uint32(-1);

GPUTLSFFirstLevelCount := #sizeof uint64 * 8;
GPUTLSFSecondLevelLog2 := 4;
GPUTLSFSecondLevelCount := 1 << GPUTLSFSecondLevelLog2;

MaxBitIndex: uint32 = (#sizeof uint * 8) - 1;

uint32 GPUHighestSetBit(value: uint) => MaxBitIndex - clz(value);
uint32 GPULowestSetBit(value: uint) => GPUHighestSetBit(value & (uint(0) - value));

GPUTLSFIndex GPUTLSFMapSize(size: uint64)
{
    index := GPUTLSFIndex();
    if (size < GPUTLSFSecondLevelCount)
    {
        index.secondLevel = size as uint32;
        return index;
    }

    highBit := GPUHighestSetBit(size);
    index.firstLevel = highBit - GPUTLSFSecondLevelLog2 + 1;
    index.secondLevel = ((size >> (highBit - GPUTLSFSecondLevelLog2)) ^ GPUTLSFSecondLevelCount) as uint32;
    return index;
}

uint64 GPUTLSFRoundUpSize(size: uint64)
{
    if (size < GPUTLSFSecondLevelCount) return size;
    return size + (uint64(1) << (GPUHighestSetBit(size) - GPUTLSFSecondLevelLog2)) - 1;
}

uint32 GPUTLSFBucket(index: GPUTLSFIndex) => index.firstLevel * GPUTLSFSecondLevelCount + index.secondLevel;

state GPUAllocHandle
{
    handle: uint32
}

state AllocatedBuffer
{
    buffer: Buffer,
    handle: GPUAllocHandle
}

state AllocatedImage
{
    image: Image,
    handle: GPUAllocHandle
}

state GPUAllocation
{
    data: ?{
        buffer: Buffer,
        image: Image
    },
    size: uint64,
    offset: uint64,
    blockIndex: uint16,
    nodeIndex: uint32 = InvalidGPUIndex,
    kind: GPUAllocationKind
}

state GPUMemoryRegion
{
    memory: GPUMemory,
    offset: uint64,
    size: uint64
}

state GPUTLSFNode
{
    offset: uint64,
    size: uint64,

    prevPhysical: uint32 = InvalidGPUIndex,
    nextPhysical: uint32 = InvalidGPUIndex,
    prevFree: uint32 = InvalidGPUIndex,
    nextFree: uint32 = InvalidGPUIndex,

    free: bool
}

state GPUTLSFIndex
{
    firstLevel: uint32,
    secondLevel: uint32
}

state GPUBlock
{
    memory: GPUMemory,
    mappedPtr: *byte,
    size: uint64,
    usedSize: uint64,
    memoryFlags: GPUMemoryFlags,
    requirementFlags: uint32,
    kind: GPUAllocationKind,
    index: uint16,

    nodes: Array<GPUTLSFNode>,
    unusedNodes: Array<uint32>,
    firstLevelBitmap: uint64,
    secondLevelBitmaps: [GPUTLSFFirstLevelCount]uint16,
    freeHeads: [GPUTLSFFirstLevelCount * GPUTLSFSecondLevelCount]uint32,

    lock: SpinLock
}

uint32 GPUBlock::AddNode(offset: uint64, size: uint64)
{
    node := GPUTLSFNode();
    node.offset = offset;
    node.size = size;

    if (this.unusedNodes.count)
    {
        nodeIndex := this.unusedNodes.Last()~;
        this.unusedNodes.count -= 1;
        this.nodes[nodeIndex] = node;
        return nodeIndex;
    }

    return this.nodes.Add(node);
}

GPUBlock::RemoveNode(nodeIndex: uint32)
{
    this.unusedNodes.Add(nodeIndex);
}

uint32 GPUBlock::SplitNode(nodeIndex: uint32, size: uint64)
{
    offset := this.nodes[nodeIndex].offset;
    remaining := this.nodes[nodeIndex].size - size;
    splitIndex := this.AddNode(offset + size, remaining);

    node := this.nodes[nodeIndex]@;
    split := this.nodes[splitIndex]@;
    split.prevPhysical = nodeIndex;
    split.nextPhysical = node.nextPhysical;
    if (node.nextPhysical != InvalidGPUIndex) this.nodes[node.nextPhysical].prevPhysical = splitIndex;

    node.nextPhysical = splitIndex;
    node.size = size;
    return splitIndex;
}

GPUBlock::MergeNext(nodeIndex: uint32)
{
    node := this.nodes[nodeIndex]@;
    nextIndex := node.nextPhysical;
    next := this.nodes[nextIndex]@;

    node.size += next.size;
    node.nextPhysical = next.nextPhysical;
    if (next.nextPhysical != InvalidGPUIndex) this.nodes[next.nextPhysical].prevPhysical = nodeIndex;

    this.RemoveNode(nextIndex);
}

GPUBlock::InsertFree(nodeIndex: uint32)
{
    node := this.nodes[nodeIndex]@;
    node.free = true;

    index := GPUTLSFMapSize(node.size);
    bucket := GPUTLSFBucket(index);

    node.prevFree = InvalidGPUIndex;
    node.nextFree = this.freeHeads[bucket];
    if (node.nextFree != InvalidGPUIndex) this.nodes[node.nextFree].prevFree = nodeIndex;
    this.freeHeads[bucket] = nodeIndex;

    this.firstLevelBitmap = this.firstLevelBitmap | (uint64(1) << index.firstLevel);
    secondLevelBit := (1 << index.secondLevel) as uint16;
    this.secondLevelBitmaps[index.firstLevel] = this.secondLevelBitmaps[index.firstLevel] | secondLevelBit;
}

GPUBlock::RemoveFree(nodeIndex: uint32)
{
    node := this.nodes[nodeIndex]@;
    node.free = false;

    if (node.prevFree != InvalidGPUIndex) this.nodes[node.prevFree].nextFree = node.nextFree;
    if (node.nextFree != InvalidGPUIndex) this.nodes[node.nextFree].prevFree = node.prevFree;

    index := GPUTLSFMapSize(node.size);
    bucket := GPUTLSFBucket(index);
    if (this.freeHeads[bucket] != nodeIndex) return;

    this.freeHeads[bucket] = node.nextFree;
    if (node.nextFree != InvalidGPUIndex) return;

    secondLevelBit := (1 << index.secondLevel) as uint16;
    this.secondLevelBitmaps[index.firstLevel] = this.secondLevelBitmaps[index.firstLevel] ^ secondLevelBit;
    if (!this.secondLevelBitmaps[index.firstLevel])
    {
        this.firstLevelBitmap = this.firstLevelBitmap ^ (uint64(1) << index.firstLevel);
    }
}

uint32 GPUBlock::FindFree(size: uint64)
{
    index := GPUTLSFMapSize(GPUTLSFRoundUpSize(size));
    if (index.firstLevel >= GPUTLSFFirstLevelCount) return InvalidGPUIndex;

    secondLevelMap := (this.secondLevelBitmaps[index.firstLevel] as uint) & (uint(-1) << index.secondLevel);
    if (!secondLevelMap)
    {
        if (index.firstLevel + 1 >= GPUTLSFFirstLevelCount) return InvalidGPUIndex;

        firstLevelMap := this.firstLevelBitmap & (uint64(-1) << (index.firstLevel + 1));
        if (!firstLevelMap) return InvalidGPUIndex;

        index.firstLevel = GPULowestSetBit(firstLevelMap);
        secondLevelMap = this.secondLevelBitmaps[index.firstLevel] as uint;
    }

    index.secondLevel = GPULowestSetBit(secondLevelMap);
    return this.freeHeads[GPUTLSFBucket(index)];
}

uint32 GPUBlock::Alloc(size: uint64, alignment: uint64)
{
    nodeIndex := this.FindFree(size + alignment - 1);
    if (nodeIndex == InvalidGPUIndex) return InvalidGPUIndex;
    this.RemoveFree(nodeIndex);

    offset := this.nodes[nodeIndex].offset;
    padding := align_up(offset, alignment) - offset;
    if (padding)
    {
        alignedIndex := this.SplitNode(nodeIndex, padding);
        this.InsertFree(nodeIndex);
        nodeIndex = alignedIndex;
    }

    if (this.nodes[nodeIndex].size > size)
    {
        this.InsertFree(this.SplitNode(nodeIndex, size));
    }

    this.usedSize += size;
    return nodeIndex;
}

GPUBlock::Free(nodeIndex: uint32)
{
    this.usedSize -= this.nodes[nodeIndex].size;

    prevIndex := this.nodes[nodeIndex].prevPhysical;
    if (prevIndex != InvalidGPUIndex && this.nodes[prevIndex].free)
    {
        this.RemoveFree(prevIndex);
        this.MergeNext(prevIndex);
        nodeIndex = prevIndex;
    }

    nextIndex := this.nodes[nodeIndex].nextPhysical;
    if (nextIndex != InvalidGPUIndex && this.nodes[nextIndex].free)
    {
        this.RemoveFree(nextIndex);
        this.MergeNext(nodeIndex);
    }

    this.InsertFree(nodeIndex);
}

GPUBlock::Init(memory: GPUMemory, size: uint64)
{
    this.memory = memory;
    this.size = size;
    this.usedSize = 0;
    this.lock = SpinLock();

    this.firstLevelBitmap = 0;
    for (i .. GPUTLSFFirstLevelCount) this.secondLevelBitmaps[i] = 0;
    for (i .. GPUTLSFFirstLevelCount * GPUTLSFSecondLevelCount) this.freeHeads[i] = InvalidGPUIndex;

    this.InsertFree(this.AddNode(0, size));
}

state GPUAllocator
{
    blocks: [MaxGPUBlocks]GPUBlock,
    blockCount: Atomic<uint32>,
    allocationHandles := HandleSet<GPUAllocation>(),

    blocksLock: SpinLock,
    handlesLock: SpinLock
}

*GPUAllocation GPUAllocator::GetAllocation(allocHandle: GPUAllocHandle)
{
    return this.allocationHandles.Get(allocHandle.handle);
}

*GPUBlock GPUAllocator::GetAllocationBlock(allocHandle: GPUAllocHandle)
{
    block: *GPUBlock = null;

    this.handlesLock.Lock();
    alloc := this.GetAllocation(allocHandle);
    if (alloc) block = this.blocks[alloc.blockIndex]@;
    this.handlesLock.Unlock();

    return block;
}

*byte GPUAllocator::GetAllocationMappedPtr(allocHandle: GPUAllocHandle)
{
    ptr: *byte = null;

    this.handlesLock.Lock();
    alloc := this.GetAllocation(allocHandle);
    if (alloc)
    {
        block := this.blocks[alloc.blockIndex]@;
        if (block.mappedPtr) ptr = block.mappedPtr + alloc.offset;
    }
    this.handlesLock.Unlock();

    return ptr;
}

GPUMemoryRegion GPUAllocator::GetAllocationMemory(allocHandle: GPUAllocHandle)
{
    region := GPUMemoryRegion();

    this.handlesLock.Lock();
    alloc := this.GetAllocation(allocHandle);
    if (alloc)
    {
        region.memory = this.blocks[alloc.blockIndex].memory;
        region.offset = alloc.offset;
        region.size = alloc.size;
    }
    this.handlesLock.Unlock();

    return region;
}

bool GPUAllocator::FindBlock(requirements: GPUMemoryRequirements, memoryFlags: GPUMemoryFlags, alloc: *GPUAllocation)
{
    count := this.blockCount.Load(MemoryOrder.Acquire);
    for (i .. count)
    {
        block := this.blocks[i]@;
        if (block.kind == alloc.kind && block.requirementFlags == requirements.flags &&
            (block.memoryFlags & memoryFlags) == memoryFlags)
        {
            block.lock.Lock();
            nodeIndex := block.Alloc(requirements.size, requirements.alignment);
            if (nodeIndex != InvalidGPUIndex) alloc.offset = block.nodes[nodeIndex].offset;
            block.lock.Unlock();

            if (nodeIndex != InvalidGPUIndex)
            {
                alloc.blockIndex = i as uint16;
                alloc.nodeIndex = nodeIndex;
                alloc.size = requirements.size;

                return true;
            }
        }
    }

    return false;
}

uint32 GPUAllocator::CreateBlock(device: *GPUDevice, requirements: GPUMemoryRequirements,
                                 memoryFlags: GPUMemoryFlags, kind: GPUAllocationKind)
{
    size := DefaultGPUBlockSize;
    while (size < requirements.size) size *= 2;

    memoryDesc := GPUMemoryDesc();
    memoryDesc.size = size;
    memoryDesc.flags = memoryFlags;
    memoryDesc.requirements = requirements;

    this.blocksLock.Lock();
    index := this.blockCount.Load(MemoryOrder.Relaxed);
    assert index < MaxGPUBlocks, "GPUAllocator ran out of blocks";

    block := this.blocks[index]@;
    block.Init(device.AllocateMemory(device, memoryDesc), size);
    block.memoryFlags = memoryFlags;
    block.requirementFlags = requirements.flags;
    block.kind = kind;
    block.index = index as uint16;
    if (memoryFlags & GPUMemoryFlags.Mapped) block.mappedPtr = device.MapMemory(device, block.memory);

    this.blockCount.Store(index + 1, MemoryOrder.Release);
    this.blocksLock.Unlock();
    return index;
}

GPUAllocator::Suballocate(device: *GPUDevice, requirements: GPUMemoryRequirements,
                          memoryFlags: GPUMemoryFlags, alloc: *GPUAllocation)
{
    if (this.FindBlock(requirements, memoryFlags, alloc)) return;

    blockIndex := this.CreateBlock(device, requirements, memoryFlags, alloc.kind);
    block := this.blocks[blockIndex]@;

    block.lock.Lock();
    alloc.nodeIndex = block.Alloc(requirements.size, requirements.alignment);
    alloc.offset = block.nodes[alloc.nodeIndex].offset;
    block.lock.Unlock();

    alloc.blockIndex = blockIndex as uint16;
    alloc.size = requirements.size;
}

GPUAllocHandle GPUAllocator::AddAllocation(alloc: GPUAllocation)
{
    this.handlesLock.Lock();
    handle := this.allocationHandles.Emplace(alloc);
    this.handlesLock.Unlock();

    return handle as GPUAllocHandle;
}

AllocatedBuffer GPUAllocator::AllocBuffer(device: *GPUDevice, buffer: Buffer)
{
    requirements := device.GetBufferMemoryRequirements(device, buffer);

    alloc := GPUAllocation();
    alloc.data.buffer = buffer;
    alloc.kind = GPUAllocationKind.Buffer;
    this.Suballocate(device, requirements, buffer.desc.memory, alloc@);

    device.BindBufferMemory(device, buffer, this.blocks[alloc.blockIndex].memory, alloc.offset);
    return AllocatedBuffer:{buffer, this.AddAllocation(alloc)};
}

AllocatedImage GPUAllocator::AllocImage(device: *GPUDevice, image: Image)
{
    requirements := device.GetImageMemoryRequirements(device, image);

    alloc := GPUAllocation();
    alloc.data.image = image;
    alloc.kind = GPUAllocationKind.Image;
    this.Suballocate(device, requirements, GPUMemoryFlags.GPU, alloc@);

    device.BindImageMemory(device, image, this.blocks[alloc.blockIndex].memory, alloc.offset);
    return AllocatedImage:{image, this.AddAllocation(alloc)};
}

GPUAllocHandle GPUAllocator::AllocBufferNoBind(device: *GPUDevice, buffer: Buffer)
{
    requirements := device.GetBufferMemoryRequirements(device, buffer);

    alloc := GPUAllocation();
    alloc.data.buffer = buffer;
    alloc.kind = GPUAllocationKind.Buffer;
    this.Suballocate(device, requirements, buffer.desc.memory, alloc@);

    return this.AddAllocation(alloc);
}

GPUAllocHandle GPUAllocator::AllocImageNoBind(device: *GPUDevice, image: Image)
{
    requirements := device.GetImageMemoryRequirements(device, image);

    alloc := GPUAllocation();
    alloc.data.image = image;
    alloc.kind = GPUAllocationKind.Image;
    this.Suballocate(device, requirements, GPUMemoryFlags.GPU, alloc@);

    return this.AddAllocation(alloc);
}

GPUAllocator::Free(allocHandle: GPUAllocHandle)
{
    this.handlesLock.Lock();
    alloc := this.GetAllocation(allocHandle);
    if (!alloc)
    {
        this.handlesLock.Unlock();
        return;
    }

    blockIndex := alloc.blockIndex;
    nodeIndex := alloc.nodeIndex;
    this.allocationHandles.Remove(allocHandle.handle);
    this.handlesLock.Unlock();

    block := this.blocks[blockIndex]@;
    block.lock.Lock();
    block.Free(nodeIndex);
    block.lock.Unlock();
}

GPUAllocator::FreeAlloc(device: *GPUDevice, allocHandle: GPUAllocHandle)
{
    this.handlesLock.Lock();
    alloc := this.GetAllocation(allocHandle);
    if (alloc)
    {
        switch (alloc.kind)
        {
            case (GPUAllocationKind.Buffer) device.DestroyBuffer(device, alloc.data.buffer);
            case (GPUAllocationKind.Image) device.DestroyImage(device, alloc.data.image);
        }
    }
    this.handlesLock.Unlock();

    this.Free(allocHandle);
}
