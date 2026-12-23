package Renderer

import ECS
import Queue
import Matrix
import Common
import HandleSet
import Resource
import RenderAssetDef

BindlessTexturesBinding := uint32(1);

renderResourceManager := RenderResourceManager();

uint HashValue(value: Value)
{
	return MHash<Value>(value);
}

uint HashDefaultTextureKey(key: DefaultTextureKey)
{
	return MHash<DefaultTextureKey>(key);
}

uint HashSamplerDesc(desc: SamplerDesc)
{
	return MHash<SamplerDesc>(desc);
}

state DefaultTextureKey
{
	pixel: [4]ubyte,
	colorSpace: ColorSpace
}

state RenderedResource
{
	boundsBuffer: uint32,

	vertexVariables: uint32,
	fragmentVariables: uint32

	attributePointerArr: uint32,
	texturePointerArr: uint32,

	attributeHandles: Array<uint32>,
	textureHandles: Array<uint32>,

	indexBufferHandle: uint32
}

state RenderTexture
{
	image: AllocatedImage,
	imageView: ImageView,
	sampler: Sampler
}

enum MeshUploadFlags: ubyte
{
	None = 0,
	VertexVariables = 1 << 0,
	FragmentVariables = 1 << 1,
	Bounds = 1 << 2,
	IndexBuffer = 1 << 3
}

state QueuedMeshUpload
{
	scene: *Scene,
	entity: Entity,
	uploadFlags: MeshUploadFlags,
	attributes: Array<uint32, InvalidResizeFunc>,
	textures: Array<uint32, InvalidResizeFunc>
}

QueuedMeshUpload::(scene: *Scene, entity: Entity)
{
	this.scene = scene;
	this.entity = entity;
}

bool QueuedMeshUpload::operator::!()
{
	return this.uploadFlags == MeshUploadFlags.None && !this.attributes.count && !this.textures.count;
}

state RenderResourceManager
{
    device: *GPUDevice,
	transferCommands: Commands,
	transferQueue: GPUQueue,
	graphicsCommands: Commands,
	graphicsQueue: GPUQueue,
	stagingBuffers: Array<StagingBuffer>,

	renderResources := HandleSet<RenderedResource>(),

	buffers := HandleSet<AllocatedBuffer>(),
	resourceBufferMap := Map<ResourceHandle, uint32, HashResourceHandle, ResourceHandleEquals>(),
	defaultBufferMap := Map<Value, uint32, HashValue>(),

	textures := HandleSet<RenderTexture>(),
	resourceTextureMap := Map<ResourceHandle, uint32, HashResourceHandle, ResourceHandleEquals>(),
	defaultTextureMap := Map<DefaultTextureKey, uint32, HashDefaultTextureKey>(),
	
	samplers := Map<SamplerDesc, Sampler, HashSamplerDesc>(),

	meshUploadQueue := Queue<QueuedMeshUpload>();

	imageLayout: BindingLayout,
	imageTable: DescriptorTable,

	transferFence: Fence,
	graphicsFence: Fence,
	resourceTimeline: uint64

	debugTextureHandle: uint32
}

RenderResourceManager::Init(device: *GPUDevice)
{
	this.device = device;
	this.transferCommands = device.CreateCommands(device, CommandsDesc:{QueueType.Transfer});
	this.transferQueue = device.GetQueue(device, QueueType.Transfer);
	
	this.graphicsCommands = device.CreateCommands(device, CommandsDesc:{QueueType.Graphics});
	this.graphicsQueue = device.GetQueue(device, QueueType.Graphics);
	
	this.stagingBuffers.Add(StagingBuffer(this.device));
	this.transferFence = device.CreateFence(device, 0);
	this.graphicsFence = device.CreateFence(device, 0);

	imageLayoutDesc := BindlessLayoutDesc();
	imageLayoutDesc.stages = ShaderStageFlags.Fragment;
	imageLayoutDesc.firstSlot = BindlessTexturesBinding;
	imageLayoutDesc.types.FromBuiltin([
		BindingType.CombinedImageSampler,
	]);
	this.imageLayout = device.CreateBindlessLayout(device, imageLayoutDesc);
	this.imageTable = device.CreateDescriptorTable(device, this.imageLayout);
}

