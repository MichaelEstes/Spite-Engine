package Renderer

import RHI
import Math
import Array

UpdateBuffer(commands: Commands, dstBuffer: Buffer, data: *byte, size: uint64, dstOffset: uint64 = 0)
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
	size: uint64 = 32 * 1024 * 1024,
	allocated: AllocatedBuffer,
	mapped: *byte
}

state StagingBatch
{
	commands: Commands,
	queue: GPUQueue,
	stagingOffset: uint64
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

StagingBuffer::SubmitCommands(commands: Commands, queue: GPUQueue)
{
	submitDesc := SubmitDesc();
	submitDesc.commands.FromBuiltin([commands,]);

	queue.Submit(queue, submitDesc);
	queue.WaitIdle(queue);
}

StagingBuffer::StagedBufferCopy(data: *byte, size: uint64, dstBuffer: Buffer,
								commands: Commands, queue: GPUQueue, dstOffset: uint64 = 0)
{
	srcOffset := uint64(0);
	toCopy := size;

	while (toCopy)
	{
		copySize := Math.UMin(toCopy, this.size);
		copy_bytes(this.mapped, data + srcOffset, copySize);

		regions := Array<BufferCopyRegion>();
		regions.FromBuiltin([BufferCopyRegion:{uint64(0), dstOffset + srcOffset, copySize},]);

		commands.Begin(commands);
		commands.CopyBuffer(commands, this.allocated.buffer, dstBuffer, regions);
		commands.End(commands);

		this.SubmitCommands(commands, queue);

		srcOffset += copySize;
		toCopy -= copySize;
	}
}

StagingBuffer::BeginBatch(batch: *StagingBatch, commands: Commands, queue: GPUQueue)
{
	batch.commands = commands;
	batch.queue = queue;
	batch.stagingOffset = 0;

	commands.Begin(commands);
}

StagingBuffer::BatchCopy(batch: *StagingBatch, data: *byte, size: uint64, dstBuffer: Buffer, dstOffset: uint64 = 0)
{
	commands := batch.commands;

	srcOffset := uint64(0);
	toCopy := size;

	while (toCopy)
	{
		if (batch.stagingOffset >= this.size)
		{
			commands.End(commands);
			this.SubmitCommands(commands, batch.queue);
			commands.Begin(commands);
			batch.stagingOffset = 0;
		}

		copySize := Math.UMin(toCopy, this.size - batch.stagingOffset);
		copy_bytes(this.mapped + batch.stagingOffset, data + srcOffset, copySize);

		regions := Array<BufferCopyRegion>();
		regions.FromBuiltin([BufferCopyRegion:{batch.stagingOffset, dstOffset + srcOffset, copySize},]);
		commands.CopyBuffer(commands, this.allocated.buffer, dstBuffer, regions);

		batch.stagingOffset += copySize;
		srcOffset += copySize;
		toCopy -= copySize;
	}
}

StagingBuffer::EndBatch(batch: *StagingBatch)
{
	batch.commands.End(batch.commands);
	this.SubmitCommands(batch.commands, batch.queue);
}

StagingBuffer::StagedImageCopy(data: *byte, size: uint64, dstImage: Image, width: uint32, height: uint32,
							   commands: Commands, queue: GPUQueue)
{
	assert size <= this.size, "StagingBuffer::StagedImageCopy Image too large for staging buffer";
	copy_bytes(this.mapped, data, size);

	region := BufferImageCopyRegion();
	region.bufferOffset = 0;
	region.bufferRowLength = 0;
	region.bufferImageHeight = 0;
	region.imageExtent = uint32:[width, height, uint32(1)];

	regions := Array<BufferImageCopyRegion>();
	regions.FromBuiltin([region,]);

	commands.Begin(commands);
	commands.CopyBufferToImage(commands, this.allocated.buffer, dstImage, regions);
	commands.End(commands);

	this.SubmitCommands(commands, queue);
}

