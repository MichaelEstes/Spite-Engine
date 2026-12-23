package Renderer

import RHI
import Math
import Array

UpdateBuffer(commands: Commands, dstBuffer: Buffer, data: *void, size: uint64, dstOffset: uint64 = 0)
{
	assert (size % 4) == 0, "size must be a multiple of 4";
	assert (dstOffset % 4) == 0, "dstOffset must be a multiple of 4";

	UpdateBufferMaxSize: uint64 = 65536;

	srcOffset := uint64(0);
	toCopy := size;

	while (toCopy)
	{
		copySize := Math.UMin(toCopy, UpdateBufferMaxSize);
		commands.UpdateBuffer(commands, dstBuffer, dstOffset + srcOffset, data + srcOffset, copySize);

		srcOffset += copySize;
		toCopy -= copySize;
	}
}

state StagingBuffer
{
	allocated: AllocatedBuffer,
	mapped: *byte,

	size: uint64 = 32 * 1024 * 1024,
	currentOffset: uint64
}

StagingBuffer::(device: *GPUDevice)
{
	this.Create(device);
}

StagingBuffer::Create(device: *GPUDevice)
{
	memoryFlags := GPUMemoryFlags.Mapped | GPUMemoryFlags.Shared | GPUMemoryFlags.Coherent;
	buffer := device.CreateBuffer(device, BufferDesc(this.size, uint32(0) as BufferUsageFlags, memoryFlags));

	this.allocated = device.allocator.AllocBuffer(device, buffer);
	this.mapped = device.allocator.GetAllocationMappedPtr(this.allocated.handle);
}

StagingBuffer::Destroy(device: *GPUDevice)
{
	device.allocator.FreeAlloc(device, this.allocated.handle);
	this.mapped = null;
}

StagingBuffer::TransferComplete()
{
	this.currentOffset = 0;
}

bool StagingBuffer::CanStage(size: uint64) => 
{
	remainingSize := this.size - this.currentOffset;
	return remainingSize > size;
}

bool StagingBuffer::StageBufferCopy(data: *void, size: uint64, dstBuffer: Buffer,
									commands: Commands, dstOffset: uint64 = 0)
{
	if (!this.CanStage(size)) return false;

	copy_bytes(this.mapped + this.currentOffset, data, size);

	regions := Array<BufferCopyRegion>();
	regions.FromBuiltin([BufferCopyRegion:{this.currentOffset, dstOffset, size},]);

	commands.CopyBuffer(commands, this.allocated.buffer, dstBuffer, regions);

	return true;
}

bool StagingBuffer::StageImageCopy(data: *void, size: uint64, dstImage: Image, 
							  	   width: uint32, height: uint32,
							  	   commands: Commands)
{
	if (!this.CanStage(size)) return false;

	copy_bytes(this.mapped, data, size);

	region := BufferImageCopyRegion();
	region.bufferOffset = this.currentOffset;
	region.bufferRowLength = 0;
	region.bufferImageHeight = 0;
	region.imageExtent = uint32:[width, height, uint32(1)];

	regions := Array<BufferImageCopyRegion>();
	regions.FromBuiltin([region,]);

	commands.CopyBufferToImage(commands, this.allocated.buffer, dstImage, regions);
	
	return true;
}