RenderResourceManager::CreateDebugTexture()
{
    debugTextureSize := uint32(16);
    debugTextureSquare := uint32(4);

	pixels := [512]uint32;

	pink := uint32(0xFFFF00FF);
	black := uint32(0xFF000000);

	for (y .. debugTextureSize)
	{
		for (x .. debugTextureSize)
		{
			cell := (x / debugTextureSquare + y / debugTextureSquare) % 2;
			color := black;
			if (cell == 0) color = pink;
			pixels[y * debugTextureSize + x] = color;
		}
	}

	byteSize := debugTextureSize * debugTextureSize * uint32(4);
	debugTextureValue := this.textures.GetNext();
	this.debugTextureHandle = debugTextureValue.handle;
	// debugTexture := CreateVulkanTexture(
	// 	pixels[0]@ as *byte, byteSize,
	// 	debugTextureSize, debugTextureSize,
	// 	VkFormat.VK_FORMAT_R8G8B8A8_UNORM
	// );

	// defaultTextureSlot := this.bindless.images.Emplace(debugTexture);
	// this.bindless.RegisterTexture(defaultTextureSlot, debugTexture.imageView);

	// samplerInfo := VkSamplerCreateInfo();
	// samplerInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO;
	// samplerInfo.magFilter = VkFilter.VK_FILTER_NEAREST;
	// samplerInfo.minFilter = VkFilter.VK_FILTER_NEAREST;
	// samplerInfo.addressModeU = VkSamplerAddressMode.VK_SAMPLER_ADDRESS_MODE_REPEAT;
	// samplerInfo.addressModeV = VkSamplerAddressMode.VK_SAMPLER_ADDRESS_MODE_REPEAT;
	// samplerInfo.addressModeW = VkSamplerAddressMode.VK_SAMPLER_ADDRESS_MODE_REPEAT;
	// samplerInfo.mipmapMode = VkSamplerMipmapMode.VK_SAMPLER_MIPMAP_MODE_NEAREST;

	// sampler: *VkSampler_T = null;
	// CheckResult(
	// 	vkCreateSampler(vulkanInstance.device, samplerInfo@, null, sampler@),
	// 	"CreateDebugTexture Error creating default sampler"
	// );
	// this.bindless.RegisterSampler(sampler);
}

uint32 RenderResourceManager::CreateUniformBuffer(size: uint64)
{
	memoryFlags := GPUMemoryFlags.GPU;
	buffer := this.device.CreateBuffer(
		this.device,
		BufferDesc(size, BufferUsageFlags.Uniform, memoryFlags)
	);
	allocated := this.device.allocator.AllocBuffer(this.device, buffer);

	bufferValue := this.buffers.GetNext();
	bufferValue.value~ = allocated;

	return bufferValue.handle;
}

RenderResourceManager::CreateShaderVariables(variables: *ShaderVariables, size: uint64)
{
	memoryFlags := GPUMemoryFlags.GPU;
	buffer := this.device.CreateBuffer(
		this.device,
		BufferDesc(size, BufferUsageFlags.Uniform, memoryFlags)
	);
	allocated := this.device.allocator.AllocBuffer(this.device, buffer);

	bufferValue := this.buffers.GetNext();
	bufferValue.value~ = allocated;

	variables.gpuHandle = bufferValue.handle;
}

bool RenderResourceManager::CreateAttributeBuffer(attr: *Attribute<any>, varDef: VariableDefinition)
{
	attrItemSize := varDef.ValueSize();
	size := attr.view.count * attrItemSize;

	if (!size)
	{
		cached := this.defaultBufferMap.Find(varDef.defaultValue)
		if (cached)
		{
			attr.gpuHandle = cached~;
			return false;
		}

		size = varDef.ValueSize();
	}
	
	memoryFlags := GPUMemoryFlags.GPU;
	buffer := this.device.CreateBuffer(
		this.device,
		BufferDesc(size, BufferUsageFlags.Vertex, memoryFlags)
	);
	allocated := this.device.allocator.AllocBuffer(this.device, buffer);

	bufferValue := this.buffers.GetNext();
	bufferValue.value~ = allocated;

	attr.gpuHandle = bufferValue.handle;

	return true;
}

RenderResourceManager::CreateIndexBuffer(attr: *Attribute<uint16>, size: uint64)
{
	memoryFlags := GPUMemoryFlags.GPU;
	buffer := this.device.CreateBuffer(
		this.device,
		BufferDesc(size, BufferUsageFlags.Index, memoryFlags)
	);
	allocated := this.device.allocator.AllocBuffer(this.device, buffer);

	bufferValue := this.buffers.GetNext();
	bufferValue.value~ = allocated;

	attr.gpuHandle = bufferValue.handle;
}

