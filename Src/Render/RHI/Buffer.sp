package RHI

enum BufferUsageFlags: uint32
{
    Uniform = 16,
    Storage = 32,
    Index = 64,
    Vertex = 128,
    Indirect = 256
}

state BufferDesc
{
	size: uint64,
	usage: BufferUsageFlags,
	memory: GPUMemoryFlags
}

BufferDesc::(size: uint64, usage: BufferUsageFlags, memory: GPUMemoryFlags)
{
    this.size = size;
    this.usage = usage;
    this.memory = memory;
}

state Buffer
{
    handle: *any,
    desc: BufferDesc
}
