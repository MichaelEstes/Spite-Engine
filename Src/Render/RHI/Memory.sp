package RHI

enum GPUMemoryFlags: uint32
{
	GPU      = 1 << 0,
	Shared   = 1 << 1,
	Coherent = 1 << 2,
	Cached   = 1 << 3,
	GPULazy  = 1 << 4,
	Mapped   = 1 << 5,
}

state GPUAddress
{
    ptr: uint64
}

state GPUMemory
{
	handle: *any
}

state GPUMemoryRequirements
{
    size: uint64,
    alignment: uint64,
    flags: uint32
}

state GPUMemoryDesc
{
    size: uint64,
    flags: GPUMemoryFlags,
    requirements: GPUMemoryRequirements
}

state GPUMemoryBudget
{
    deviceBudget: uint64,
    deviceUsage: uint64,
    hostBudget: uint64,
    hostUsage: uint64
}