Sampler RenderResourceManager::FindOrCreateSampler(texture: Texture)
{
	samplerDesc := SamplerDesc();
	samplerDesc.magFilter = texture.magFilter;
	samplerDesc.minFilter = texture.minFilter;
	samplerDesc.addressU = texture.wrapU;
	samplerDesc.addressV = texture.wrapV;

	cached := this.samplers.Find(samplerDesc);
	if (cached)
	{
		return cached~; 
	}

	sampler := this.device.CreateSampler(this.device, samplerDesc);
	this.samplers.Insert(samplerDesc, sampler);
	return sampler;
}

RenderResourceManager::WriteImageDescriptor(imageView: ImageView, sampler: Sampler, index: uint32) =>
{
	item := BindingSetItem();
	item.info.image.view = imageView;
	item.info.image.sampler = sampler;
	item.slot = BindlessTexturesBinding;
	item.index = index;
	item.type = BindingType.CombinedImageSampler;

	this.device.WriteDescriptorTable(this.device, this.imageTable, item);
}

bool RenderResourceManager::CreateTexture(texture: Texture, textureDef: TextureDefinition)
{
	imageDesc := ImageDesc();
	imageDesc.usage = ImageUsageFlags.Sampled;

	switch (textureDef.kind)
	{
		case (TextureType.Sampler2D) imageDesc.type = ImageType.Image2D;
		case (TextureType.Sampler2DArray) 
		{
			imageDesc.type = ImageType.Image2D;
			// TODO
			// imageDesc.layerCount = textureDef.
		}
		case (TextureType.SamplerCubemap) 
		{
			imageDesc.type = ImageType.Cube;
			imageDesc.layerCount = 6;
		}

		default imageDesc.type = ImageType.Image2D;
	}

	switch (textureDef.colorSpace)
	{
		case (ColorSpace.SRGB) imageDesc.format = GPUFormat.R8G8B8A8_SRGB;
		case (ColorSpace.UNORM) imageDesc.format = GPUFormat.R8G8B8A8_UNORM;

		default imageDesc.format = GPUFormat.R8G8B8A8_SRGB;
	}

	if (textureDef.multisample)
	{
		imageDesc.samples = SampleCount.Four;
	}

	gpuHandle := uint32(0);
	created := false;
	if (!texture.imageHandle.Valid())
	{
		if (textureDef.hasDefault)
		{
			key := DefaultTextureKey();
			key.pixel = textureDef.defaultValue;
			key.colorSpace = textureDef.colorSpace;

			cachedTexture := this.defaultTextureMap.Find(key);
			if (cachedTexture)
			{
				gpuHandle = cachedTexture~;
			}
			else
			{	
				width := uint32(1);
				height := uint32(1);

				imageDesc.width = width;
				imageDesc.height = height;

				image := this.device.CreateImage(this.device, imageDesc);
				allocatedImage := this.device.allocator.AllocImage(this.device, image);

				imageViewDesc := ImageViewDesc();
				imageViewDesc.format = imageDesc.format;
				imageViewDesc.image = image;
				imageViewDesc.aspect = ImageAspectFlags.Color;
				imageViewDesc.type = ImageViewType.View2D;

				imageView := this.device.CreateImageView(this.device, imageViewDesc);

				sampler := this.FindOrCreateSampler(texture);

				textureValue := this.textures.GetNext();
				textureValue.value~ = RenderTexture:{allocatedImage, imageView, sampler};

				gpuHandle = textureValue.handle;
				this.defaultTextureMap.Insert(key, gpuHandle);

				this.WriteImageDescriptor(imageView, sampler, gpuHandle);
				created = true;
			}
		}
		else
		{
			gpuHandle = this.debugTextureHandle;
		}
	}
	else
	{
		imageResource := ImageResourceManager.GetResource<ImageResource>(texture.imageHandle).data.image;
		width := imageResource.w as uint32;
		height := imageResource.h as uint32;

		imageDesc.width = width;
		imageDesc.height = height;

		image := this.device.CreateImage(this.device, imageDesc);
		allocatedImage := this.device.allocator.AllocImage(this.device, image);

		imageViewDesc := ImageViewDesc();
		imageViewDesc.format = imageDesc.format;
		imageViewDesc.image = image;
		imageViewDesc.aspect = ImageAspectFlags.Color;
		imageViewDesc.type = ImageViewType.View2D;

		imageView := this.device.CreateImageView(this.device, imageViewDesc);

		sampler := this.FindOrCreateSampler(texture);

		textureValue := this.textures.GetNext();
		textureValue.value~ = RenderTexture:{allocatedImage, imageView, sampler};
		gpuHandle = textureValue.handle;

		this.WriteImageDescriptor(imageView, sampler, gpuHandle);
		created = true;
	}

	texture.gpuHandle = gpuHandle;
	return created;
}

