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

uint HashDefaultTextureKey(key: DefaultTextureKey)
{
	return MHash<DefaultTextureKey>(key);
}

state DefaultTextureKey
{
	pixel: [4]ubyte,
	colorSpace: ColorSpace
}

state RenderedResource
{
	modelBuffer: uint32,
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

state RenderResourceManager
{
    device: *GPUDevice,
	transferCommands: Commands,
	stagingBuffer: StagingBuffer,

	renderResources := HandleSet<RenderedResource>(),

	buffers := HandleSet<AllocatedBuffer>(),
	resourceBufferMap := Map<ResourceHandle, uint32, HashResourceHandle, ResourceHandleEquals>(),

	textures := HandleSet<RenderTexture>(),
	resourceImageMap := Map<ResourceHandle, uint32, HashResourceHandle, ResourceHandleEquals>(),
	
	samplers := Map<SamplerDesc, Sampler>(),

	imageLayout: BindingLayout,
	imageTable: DescriptorTable,

	queuedMeshUploads := Queue<SceneEntity>(),

	resourceFence: Fence,
	resourceTimeline: uint64
}

RenderResourceManager::Init(device: *GPUDevice)
{
	this.device = device;
	this.transferCommands = device.CreateCommands(device, CommandsDesc:{QueueType.Transfer});
	this.stagingBuffer.Create(device);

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

RenderResourceManager::CreateAttributeBuffer(attr: *Attribute<any>, size: uint64)
{
	memoryFlags := GPUMemoryFlags.GPU;
	buffer := this.device.CreateBuffer(
		this.device,
		BufferDesc(size, BufferUsageFlags.Vertex, memoryFlags)
	);
	allocated := this.device.allocator.AllocBuffer(this.device, buffer);

	bufferValue := this.buffers.GetNext();
	bufferValue.value~ = allocated;

	attr.gpuHandle = bufferValue.handle;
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

RenderResourceManager::CreateTexture(texture: Texture, textureDef: TextureDefinition)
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

	if (!texture.imageHandle.Valid())
	{
		if (textureDef.hasDefault)
		{
			
		}
		else
		{

		}
	}
	else
	{
		imageResource := ImageResourceManager.GetResource<ImageResource>(texture.imageHandle).data.image;
		width := imageResource.w as uint32;
		height := imageResource.h as uint32;
		imageSize := height * imageResource.pitch;

		imageDesc.width = width;
		imageDesc.height = height;

		image := this.device.CreateImage(this.device, imageDesc);
		allocatedImage := this.device.allocator.AllocImage(this.device, image);

		imageViewDesc := ImageViewDesc();
		imageViewDesc.format = imageDesc.format;
		imageViewDesc.image = image;
	}
}

RenderResourceManager::CreateMesh(scene: *Scene, entity: Entity, mesh: *Mesh)
{
	if (mesh.gpuResourceID) return;

	sceneEntity := SceneEntity(scene, entity);
	this.queuedMeshUploads.Enqueue(sceneEntity);

	meshResourceValue := this.renderResources.GetNext();
	meshResource := meshResourceValue.value;
	mesh.gpuResourceID = meshResourceValue.handle;

	assetDef := GetAssetDefWithHandle(mesh.defHandle);
	geometry := mesh.geometry;
	material := mesh.material;

	meshResource.modelBuffer = this.CreateUniformBuffer(#sizeof Matrix4);
	meshResource.boundsBuffer = this.CreateUniformBuffer(#sizeof AABB);

	if (!geometry.variables.gpuHandle)
	{
		this.CreateShaderVariables(geometry.variables@, assetDef.vertex.variables.GetSetsValueSize());
	}
	meshResource.vertexVariables = geometry.variables.gpuHandle;

	if (!material.variables.gpuHandle)
	{
		this.CreateShaderVariables(material.variables@, assetDef.fragment.variables.GetSetsValueSize());
	}
	meshResource.fragmentVariables = material.variables.gpuHandle;

	attrCount := geometry.attributes.count;
	meshResource.attributeHandles.SizeTo(attrCount);
	meshResource.attributeHandles.count = attrCount;
	for  (attrIndex .. attrCount)
	{
		attr := geometry.attributes[attrIndex];

		if (attr.gpuHandle)
		{
			meshResource.attributeHandles[attrIndex] = attr.gpuHandle;
			continue;
		}

		if (attr.handle.Valid() && this.resourceBufferMap.Has(attr.handle))
		{
			attr.gpuHandle = this.resourceBufferMap.Find(attr.handle)~;
			meshResource.attributeHandles[attrIndex] = attr.gpuHandle;
			continue;
		}

		attrItemSize := assetDef.vertex.attributes[attrIndex].def.ValueSize();
		start := attr.view[0]@;
		size := attr.view.count * attrItemSize;
		this.CreateAttributeBuffer(attr@, size);
		meshResource.attributeHandles[attrIndex] = attr.gpuHandle;
	}

	if (geometry.indices.handle.Valid() && this.resourceBufferMap.Has(geometry.indices.handle))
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
		}
	}

	texCount := material.textures.count;
	meshResource.textureHandles.SizeTo(texCount);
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

		if (texture.imageHandle.Valid() && this.resourceImageMap.Has(texture.imageHandle))
		{
			texture.gpuHandle = this.resourceImageMap.Find(texture.imageHandle)~;
			meshResource.textureHandles[texIndex] = texture.gpuHandle;
			continue;
		}

		textureDef := assetDef.fragment.textures[texIndex];
		this.CreateTexture(texture, textureDef);
		meshResource.textureHandles[texIndex] = texture.gpuHandle;
	}

}

RenderResourceManager::UploadShaderVariables(variables: *ShaderVariables, size: uint64)
{
	memoryFlags := GPUMemoryFlags.Mapped | GPUMemoryFlags.Shared | GPUMemoryFlags.Coherent;
	buffer := this.device.CreateBuffer(
		this.device, 
		BufferDesc(size, BufferUsageFlags.Uniform, memoryFlags)
	);
	allocated := this.device.allocator.AllocBuffer(this.device, buffer);
	toWrite := this.device.allocator.GetAllocationMappedPtr(allocated.handle);
	copy_bytes(toWrite, variables.data, size);

	shaderVariableValue := this.buffers.GetNext();
	shaderVariableValue.value~ = allocated;

	variables.gpuHandle = shaderVariableValue.handle;
}

RenderResourceManager::UploadMesh(scene: *Scene, entity: Entity, mesh: *Mesh)
{
	if (mesh.gpuResourceID) return;

	meshResourceValue := this.renderResources.GetNext();
	meshResource := meshResourceValue.value;
	mesh.gpuResourceID = meshResourceValue.handle;

	assetDef := GetAssetDefWithHandle(mesh.defHandle);
	geometry := mesh.geometry;
	material := mesh.material;

	if (!geometry.variables.gpuHandle)
	{
		this.UploadShaderVariables(geometry.variables@, assetDef.vertex.variables.GetSetsValueSize());
	}
	meshResource.vertexVariables = geometry.variables.gpuHandle;

	if (!material.variables.gpuHandle)
	{
		this.UploadShaderVariables(material.variables@, assetDef.fragment.variables.GetSetsValueSize());
	}
	meshResource.fragmentVariables = material.variables.gpuHandle;

	attrCount := mesh.geometry.attributes.count;
	meshResource.attributeHandles.SizeTo(attrCount);
	meshResource.attributeHandles.count = attrCount;
	for  (attrIndex .. attrCount)
	{
		attr := mesh.geometry.attributes[attrIndex];

		if (attr.gpuHandle)
		{
			meshResource.attributeHandles[attrIndex] = attr.gpuHandle;
			continue;
		}

		if (attr.handle.Valid() && this.resourceBufferMap.Has(attr.handle))
		{
			attr.gpuHandle = this.resourceBufferMap.Find(attr.handle)~;
			meshResource.attributeHandles[attrIndex] = attr.gpuHandle;
			continue;
		}

		attrItemSize := assetDef.vertex.attributes[attrIndex].def.ValueSize();
		start := attr.view[0]@;
		size := attr.view.count * attrItemSize;

	}
}