RenderResourceManager::CreateMesh(scene: *Scene, entity: Entity, mesh: *Mesh)
{
	toUpload := QueuedMeshUpload(scene, entity);

	meshResourceValue := this.renderResources.GetNext();
	meshResource := meshResourceValue.value;
	mesh.gpuResourceID = meshResourceValue.handle;

	assetDef := GetAssetDefWithHandle(mesh.defHandle);
	geometry := mesh.geometry;
	material := mesh.material;

	if (!geometry.gpuBoundsHandle)
	{
		geometry.ComputeBounds();
		meshResource.boundsBuffer = this.CreateUniformBuffer(#sizeof AABB);
		toUpload.uploadFlags |= MeshUploadFlags.Bounds;
	}

	vertexVariablesSize := assetDef.vertex.variables.GetSetsValueSize();
	if (!geometry.variables.gpuHandle && vertexVariablesSize)
	{
		this.CreateShaderVariables(geometry.variables@, vertexVariablesSize);
		toUpload.uploadFlags |= MeshUploadFlags.VertexVariables;
	}
	meshResource.vertexVariables = geometry.variables.gpuHandle;

	fragmentVariablesSize := assetDef.fragment.variables.GetSetsValueSize();
	if (!material.variables.gpuHandle && fragmentVariablesSize)
	{
		this.CreateShaderVariables(material.variables@, fragmentVariablesSize);
		toUpload.uploadFlags |= MeshUploadFlags.FragmentVariables;
	}
	meshResource.fragmentVariables = material.variables.gpuHandle;

	attrCount := geometry.attributes.count;
	meshResource.attributeHandles = Array<uint32>(attrCount);
	meshResource.attributeHandles.count = attrCount;
	for  (attrIndex .. attrCount)
	{
		attr := geometry.attributes[attrIndex];

		if (attr.gpuHandle)
		{
			meshResource.attributeHandles[attrIndex] = attr.gpuHandle;
			continue;
		}

		hasAttrHandle := attr.handle.Valid();
		if (hasAttrHandle && this.resourceBufferMap.Has(attr.handle))
		{
			attr.gpuHandle = this.resourceBufferMap.Find(attr.handle)~;
			meshResource.attributeHandles[attrIndex] = attr.gpuHandle;
			continue;
		}

		attrDef := assetDef.vertex.attributes[attrIndex].def;
		created := this.CreateAttributeBuffer(attr@, attrDef);
		meshResource.attributeHandles[attrIndex] = attr.gpuHandle;
		if (hasAttrHandle)
		{
			this.resourceBufferMap.Insert(attr.handle, attr.gpuHandle);
		}

		if (created)
		{
			if (!toUpload.attributes.count)
			{
				toUpload.attributes = FrameAllocArray<uint32>(attrCount);
			}

			toUpload.attributes.Add(attrIndex);
		}
	}

	hasIndexHandle := geometry.indices.handle.Valid();
	if (hasIndexHandle && this.resourceBufferMap.Has(geometry.indices.handle))
	{
		geometry.indices.gpuHandle = this.resourceBufferMap.Find(geometry.indices.handle)~;
		meshResource.indexBufferHandle = geometry.indices.gpuHandle;
	}
	else
	{
		indexBufferSize := geometry.GetIndexBufferSize();
		if (indexBufferSize)
		{
			this.CreateIndexBuffer(geometry.indices@, geometry.GetIndexBufferSize());
			meshResource.indexBufferHandle = geometry.indices.gpuHandle;
			if (hasIndexHandle)
			{
				this.resourceBufferMap.Insert(geometry.indices.handle, geometry.indices.gpuHandle);
			}
			toUpload.uploadFlags |= MeshUploadFlags.IndexBuffer;
		}
	}

	texCount := material.textures.count;
	meshResource.textureHandles = Array<uint32>(texCount);
	meshResource.textureHandles.count = texCount;
	for (texIndex .. material.textures.count)
	{
		textureMap := material.textures[texIndex];
		if (!textureMap) continue;

		texture := textureMap.texture;

		if (texture.gpuHandle)
		{
			meshResource.textureHandles[texIndex] = texture.gpuHandle;
			continue;
		}

		hasTexHandle := texture.imageHandle.Valid();
		if (hasTexHandle && this.resourceTextureMap.Has(texture.imageHandle))
		{
			texture.gpuHandle = this.resourceTextureMap.Find(texture.imageHandle)~;
			meshResource.textureHandles[texIndex] = texture.gpuHandle;
			continue;
		}

		textureDef := assetDef.fragment.textures[texIndex];
		created := this.CreateTexture(texture, textureDef);
		meshResource.textureHandles[texIndex] = texture.gpuHandle;
		if (hasTexHandle)
		{
			this.resourceTextureMap.Insert(texture.imageHandle, texture.gpuHandle);
		}

		if (created)
		{
			if (!toUpload.textures.count)
			{
				toUpload.textures = FrameAllocArray<uint32>(texCount);
			}

			toUpload.textures.Add(texIndex);
		}
	}

	if (!!toUpload)
	{
		this.meshUploadQueue.Enqueue(toUpload);
	}
}

RenderResourceManager::ResetStagingBuffers()
{
	for (i := 1 .. this.stagingBuffers.count)
	{
		stagingBuffer := this.stagingBuffers[i];
		stagingBuffer.Destroy(this.device);
	}

	this.stagingBuffers.count = 1;
	this.stagingBuffers[0].TransferComplete();
}

StagingBuffer RenderResourceManager::GetStagingBuffer(size: uint64)
{
	for (stagingBuffer in this.stagingBuffers)
	{
		if (stagingBuffer.CanStage(size)) return stagingBuffer;
	}

	newStagingBuffer := StagingBuffer();
	newStagingBuffer.size = Math.Max(newStagingBuffer.size, size);
	newStagingBuffer.Create(this.device);

	this.stagingBuffers.Add(newStagingBuffer);
	return newStagingBuffer;
}

RenderResourceManager::StageBufferUpload(data: *void, size: uint64, dstBuffer: Buffer, dstOffset: uint64 = 0)
{
	stagingBuffer := this.GetStagingBuffer(size);

	stagingBuffer.StageBufferCopy(
		data, size, dstBuffer, this.transferCommands
	);

	bufferTransferRelease := BufferBarrier();
	bufferTransferRelease.buffer = dstBuffer;
	bufferTransferRelease.offset = dstOffset;
	bufferTransferRelease.size = size;
	bufferTransferRelease.srcStages = PipelineStageFlags.AllTransfer;
	bufferTransferRelease.srcAccess = AccessFlags.CopyWrite;
	bufferTransferRelease.dstStages = PipelineStageFlags.None
	bufferTransferRelease.dstAccess = AccessFlags.None;
	bufferTransferRelease.srcQueue = QueueType.Transfer;
	bufferTransferRelease.dstQueue = QueueType.Graphics;

	releaseDesc := BarrierDesc();
	releaseDesc.buffers.FromBuiltin([bufferTransferRelease,]);
	this.transferCommands.Barrier(this.transferCommands, releaseDesc);

	bufferGraphicsAcquire := BufferBarrier();
	bufferGraphicsAcquire.buffer = dstBuffer;
	bufferGraphicsAcquire.offset = dstOffset;
	bufferGraphicsAcquire.size = size;
	bufferGraphicsAcquire.srcStages = PipelineStageFlags.All;
	bufferGraphicsAcquire.srcAccess = AccessFlags.None;
	bufferGraphicsAcquire.dstStages = PipelineStageFlags.AllGraphics | PipelineStageFlags.ComputeShader;
	bufferGraphicsAcquire.dstAccess = AccessFlags.ShaderRead;
	bufferGraphicsAcquire.srcQueue = QueueType.Transfer;
	bufferGraphicsAcquire.dstQueue = QueueType.Graphics;

	acquireDesc := BarrierDesc();
	acquireDesc.buffers.FromBuiltin([bufferGraphicsAcquire,]);
	this.graphicsCommands.Barrier(this.graphicsCommands, acquireDesc);
}

RenderResourceManager::StageImageUpload(data: *void, size: uint64, dstImage: Image, 
							  	   		width: uint32, height: uint32)
{
	stagingBuffer := this.GetStagingBuffer(size);

	imageUndefinedToCopy := ImageBarrier();
	imageUndefinedToCopy.image = dstImage;
	imageUndefinedToCopy.oldLayout = ImageLayout.Undefined;
	imageUndefinedToCopy.newLayout = ImageLayout.CopyDst;
	imageUndefinedToCopy.srcStages = PipelineStageFlags.None;
	imageUndefinedToCopy.srcAccess = AccessFlags.None;
	imageUndefinedToCopy.dstStages = PipelineStageFlags.Copy;
	imageUndefinedToCopy.dstAccess = AccessFlags.CopyWrite;
	imageUndefinedToCopy.srcQueue = QueueType.Transfer;
	imageUndefinedToCopy.dstQueue = QueueType.Transfer;

	toCopyBarrier := BarrierDesc();
	toCopyBarrier.images.FromBuiltin([imageUndefinedToCopy,]);
	this.transferCommands.Barrier(this.transferCommands, toCopyBarrier);

	stagingBuffer.StageImageCopy(
		data, size, dstImage, width, height, this.transferCommands
	);

	imageCopyToShaderRead := ImageBarrier();
	imageCopyToShaderRead.image = dstImage;
	imageCopyToShaderRead.oldLayout = ImageLayout.CopyDst;
	imageCopyToShaderRead.newLayout = ImageLayout.ShaderRead;
	imageCopyToShaderRead.srcStages = PipelineStageFlags.Copy;
	imageCopyToShaderRead.srcAccess = AccessFlags.CopyWrite;
	imageCopyToShaderRead.dstStages = PipelineStageFlags.FragmentShader;
	imageCopyToShaderRead.dstAccess = AccessFlags.ShaderRead;
	imageCopyToShaderRead.srcQueue = QueueType.Transfer;
	imageCopyToShaderRead.dstQueue = QueueType.Graphics;

	toShaderRead := BarrierDesc();
	toShaderRead.images.FromBuiltin([imageCopyToShaderRead,]);
	this.transferCommands.Barrier(this.transferCommands, toShaderRead);

	imageGraphicsAcquire := ImageBarrier();
	imageGraphicsAcquire.image = dstImage;
	imageGraphicsAcquire.oldLayout = ImageLayout.ShaderRead;
	imageGraphicsAcquire.newLayout = ImageLayout.ShaderRead;
	imageGraphicsAcquire.srcStages = PipelineStageFlags.All;
	imageGraphicsAcquire.srcAccess = AccessFlags.None;
	imageGraphicsAcquire.dstStages = PipelineStageFlags.AllGraphics | PipelineStageFlags.ComputeShader;
	imageGraphicsAcquire.dstAccess = AccessFlags.ShaderRead;
	imageGraphicsAcquire.srcQueue = QueueType.Transfer;
	imageGraphicsAcquire.dstQueue = QueueType.Graphics;

	acquireDesc := BarrierDesc();
	acquireDesc.images.FromBuiltin([imageGraphicsAcquire,]);
	this.graphicsCommands.Barrier(this.graphicsCommands, acquireDesc);
}

RenderResourceManager::Flush()
{
	if (!this.meshUploadQueue.count) return;
	
	log "Flushing Render Resource Manager, Mesh Count: ", this.meshUploadQueue.count;

	this.device.WaitFence(this.device, this.transferFence, this.resourceTimeline, 0);

	this.ResetStagingBuffers();
	
	this.transferCommands.Begin(this.transferCommands);
	this.graphicsCommands.Begin(this.graphicsCommands);

	while (this.meshUploadQueue.count)
	{
		meshUpload := this.meshUploadQueue.Dequeue();
		
		mesh := meshUpload.scene.GetComponent<Mesh>(meshUpload.entity);
		if (!mesh) continue;

		assetDef := GetAssetDefWithHandle(mesh.defHandle);
		geometry := mesh.geometry;
		material := mesh.material;

		meshResource := this.renderResources.Get(mesh.gpuResourceID);

		uploadFlags := meshUpload.uploadFlags;

		if (uploadFlags & MeshUploadFlags.Bounds)
		{
			boundsBuffer := this.buffers.Get(meshResource.boundsBuffer);
			this.StageBufferUpload(
				geometry.bounds@, 
				#sizeof AABB,
				boundsBuffer.buffer
			);
		}

		if (uploadFlags & MeshUploadFlags.VertexVariables)
		{
			vertexBuffer := this.buffers.Get(meshResource.vertexVariables);
			this.StageBufferUpload(
				geometry.variables.data, 
				assetDef.vertex.variables.GetSetsValueSize(),
				vertexBuffer.buffer, 
			);
		}

		if (uploadFlags & MeshUploadFlags.FragmentVariables)
		{
			fragmentBuffer := this.buffers.Get(meshResource.fragmentVariables);
			this.StageBufferUpload(
				material.variables.data, 
				assetDef.fragment.variables.GetSetsValueSize(),
				fragmentBuffer.buffer, 
			);
		}

		if (uploadFlags & MeshUploadFlags.IndexBuffer)
		{
			indexBuffer := this.buffers.Get(meshResource.indexBufferHandle);
			
			this.StageBufferUpload(
				geometry.indices.view[0]@, 
				geometry.GetIndexBufferSize(), 
				indexBuffer.buffer
			);
		}

		for (attrIndex in meshUpload.attributes)
		{
			attrHandle := meshResource.attributeHandles[attrIndex];
			attrBuffer := this.buffers.Get(attrHandle);

			attr := geometry.attributes[attrIndex];
			varDef := assetDef.vertex.attributes[attrIndex].def;

			attrItemSize := varDef.ValueSize();
			size := attr.view.count * attrItemSize;

			if (!size)
			{
				this.StageBufferUpload(
					varDef.defaultValue@, 
					varDef.ValueSize(),
					attrBuffer.buffer
				);
			}
			else
			{
				data := attr.view[0]@;
				this.StageBufferUpload(
					data, 
					size, 
					attrBuffer.buffer
				);
			}
		}

		for (texIndex in meshUpload.textures)
		{
			texHandle := meshResource.textureHandles[texIndex];
			texResource := this.textures.Get(texHandle);

			texture := material.textures[texIndex].texture;
			textureDef := assetDef.fragment.textures[texIndex];

			if (!texture.imageHandle.Valid())
			{
				if (textureDef.hasDefault)
				{
					image := fixed textureDef.defaultValue;
					width := uint32(1);
					height := uint32(1);
					imageSize := uint(4);

					this.StageImageUpload(image, imageSize, texResource.image.image, width, height);
				}
			}
			else
			{
				imageResource := ImageResourceManager.GetResource<ImageResource>(texture.imageHandle).data.image;
				width := imageResource.w as uint32;
				height := imageResource.h as uint32;
				data := imageResource.pixels;
				imageSize := height * imageResource.pitch;

				this.StageImageUpload(data, imageSize, texResource.image.image, width, height);
			}
		}
	}

	this.resourceTimeline += 1;

	transferFence := FenceSubmit();
	transferFence.fence = this.transferFence;
	transferFence.value = this.resourceTimeline;
	transferFence.stages = PipelineStageFlags.AllTransfer;
	
	transferSubmit := SubmitDesc();
	transferSubmit.commands.FromBuiltin([this.transferCommands,]);
	transferSubmit.signals.FromBuiltin([transferFence,]);
	this.transferCommands.End(this.transferCommands);
	this.transferQueue.Submit(this.transferQueue, transferSubmit);

	this.resourceTimeline += 1;

	acquireFence := FenceSubmit();
	acquireFence.fence = this.graphicsFence;
	acquireFence.value = this.resourceTimeline;
	acquireFence.stages = PipelineStageFlags.All;

	acquireSubmit := SubmitDesc();
	acquireSubmit.commands.FromBuiltin([this.graphicsCommands,]);
	acquireSubmit.signals.FromBuiltin([acquireFence,]);
	this.graphicsCommands.End(this.graphicsCommands);
	this.graphicsQueue.Submit(this.graphicsQueue, acquireSubmit);
}

RenderResourceManagerFlushSystem := ECS.RegisterFrameSystem(
	::(dt: float) 
	{
		renderResourceManager.Flush();
	},
	FrameSystemStep.PreDraw
);

