package RHI

import Vulkan
import SDL
import Math
import SpirvReflect

VulkanApiVersion := uint32((1 << 22) | (3 << 12));
VulkanValidation := true;
VulkanQueueTypeCount := 3;
VulkanMaxDescriptorDivisor := uint32(4);
VkTrue := uint32(1);

vulkanValidationLayers := ["VK_LAYER_KHRONOS_validation"[0],];
vulkanValidationLayerCount := #compile uint32 => (#typeof vulkanValidationLayers).FixedArrayCount();

vulkanDeviceExtensions := ["VK_KHR_swapchain"[0], "VK_EXT_memory_budget"[0]];
vulkanDeviceExtensionCount := #compile uint32 => (#typeof vulkanDeviceExtensions).FixedArrayCount();

imageViewTypesTable := [
	VkImageViewType.VK_IMAGE_VIEW_TYPE_1D,
	VkImageViewType.VK_IMAGE_VIEW_TYPE_2D,
	VkImageViewType.VK_IMAGE_VIEW_TYPE_2D_ARRAY,
	VkImageViewType.VK_IMAGE_VIEW_TYPE_3D,
	VkImageViewType.VK_IMAGE_VIEW_TYPE_CUBE,
	VkImageViewType.VK_IMAGE_VIEW_TYPE_CUBE_ARRAY
];

layoutTable := [
	VkImageLayout.VK_IMAGE_LAYOUT_UNDEFINED,
	VkImageLayout.VK_IMAGE_LAYOUT_GENERAL,
	VkImageLayout.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
	VkImageLayout.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
	VkImageLayout.VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL,
	VkImageLayout.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
	VkImageLayout.VK_IMAGE_LAYOUT_GENERAL,
	VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
	VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
	VkImageLayout.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
];

presentModeTable := [
	VkPresentModeKHR.VK_PRESENT_MODE_FIFO_KHR,
	VkPresentModeKHR.VK_PRESENT_MODE_FIFO_RELAXED_KHR,
	VkPresentModeKHR.VK_PRESENT_MODE_MAILBOX_KHR,
	VkPresentModeKHR.VK_PRESENT_MODE_IMMEDIATE_KHR
];

borderColorTable := [
	VkBorderColor.VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK,
	VkBorderColor.VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK,
	VkBorderColor.VK_BORDER_COLOR_FLOAT_OPAQUE_WHITE
];

activeVulkanDevice: *GPUDevice = null;

bool VulkanCheck(result: VkResult, errorMsg: string)
{
    if (result == VkResult.VK_SUCCESS) return true;
    log errorMsg, result;
    return false;
}

uint32 FindMemoryType(physicalDevice: *VkPhysicalDevice_T, typeFilter: uint32, properties: uint32)
{
	memProperties := VkPhysicalDeviceMemoryProperties();
	vkGetPhysicalDeviceMemoryProperties(physicalDevice, memProperties@);

	for (i .. memProperties.memoryTypeCount)
	{
		if (typeFilter & (1 << i) && (memProperties.memoryTypes[i].propertyFlags & properties) == properties)
		{
			return i;
		}
	}

	log "Error: no supported memory type found";
	return -1;
}

bool IsDepthFormat(format: VkFormat) {
    switch (format)
    {
        case (VkFormat.VK_FORMAT_D16_UNORM) continue;
        case (VkFormat.VK_FORMAT_X8_D24_UNORM_PACK32) continue;
        case (VkFormat.VK_FORMAT_D32_SFLOAT) continue;
        case (VkFormat.VK_FORMAT_D16_UNORM_S8_UINT) continue;
        case (VkFormat.VK_FORMAT_D24_UNORM_S8_UINT) continue;
        case (VkFormat.VK_FORMAT_D32_SFLOAT_S8_UINT) return true;
    }

    return false;
}

bool HasStencilComponent(format: VkFormat) {
    return format == VkFormat.VK_FORMAT_D32_SFLOAT_S8_UINT ||
	       format == VkFormat.VK_FORMAT_D24_UNORM_S8_UINT ||
           format == VkFormat.VK_FORMAT_D16_UNORM_S8_UINT ||
           format == VkFormat.VK_FORMAT_S8_UINT;
}

uint32 ImageAspectMask(format: VkFormat)
{
	aspectMask := VkImageAspectFlagBits.VK_IMAGE_ASPECT_COLOR_BIT;
	if (IsDepthFormat(format))
	{
		aspectMask = VkImageAspectFlagBits.VK_IMAGE_ASPECT_DEPTH_BIT;
		if (HasStencilComponent(format))
			aspectMask |= VkImageAspectFlagBits.VK_IMAGE_ASPECT_STENCIL_BIT;
	}
	return aspectMask;
}

VkImageSubresourceLayers ImageSubresourceLayers(image: Image, subresource: ImageSubresource)
{
	layers := VkImageSubresourceLayers();
	layers.aspectMask = ImageAspectMask(image.desc.format as VkFormat);
	layers.mipLevel = subresource.baseMip;
	layers.baseArrayLayer = subresource.baseLayer;
	layers.layerCount = subresource.layerCount;
	return layers;
}

uint32 GPUMemoryFlagsToVk(memory: GPUMemoryFlags)
{
	vk := uint32(0);
	if (memory & GPUMemoryFlags.GPU)      vk |= VkMemoryPropertyFlagBits.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT;
	if (memory & GPUMemoryFlags.Shared)   vk |= VkMemoryPropertyFlagBits.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT;
	if (memory & GPUMemoryFlags.Coherent) vk |= VkMemoryPropertyFlagBits.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
	if (memory & GPUMemoryFlags.Cached)   vk |= VkMemoryPropertyFlagBits.VK_MEMORY_PROPERTY_HOST_CACHED_BIT;
	if (memory & GPUMemoryFlags.GPULazy)  vk |= VkMemoryPropertyFlagBits.VK_MEMORY_PROPERTY_LAZILY_ALLOCATED_BIT;
	return vk;
}

GPUMemory VulkanAllocateMemory(device: *GPUDevice, desc: GPUMemoryDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;

	allocInfo := VkMemoryAllocateInfo();
	allocInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
	allocInfo.allocationSize = desc.size;
	allocInfo.memoryTypeIndex = FindMemoryType(
		vulkanDevice.physicalDevice,
		desc.requirements.flags,
		GPUMemoryFlagsToVk(desc.flags)
	);

	addressFlagsInfo := VkMemoryAllocateFlagsInfo();
	addressFlagsInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO;
	addressFlagsInfo.flags = VkMemoryAllocateFlagBits.VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT;
	allocInfo.pNext = addressFlagsInfo@;

	vkMemory: *VkDeviceMemory_T = null;
	VulkanCheck(
		vkAllocateMemory(vulkanDevice.device, allocInfo@, null, vkMemory@),
		"Error allocating Vulkan block memory"
	);

	memory := GPUMemory();
	memory.handle = vkMemory;
	return memory;
}

VulkanFreeMemory(device: *GPUDevice, memory: GPUMemory)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkFreeMemory(vulkanDevice.device, memory.handle as *VkDeviceMemory_T, null);
	delete memory;
}

*byte VulkanMapMemory(device: *GPUDevice, memory: GPUMemory)
{
	vulkanDevice := device.handle as *VulkanDevice;
	mappedPtr: *void = null;
	vkMapMemory(vulkanDevice.device, memory.handle as *VkDeviceMemory_T, 0, uint64(-1), 0, mappedPtr@);
	return mappedPtr as *byte;
}

VulkanUnmapMemory(device: *GPUDevice, memory: GPUMemory)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkUnmapMemory(vulkanDevice.device, memory.handle as *VkDeviceMemory_T);
}

VkMappedMemoryRange VulkanMappedRange(memory: GPUMemory, offset: uint64, size: uint64)
{
	range := VkMappedMemoryRange();
	range.sType = VkStructureType.VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE;
	range.memory = memory.handle as *VkDeviceMemory_T;
	range.offset = offset;
	range.size = size;
	return range;
}

VulkanFlushMemory(device: *GPUDevice, memory: GPUMemory, offset: uint64, size: uint64)
{
	vulkanDevice := device.handle as *VulkanDevice;
	range := VulkanMappedRange(memory, offset, size);
	vkFlushMappedMemoryRanges(vulkanDevice.device, 1, range@);
}

VulkanInvalidateMemory(device: *GPUDevice, memory: GPUMemory, offset: uint64, size: uint64)
{
	vulkanDevice := device.handle as *VulkanDevice;
	range := VulkanMappedRange(memory, offset, size);
	vkInvalidateMappedMemoryRanges(vulkanDevice.device, 1, range@);
}

Buffer VulkanCreateBuffer(device: *GPUDevice, desc: BufferDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;

	createInfo := VkBufferCreateInfo();
	createInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
	createInfo.usage = (desc.usage as uint32) |
					   VkBufferUsageFlagBits.VK_BUFFER_USAGE_TRANSFER_SRC_BIT |
					   VkBufferUsageFlagBits.VK_BUFFER_USAGE_TRANSFER_DST_BIT |
					   VkBufferUsageFlagBits.VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT;
	createInfo.size = desc.size;
	createInfo.sharingMode = VkSharingMode.VK_SHARING_MODE_EXCLUSIVE;

	buffer := Buffer();
	buffer.handle = CreateVkBuffer(vulkanDevice.device, createInfo);
	buffer.desc = desc;
	return buffer;
}

VulkanDestroyBuffer(device: *GPUDevice, buffer: Buffer)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDestroyBuffer(vulkanDevice.device, buffer.handle as *VkBuffer_T, null);
	delete buffer;
}

GPUMemoryRequirements VulkanGetBufferMemoryRequirements(device: *GPUDevice, buffer: Buffer)
{
	vulkanDevice := device.handle as *VulkanDevice;

	memoryRequirements := VkMemoryRequirements();
	vkGetBufferMemoryRequirements(vulkanDevice.device, buffer.handle as *VkBuffer_T, memoryRequirements@);

	requirements := GPUMemoryRequirements();
	requirements.size = memoryRequirements.size;
	requirements.alignment = memoryRequirements.alignment;
	requirements.flags = memoryRequirements.memoryTypeBits;
	return requirements;
}

VulkanBindBufferMemory(device: *GPUDevice, buffer: Buffer, memory: GPUMemory, offset: uint64)
{
	vulkanDevice := device.handle as *VulkanDevice;
	VulkanCheck(
		vkBindBufferMemory(vulkanDevice.device, buffer.handle as *VkBuffer_T, memory.handle as *VkDeviceMemory_T, offset),
		"Error binding buffer memory"
	);
}

GPUAddress VulkanGetBufferAddress(device: *GPUDevice, buffer: Buffer)
{
	vulkanDevice := device.handle as *VulkanDevice;

	info := VkBufferDeviceAddressInfo();
	info.sType = VkStructureType.VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO;
	info.buffer = buffer.handle as *VkBuffer_T;

	address := GPUAddress();
	address.ptr = vkGetBufferDeviceAddress(vulkanDevice.device, info@);
	return address;
}

Image VulkanCreateImage(device: *GPUDevice, desc: ImageDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;

	createInfo := VkImageCreateInfo();
	createInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
	createInfo.imageType = VkImageType.VK_IMAGE_TYPE_2D;
	if (desc.type == ImageType.Image1D) createInfo.imageType = VkImageType.VK_IMAGE_TYPE_1D;
	if (desc.type == ImageType.Image3D) createInfo.imageType = VkImageType.VK_IMAGE_TYPE_3D;
	if (desc.type == ImageType.Cube) createInfo.flags = VkImageCreateFlagBits.VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT;

	createInfo.format = desc.format as VkFormat;
	createInfo.extent.width = desc.width;
	createInfo.extent.height = desc.height;
	createInfo.extent.depth = desc.depth;
	createInfo.mipLevels = desc.mipLevels;
	createInfo.arrayLayers = desc.layerCount;
	createInfo.samples = desc.samples as VkSampleCountFlagBits;
	createInfo.tiling = VkImageTiling.VK_IMAGE_TILING_OPTIMAL;
	createInfo.usage = (desc.usage as uint32) |
					   VkImageUsageFlagBits.VK_IMAGE_USAGE_TRANSFER_SRC_BIT |
					   VkImageUsageFlagBits.VK_IMAGE_USAGE_TRANSFER_DST_BIT;
	createInfo.sharingMode = VkSharingMode.VK_SHARING_MODE_EXCLUSIVE;
	createInfo.initialLayout = VkImageLayout.VK_IMAGE_LAYOUT_UNDEFINED;

	image := Image();
	image.handle = CreateVkImage(vulkanDevice.device, createInfo);
	image.desc = desc;
	return image;
}

VulkanDestroyImage(device: *GPUDevice, image: Image)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDestroyImage(vulkanDevice.device, image.handle as *VkImage_T, null);
	delete image;
}

GPUMemoryRequirements VulkanGetImageMemoryRequirements(device: *GPUDevice, image: Image)
{
	vulkanDevice := device.handle as *VulkanDevice;

	memoryRequirements := VkMemoryRequirements();
	vkGetImageMemoryRequirements(vulkanDevice.device, image.handle as *VkImage_T, memoryRequirements@);

	requirements := GPUMemoryRequirements();
	requirements.size = memoryRequirements.size;
	requirements.alignment = memoryRequirements.alignment;
	requirements.flags = memoryRequirements.memoryTypeBits;
	return requirements;
}

VulkanBindImageMemory(device: *GPUDevice, image: Image, memory: GPUMemory, offset: uint64)
{
	vulkanDevice := device.handle as *VulkanDevice;
	VulkanCheck(
		vkBindImageMemory(vulkanDevice.device, image.handle as *VkImage_T, memory.handle as *VkDeviceMemory_T, offset),
		"Error binding image memory"
	);
}

ImageView VulkanCreateImageView(device: *GPUDevice, desc: ImageViewDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;

	viewCreateInfo := VkImageViewCreateInfo();
	viewCreateInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
	viewCreateInfo.image = desc.image.handle as *VkImage_T;
	viewCreateInfo.viewType = imageViewTypesTable[desc.type];
	viewCreateInfo.format = desc.format as VkFormat;

	viewCreateInfo.subresourceRange.aspectMask = desc.aspect as uint32;
	viewCreateInfo.subresourceRange.baseMipLevel = desc.subresource.baseMip;
	viewCreateInfo.subresourceRange.levelCount = desc.subresource.mipCount;
	viewCreateInfo.subresourceRange.baseArrayLayer = desc.subresource.baseLayer;
	viewCreateInfo.subresourceRange.layerCount = desc.subresource.layerCount;

	view := ImageView();
	view.handle = CreateVkImageView(vulkanDevice.device, viewCreateInfo);
	view.desc = desc;
	return view;
}

VulkanDestroyImageView(device: *GPUDevice, view: ImageView)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDestroyImageView(vulkanDevice.device, view.handle as *VkImageView_T, null);
	delete view;
}

Sampler VulkanCreateSampler(device: *GPUDevice, desc: SamplerDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;

	samplerInfo := VkSamplerCreateInfo();
	samplerInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO;
	samplerInfo.magFilter = desc.magFilter as VkFilter;
	samplerInfo.minFilter = desc.minFilter as VkFilter;
	samplerInfo.mipmapMode = desc.mipFilter as VkSamplerMipmapMode;
	samplerInfo.addressModeU = desc.addressU as VkSamplerAddressMode;
	samplerInfo.addressModeV = desc.addressV as VkSamplerAddressMode;
	samplerInfo.addressModeW = desc.addressW as VkSamplerAddressMode;
	samplerInfo.mipLodBias = desc.mipLodBias;
	samplerInfo.anisotropyEnable = (desc.maxAnisotropy > float32(1.0)) as uint32;
	samplerInfo.maxAnisotropy = desc.maxAnisotropy;
	samplerInfo.compareEnable = desc.compareEnable as uint32;
	samplerInfo.compareOp = desc.compareOp as VkCompareOp;
	samplerInfo.minLod = desc.minLod;
	samplerInfo.maxLod = desc.maxLod;
	samplerInfo.borderColor = borderColorTable[desc.borderColor];

	vkSampler: *VkSampler_T = null;
	VulkanCheck(
		vkCreateSampler(vulkanDevice.device, samplerInfo@, null, vkSampler@),
		"Error creating Vulkan sampler"
	);

	sampler := Sampler();
	sampler.handle = vkSampler;
	return sampler;
}

VulkanDestroySampler(device: *GPUDevice, sampler: Sampler)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDestroySampler(vulkanDevice.device, sampler.handle as *VkSampler_T, null);
	delete sampler;
}

Fence VulkanCreateFence(device: *GPUDevice, initialValue: uint64)
{
	vulkanDevice := device.handle as *VulkanDevice;

	typeInfo := VkSemaphoreTypeCreateInfo();
	typeInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SEMAPHORE_TYPE_CREATE_INFO;
	typeInfo.semaphoreType = VkSemaphoreType.VK_SEMAPHORE_TYPE_TIMELINE;
	typeInfo.initialValue = initialValue;

	createInfo := VkSemaphoreCreateInfo();
	createInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO;
	createInfo.pNext = typeInfo@;

	semaphore: *VkSemaphore_T = null;
	VulkanCheck(
		vkCreateSemaphore(vulkanDevice.device, createInfo@, null, semaphore@),
		"Error creating Vulkan timeline semaphore"
	);

	fence := Fence();
	fence.handle = semaphore;
	return fence;
}

VulkanDestroyFence(device: *GPUDevice, fence: Fence)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDestroySemaphore(vulkanDevice.device, fence.handle as *VkSemaphore_T, null);
	delete fence;
}

uint64 VulkanGetFenceValue(device: *GPUDevice, fence: Fence)
{
	vulkanDevice := device.handle as *VulkanDevice;

	value := uint64(0);
	VulkanCheck(
		vkGetSemaphoreCounterValue(vulkanDevice.device, fence.handle as *VkSemaphore_T, value@),
		"Error reading Vulkan timeline"
	);
	return value;
}

bool VulkanWaitFence(device: *GPUDevice, fence: Fence, value: uint64, timeout: uint64)
{
	vulkanDevice := device.handle as *VulkanDevice;
	semaphore := fence.handle as *VkSemaphore_T;

	waitInfo := VkSemaphoreWaitInfo();
	waitInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SEMAPHORE_WAIT_INFO;
	waitInfo.semaphoreCount = 1;
	waitInfo.pSemaphores = semaphore@;
	waitInfo.pValues = value@;

	result := vkWaitSemaphores(vulkanDevice.device, waitInfo@, timeout);
	if (result == VkResult.VK_TIMEOUT) return false;
	return VulkanCheck(result, "Error waiting on Vulkan timeline");
}

VulkanSignalFence(device: *GPUDevice, fence: Fence, value: uint64)
{
	vulkanDevice := device.handle as *VulkanDevice;

	signalInfo := VkSemaphoreSignalInfo();
	signalInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SEMAPHORE_SIGNAL_INFO;
	signalInfo.semaphore = fence.handle as *VkSemaphore_T;
	signalInfo.value = value;

	VulkanCheck(vkSignalSemaphore(vulkanDevice.device, signalInfo@), "Error signaling Vulkan timeline");
}

VulkanQueueWaitIdle(queue: GPUQueue)
{
	vulkanQueue := queue.handle as *VulkanQueue;
	VulkanCheck(vkQueueWaitIdle(vulkanQueue.queue), "Error waiting for Vulkan queue");
}

VkSemaphoreSubmitInfo SemaphoreSubmitInfo(semaphore: *VkSemaphore_T, value: uint64, stages: uint64)
{
	info := VkSemaphoreSubmitInfo();
	info.sType = VkStructureType.VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO;
	info.semaphore = semaphore;
	info.value = value;
	info.stageMask = stages;
	return info;
}

VulkanQueueSubmit(queue: GPUQueue, desc: SubmitDesc)
{
	vulkanQueue := queue.handle as *VulkanQueue;

	vulkanSwapchain: *VulkanSwapchain = null;
	swapchainCount := uint32(0);
	if (desc.swapchain)
	{
		vulkanSwapchain = desc.swapchain.handle as *VulkanSwapchain;
		swapchainCount = 1;
	}

	waitCount := desc.waits.count + swapchainCount;
	signalCount := desc.signals.count + swapchainCount;
	commandCount := desc.commands.count;

	waits := Allocator<VkSemaphoreSubmitInfo>();
	signals := Allocator<VkSemaphoreSubmitInfo>();
	commandInfos := Allocator<VkCommandBufferSubmitInfo>();
	waits.Alloc(waitCount);
	signals.Alloc(signalCount);
	commandInfos.Alloc(commandCount);
	defer waits.Dealloc(waitCount);
	defer signals.Dealloc(signalCount);
	defer commandInfos.Dealloc(commandCount);

	for (i .. desc.waits.count)
	{
		wait := desc.waits[i];
		waits[i]~ = SemaphoreSubmitInfo(wait.fence.handle as *VkSemaphore_T, wait.value, wait.stages as uint64);
	}

	for (i .. desc.signals.count)
	{
		signal := desc.signals[i];
		signals[i]~ = SemaphoreSubmitInfo(signal.fence.handle as *VkSemaphore_T, signal.value, VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT);
	}

	if (vulkanSwapchain)
	{
		acquireSemaphore := vulkanSwapchain.acquireSemaphores[vulkanSwapchain.acquireIndex]~;
		presentSemaphore := vulkanSwapchain.presentSemaphores[vulkanSwapchain.currentImage]~;
		acquireStages := VK_PIPELINE_STAGE_2_COLOR_ATTACHMENT_OUTPUT_BIT | VK_PIPELINE_STAGE_2_ALL_TRANSFER_BIT;

		waits[desc.waits.count]~ = SemaphoreSubmitInfo(acquireSemaphore, 0, acquireStages);
		signals[desc.signals.count]~ = SemaphoreSubmitInfo(presentSemaphore, 0, VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT);
	}

	for (i .. commandCount)
	{
		vulkanCommands := desc.commands[i].handle as *VulkanCommands;
		commandInfos[i]~ = VkCommandBufferSubmitInfo();
		commandInfos[i].sType = VkStructureType.VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO;
		commandInfos[i].commandBuffer = vulkanCommands.commandBuffer;
	}

	submitInfo := VkSubmitInfo2();
	submitInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SUBMIT_INFO_2;
	submitInfo.waitSemaphoreInfoCount = waitCount;
	submitInfo.pWaitSemaphoreInfos = waits[0];
	submitInfo.commandBufferInfoCount = commandCount;
	submitInfo.pCommandBufferInfos = commandInfos[0];
	submitInfo.signalSemaphoreInfoCount = signalCount;
	submitInfo.pSignalSemaphoreInfos = signals[0];

	VulkanCheck(vkQueueSubmit2(vulkanQueue.queue, 1, submitInfo@, null), "Error submitting to Vulkan queue");
}

RHIError VulkanQueuePresent(queue: GPUQueue, swapchain: Swapchain)
{
	vulkanQueue := queue.handle as *VulkanQueue;
	vulkanSwapchain := swapchain.handle as *VulkanSwapchain;
	presentSemaphore := vulkanSwapchain.presentSemaphores[vulkanSwapchain.currentImage]~;

	presentInfo := VkPresentInfoKHR();
	presentInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_PRESENT_INFO_KHR;
	presentInfo.waitSemaphoreCount = 1;
	presentInfo.pWaitSemaphores = presentSemaphore@;
	presentInfo.swapchainCount = 1;
	presentInfo.pSwapchains = vulkanSwapchain.swapchain@;
	presentInfo.pImageIndices = vulkanSwapchain.currentImage@;

	result := vkQueuePresentKHR(vulkanQueue.queue, presentInfo@);
	vulkanSwapchain.acquireIndex = (vulkanSwapchain.acquireIndex + 1) % vulkanSwapchain.imageCount;
	return VkResultToRHIError(result);
}

Commands VulkanCreateCommands(device: *GPUDevice, desc: CommandsDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanCommands := new VulkanCommands();
	vulkanCommands.queueFamilies = vulkanDevice.queueFamilies@;

	commandPoolInfo := VkCommandPoolCreateInfo();
	commandPoolInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
	commandPoolInfo.flags = VkCommandPoolCreateFlagBits.VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
	commandPoolInfo.queueFamilyIndex = vulkanDevice.queueFamilies.familyIndices[desc.queue as uint32];

	VulkanCheck(
		vkCreateCommandPool(vulkanDevice.device, commandPoolInfo@, null, vulkanCommands.commandPool@),
		"Error creating command pool"
	);

	commandBufferAllocateInfo := VkCommandBufferAllocateInfo();
	commandBufferAllocateInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
	commandBufferAllocateInfo.commandPool = vulkanCommands.commandPool;
	commandBufferAllocateInfo.commandBufferCount = 1;
	commandBufferAllocateInfo.level = VkCommandBufferLevel.VK_COMMAND_BUFFER_LEVEL_PRIMARY;

	VulkanCheck(
		vkAllocateCommandBuffers(vulkanDevice.device, commandBufferAllocateInfo@, vulkanCommands.commandBuffer@),
		"Error allocating command buffer"
	);

	commands := Commands();
	commands.handle = vulkanCommands;
	commands.queue = desc.queue;

	commands.Begin = VulkanCommandsBegin;
	commands.End = VulkanCommandsEnd;
	commands.Barrier = VulkanCommandsBarrier;
	commands.BeginRendering = VulkanCommandsBeginRendering;
	commands.EndRendering = VulkanCommandsEndRendering;

	commands.BindGraphicsPipeline = VulkanCommandsBindGraphicsPipeline;
	commands.BindComputePipeline = VulkanCommandsBindComputePipeline;
	commands.BindGraphicsBindingSet = VulkanCommandsBindGraphicsBindingSet;
	commands.BindComputeBindingSet = VulkanCommandsBindComputeBindingSet;
	commands.BindGraphicsDescriptorTable = VulkanCommandsBindGraphicsDescriptorTable;
	commands.BindComputeDescriptorTable = VulkanCommandsBindComputeDescriptorTable;
	commands.GraphicsPushConstants = VulkanCommandsGraphicsPushConstants;
	commands.ComputePushConstants = VulkanCommandsComputePushConstants;
	commands.SetViewport = VulkanCommandsSetViewport;
	commands.SetScissor = VulkanCommandsSetScissor;
	commands.SetCullMode = VulkanCommandsSetCullMode;
	commands.SetStencilReference = VulkanCommandsSetStencilReference;
	commands.SetBlendConstants = VulkanCommandsSetBlendConstants;

	commands.BindVertexBuffers = VulkanCommandsBindVertexBuffers;
	commands.BindIndexBuffer = VulkanCommandsBindIndexBuffer;
	commands.Draw = VulkanCommandsDraw;
	commands.DrawIndexed = VulkanCommandsDrawIndexed;
	commands.DrawIndirect = VulkanCommandsDrawIndirect;
	commands.DrawIndexedIndirect = VulkanCommandsDrawIndexedIndirect;
	commands.DrawIndirectCount = VulkanCommandsDrawIndirectCount;
	commands.DrawIndexedIndirectCount = VulkanCommandsDrawIndexedIndirectCount;
	commands.Dispatch = VulkanCommandsDispatch;
	commands.DispatchIndirect = VulkanCommandsDispatchIndirect;

	commands.CopyBuffer = VulkanCommandsCopyBuffer;
	commands.CopyImage = VulkanCommandsCopyImage;
	commands.CopyBufferToImage = VulkanCommandsCopyBufferToImage;
	commands.CopyImageToBuffer = VulkanCommandsCopyImageToBuffer;
	commands.BlitImage = VulkanCommandsBlitImage;
	commands.ResolveImage = VulkanCommandsResolveImage;
	commands.UpdateBuffer = VulkanCommandsUpdateBuffer;
	commands.FillBuffer = VulkanCommandsFillBuffer;
	commands.ClearColorImage = VulkanCommandsClearColorImage;
	commands.ClearDepthStencilImage = VulkanCommandsClearDepthStencilImage;

	return commands;
}

VulkanDestroyCommands(device: *GPUDevice, commands: Commands)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanCommands := commands.handle as *VulkanCommands;

	vkFreeCommandBuffers(vulkanDevice.device, vulkanCommands.commandPool, 1, vulkanCommands.commandBuffer@);
	vkDestroyCommandPool(vulkanDevice.device, vulkanCommands.commandPool, null);
	delete vulkanCommands;
	delete commands;
}

VulkanResetCommands(device: *GPUDevice, commands: Commands)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	VulkanCheck(vkResetCommandBuffer(vulkanCommands.commandBuffer, 0), "Error resetting command buffer");
}

VulkanCommandsBegin(commands: Commands)
{
	vulkanCommands := commands.handle as *VulkanCommands;

	beginInfo := VkCommandBufferBeginInfo();
	beginInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
	beginInfo.flags = VkCommandBufferUsageFlagBits.VK_COMMAND_BUFFER_USAGE_SIMULTANEOUS_USE_BIT;
	VulkanCheck(
		vkBeginCommandBuffer(vulkanCommands.commandBuffer, beginInfo@),
		"Error beginning Vulkan command buffer recording"
	);
}

VulkanCommandsEnd(commands: Commands)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkEndCommandBuffer(vulkanCommands.commandBuffer);
}

VkRenderingAttachmentInfo RenderingAttachmentToVk(attachment: RenderingAttachment, layout: VkImageLayout, depthStencil: bool)
{
	info := VkRenderingAttachmentInfo();
	info.sType = VkStructureType.VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO;
	info.imageView = attachment.view.handle as *VkImageView_T;
	info.imageLayout = layout;
	info.loadOp = attachment.load as VkAttachmentLoadOp;
	info.storeOp = attachment.store as VkAttachmentStoreOp;

	if (depthStencil)
	{
		clearDepthStencil := VkClearDepthStencilValue();
		clearDepthStencil.depth = attachment.clear.depth;
		clearDepthStencil.stencil = attachment.clear.stencil;
		info.clearValue.value.depthStencil = clearDepthStencil;
	}
	else
	{
		info.clearValue.value.color = attachment.clear.color;
	}

	return info;
}

VulkanCommandsBeginRendering(commands: Commands, desc: RenderingDesc)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	colorLayout := VkImageLayout.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
	depthLayout := VkImageLayout.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL;

	colorCount := desc.colors.count;
	colors := Allocator<VkRenderingAttachmentInfo>();
	colors.Alloc(colorCount);
	defer colors.Dealloc(colorCount);
	for (i .. colorCount) colors[i]~ = RenderingAttachmentToVk(desc.colors[i], colorLayout, false);

	depth := RenderingAttachmentToVk(desc.depth, depthLayout, true);
	stencil := RenderingAttachmentToVk(desc.stencil, depthLayout, true);

	renderingInfo := VkRenderingInfo();
	renderingInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_RENDERING_INFO;
	renderingInfo.renderArea.offset.x = desc.area.x;
	renderingInfo.renderArea.offset.y = desc.area.y;
	renderingInfo.renderArea.extent.width = desc.area.width;
	renderingInfo.renderArea.extent.height = desc.area.height;
	renderingInfo.layerCount = 1;
	renderingInfo.colorAttachmentCount = colorCount;
	renderingInfo.pColorAttachments = colors[0];
	if (desc.depth.view.handle) renderingInfo.pDepthAttachment = depth@;
	if (desc.stencil.view.handle) renderingInfo.pStencilAttachment = stencil@;

	vkCmdBeginRendering(vulkanCommands.commandBuffer, renderingInfo@);
}

VulkanCommandsEndRendering(commands: Commands)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdEndRendering(vulkanCommands.commandBuffer);
}

VulkanCommandsBarrier(commands: Commands, desc: BarrierDesc)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	families := vulkanCommands.queueFamilies;

	memoryCount := desc.memory.count;
	bufferCount := desc.buffers.count;
	imageCount := desc.images.count;

	memoryBarriers := Allocator<VkMemoryBarrier2>();
	bufferBarriers := Allocator<VkBufferMemoryBarrier2>();
	imageBarriers := Allocator<VkImageMemoryBarrier2>();
	memoryBarriers.Alloc(memoryCount);
	bufferBarriers.Alloc(bufferCount);
	imageBarriers.Alloc(imageCount);
	defer memoryBarriers.Dealloc(memoryCount);
	defer bufferBarriers.Dealloc(bufferCount);
	defer imageBarriers.Dealloc(imageCount);

	for (i .. memoryCount) memoryBarriers[i]~ = MemoryBarrierToVk(desc.memory[i]);
	for (i .. bufferCount) bufferBarriers[i]~ = BufferBarrierToVk(desc.buffers[i], families);
	for (i .. imageCount) imageBarriers[i]~ = ImageBarrierToVk(desc.images[i], families);

	dependencyInfo := VkDependencyInfo();
	dependencyInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_DEPENDENCY_INFO;
	dependencyInfo.memoryBarrierCount = memoryCount;
	dependencyInfo.pMemoryBarriers = memoryBarriers[0];
	dependencyInfo.bufferMemoryBarrierCount = bufferCount;
	dependencyInfo.pBufferMemoryBarriers = bufferBarriers[0];
	dependencyInfo.imageMemoryBarrierCount = imageCount;
	dependencyInfo.pImageMemoryBarriers = imageBarriers[0];

	vkCmdPipelineBarrier2(vulkanCommands.commandBuffer, dependencyInfo@);
}

VulkanCommandsBindGraphicsPipeline(commands: Commands, pipeline: GraphicsPipeline)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdBindPipeline(vulkanCommands.commandBuffer, VkPipelineBindPoint.VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline.handle as *VkPipeline_T);
}

VulkanCommandsBindComputePipeline(commands: Commands, pipeline: ComputePipeline)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdBindPipeline(vulkanCommands.commandBuffer, VkPipelineBindPoint.VK_PIPELINE_BIND_POINT_COMPUTE, pipeline.handle as *VkPipeline_T);
}

VulkanBindDescriptorSet(commands: Commands, bindPoint: VkPipelineBindPoint, layout: PipelineLayout,
						set: *VkDescriptorSet_T, setIndex: uint32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vulkanLayout := layout.handle as *VulkanPipelineLayout;
	vkCmdBindDescriptorSets(vulkanCommands.commandBuffer, bindPoint, vulkanLayout.layout, setIndex, 1, set@, 0, null);
}

VulkanCommandsBindGraphicsBindingSet(commands: Commands, pipeline: GraphicsPipeline, set: BindingSet, setIndex: uint32)
{
	VulkanBindDescriptorSet(commands, VkPipelineBindPoint.VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline.layout,
							set.handle as *VkDescriptorSet_T, setIndex);
}

VulkanCommandsBindComputeBindingSet(commands: Commands, pipeline: ComputePipeline, set: BindingSet, setIndex: uint32)
{
	VulkanBindDescriptorSet(commands, VkPipelineBindPoint.VK_PIPELINE_BIND_POINT_COMPUTE, pipeline.layout,
							set.handle as *VkDescriptorSet_T, setIndex);
}

VulkanCommandsBindGraphicsDescriptorTable(commands: Commands, pipeline: GraphicsPipeline, table: DescriptorTable, setIndex: uint32)
{
	vulkanTable := table.handle as *VulkanDescriptorTable;
	VulkanBindDescriptorSet(commands, VkPipelineBindPoint.VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline.layout,
							vulkanTable.set, setIndex);
}

VulkanCommandsBindComputeDescriptorTable(commands: Commands, pipeline: ComputePipeline, table: DescriptorTable, setIndex: uint32)
{
	vulkanTable := table.handle as *VulkanDescriptorTable;
	VulkanBindDescriptorSet(commands, VkPipelineBindPoint.VK_PIPELINE_BIND_POINT_COMPUTE, pipeline.layout,
							vulkanTable.set, setIndex);
}

VulkanPushConstants(commands: Commands, layout: PipelineLayout, data: *byte, size: uint32, offset: uint32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vulkanLayout := layout.handle as *VulkanPipelineLayout;
	vkCmdPushConstants(vulkanCommands.commandBuffer, vulkanLayout.layout, vulkanLayout.pushConstantStages, offset, size, data);
}

VulkanCommandsGraphicsPushConstants(commands: Commands, pipeline: GraphicsPipeline, data: *byte, size: uint32, offset: uint32)
{
	VulkanPushConstants(commands, pipeline.layout, data, size, offset);
}

VulkanCommandsComputePushConstants(commands: Commands, pipeline: ComputePipeline, data: *byte, size: uint32, offset: uint32)
{
	VulkanPushConstants(commands, pipeline.layout, data, size, offset);
}

VulkanCommandsSetViewport(commands: Commands, viewport: Viewport)
{
	vulkanCommands := commands.handle as *VulkanCommands;

	vkViewport := VkViewport();
	vkViewport.x = viewport.x;
	vkViewport.y = viewport.y;
	vkViewport.width = viewport.width;
	vkViewport.height = viewport.height;
	vkViewport.minDepth = viewport.minDepth;
	vkViewport.maxDepth = viewport.maxDepth;
	vkCmdSetViewport(vulkanCommands.commandBuffer, 0, 1, vkViewport@);
}

VulkanCommandsSetScissor(commands: Commands, rect: Rect2D)
{
	vulkanCommands := commands.handle as *VulkanCommands;

	scissor := VkRect2D();
	scissor.offset.x = rect.x;
	scissor.offset.y = rect.y;
	scissor.extent.width = rect.width;
	scissor.extent.height = rect.height;
	vkCmdSetScissor(vulkanCommands.commandBuffer, 0, 1, scissor@);
}

VulkanCommandsSetCullMode(commands: Commands, cullMode: CullMode)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdSetCullMode(vulkanCommands.commandBuffer, cullMode as uint32);
}

VulkanCommandsSetStencilReference(commands: Commands, reference: uint32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdSetStencilReference(vulkanCommands.commandBuffer, VkStencilFaceFlagBits.VK_STENCIL_FACE_FRONT_AND_BACK, reference);
}

VulkanCommandsSetBlendConstants(commands: Commands, constants: [4]float32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdSetBlendConstants(vulkanCommands.commandBuffer, constants);
}

VulkanCommandsBindVertexBuffers(commands: Commands, firstBinding: uint32, bindings: Array<VertexBufferBinding>)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	count := bindings.count;

	buffers := Allocator<*VkBuffer_T>();
	offsets := Allocator<uint64>();
	buffers.Alloc(count);
	offsets.Alloc(count);
	defer buffers.Dealloc(count);
	defer offsets.Dealloc(count);

	for (i .. count)
	{
		buffers[i]~ = bindings[i].buffer.handle as *VkBuffer_T;
		offsets[i]~ = bindings[i].offset;
	}

	vkCmdBindVertexBuffers(vulkanCommands.commandBuffer, firstBinding, count, buffers[0], offsets[0]);
}

VulkanCommandsBindIndexBuffer(commands: Commands, buffer: Buffer, offset: uint64, indexType: IndexType)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdBindIndexBuffer(vulkanCommands.commandBuffer, buffer.handle as *VkBuffer_T, offset, indexType as VkIndexType);
}

VulkanCommandsDraw(commands: Commands, args: DrawArgs)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdDraw(vulkanCommands.commandBuffer, args.vertexCount, args.instanceCount, args.firstVertex, args.firstInstance);
}

VulkanCommandsDrawIndexed(commands: Commands, args: DrawIndexedArgs)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdDrawIndexed(vulkanCommands.commandBuffer, args.indexCount, args.instanceCount, args.firstIndex,
					 args.vertexOffset, args.firstInstance);
}

VulkanCommandsDrawIndirect(commands: Commands, buffer: Buffer, offset: uint64, drawCount: uint32, stride: uint32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdDrawIndirect(vulkanCommands.commandBuffer, buffer.handle as *VkBuffer_T, offset, drawCount, stride);
}

VulkanCommandsDrawIndexedIndirect(commands: Commands, buffer: Buffer, offset: uint64, drawCount: uint32, stride: uint32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdDrawIndexedIndirect(vulkanCommands.commandBuffer, buffer.handle as *VkBuffer_T, offset, drawCount, stride);
}

VulkanCommandsDrawIndirectCount(commands: Commands, buffer: Buffer, offset: uint64, countBuffer: Buffer,
								countOffset: uint64, maxDrawCount: uint32, stride: uint32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdDrawIndirectCount(vulkanCommands.commandBuffer, buffer.handle as *VkBuffer_T, offset,
						   countBuffer.handle as *VkBuffer_T, countOffset, maxDrawCount, stride);
}

VulkanCommandsDrawIndexedIndirectCount(commands: Commands, buffer: Buffer, offset: uint64, countBuffer: Buffer,
									   countOffset: uint64, maxDrawCount: uint32, stride: uint32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdDrawIndexedIndirectCount(vulkanCommands.commandBuffer, buffer.handle as *VkBuffer_T, offset,
								  countBuffer.handle as *VkBuffer_T, countOffset, maxDrawCount, stride);
}

VulkanCommandsDispatch(commands: Commands, x: uint32, y: uint32, z: uint32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdDispatch(vulkanCommands.commandBuffer, x, y, z);
}

VulkanCommandsDispatchIndirect(commands: Commands, buffer: Buffer, offset: uint64)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdDispatchIndirect(vulkanCommands.commandBuffer, buffer.handle as *VkBuffer_T, offset);
}

VulkanCommandsCopyBuffer(commands: Commands, src: Buffer, dst: Buffer, regions: Array<BufferCopyRegion>)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	count := regions.count;

	copies := Allocator<VkBufferCopy>();
	copies.Alloc(count);
	defer copies.Dealloc(count);

	for (i .. count)
	{
		region := regions[i];
		copies[i]~ = VkBufferCopy();
		copies[i].srcOffset = region.srcOffset;
		copies[i].dstOffset = region.dstOffset;
		copies[i].size = region.size;
	}

	vkCmdCopyBuffer(vulkanCommands.commandBuffer, src.handle as *VkBuffer_T, dst.handle as *VkBuffer_T, count, copies[0]);
}

VulkanCommandsUpdateBuffer(commands: Commands, buffer: Buffer, offset: uint64, data: *byte, size: uint64)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdUpdateBuffer(vulkanCommands.commandBuffer, buffer.handle as *VkBuffer_T, offset, size, data);
}

VulkanCommandsFillBuffer(commands: Commands, buffer: Buffer, offset: uint64, size: uint64, value: uint32)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	vkCmdFillBuffer(vulkanCommands.commandBuffer, buffer.handle as *VkBuffer_T, offset, size, value);
}

VkBufferImageCopy BufferImageCopyToVk(image: Image, region: BufferImageCopyRegion)
{
	copy := VkBufferImageCopy();
	copy.bufferOffset = region.bufferOffset;
	copy.bufferRowLength = region.bufferRowLength;
	copy.bufferImageHeight = region.bufferImageHeight;
	copy.imageSubresource = ImageSubresourceLayers(image, region.imageSubresource);
	copy.imageOffset.x = region.imageOffset[0];
	copy.imageOffset.y = region.imageOffset[1];
	copy.imageOffset.z = region.imageOffset[2];
	copy.imageExtent.width = region.imageExtent[0];
	copy.imageExtent.height = region.imageExtent[1];
	copy.imageExtent.depth = region.imageExtent[2];
	return copy;
}

VulkanCommandsCopyBufferToImage(commands: Commands, src: Buffer, dst: Image, regions: Array<BufferImageCopyRegion>)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	count := regions.count;

	copies := Allocator<VkBufferImageCopy>();
	copies.Alloc(count);
	defer copies.Dealloc(count);
	for (i .. count) copies[i]~ = BufferImageCopyToVk(dst, regions[i]);

	vkCmdCopyBufferToImage(vulkanCommands.commandBuffer, src.handle as *VkBuffer_T, dst.handle as *VkImage_T,
						   VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, count, copies[0]);
}

VulkanCommandsCopyImageToBuffer(commands: Commands, src: Image, dst: Buffer, regions: Array<BufferImageCopyRegion>)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	count := regions.count;

	copies := Allocator<VkBufferImageCopy>();
	copies.Alloc(count);
	defer copies.Dealloc(count);
	for (i .. count) copies[i]~ = BufferImageCopyToVk(src, regions[i]);

	vkCmdCopyImageToBuffer(vulkanCommands.commandBuffer, src.handle as *VkImage_T,
						   VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, dst.handle as *VkBuffer_T, count, copies[0]);
}

VkOffset3D Offset3D(offset: [3]int32)
{
	vkOffset := VkOffset3D();
	vkOffset.x = offset[0];
	vkOffset.y = offset[1];
	vkOffset.z = offset[2];
	return vkOffset;
}

VulkanCommandsCopyImage(commands: Commands, src: Image, dst: Image, regions: Array<ImageCopyRegion>)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	count := regions.count;

	copies := Allocator<VkImageCopy>();
	copies.Alloc(count);
	defer copies.Dealloc(count);

	for (i .. count)
	{
		region := regions[i];
		copy := copies[i];
		copy~ = VkImageCopy();
		copy.srcSubresource = ImageSubresourceLayers(src, region.srcSubresource);
		copy.srcOffset = Offset3D(region.srcOffset);
		copy.dstSubresource = ImageSubresourceLayers(dst, region.dstSubresource);
		copy.dstOffset = Offset3D(region.dstOffset);
		copy.extent.width = region.extent[0];
		copy.extent.height = region.extent[1];
		copy.extent.depth = region.extent[2];
	}

	vkCmdCopyImage(vulkanCommands.commandBuffer,
				   src.handle as *VkImage_T, VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
				   dst.handle as *VkImage_T, VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
				   count, copies[0]);
}

VulkanCommandsBlitImage(commands: Commands, src: Image, dst: Image, regions: Array<ImageBlitRegion>, filter: Filter)
{
	vulkanCommands := commands.handle as *VulkanCommands;
	count := regions.count;

	blits := Allocator<VkImageBlit>();
	blits.Alloc(count);
	defer blits.Dealloc(count);

	for (i .. count)
	{
		region := regions[i];
		blit := blits[i];
		blit~ = VkImageBlit();
		blit.srcSubresource = ImageSubresourceLayers(src, region.srcSubresource);
		blit.srcOffsets[0] = Offset3D(region.srcMin);
		blit.srcOffsets[1] = Offset3D(region.srcMax);
		blit.dstSubresource = ImageSubresourceLayers(dst, region.dstSubresource);
		blit.dstOffsets[0] = Offset3D(region.dstMin);
		blit.dstOffsets[1] = Offset3D(region.dstMax);
	}

	vkCmdBlitImage(vulkanCommands.commandBuffer,
				   src.handle as *VkImage_T, VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
				   dst.handle as *VkImage_T, VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
				   count, blits[0], filter as VkFilter);
}

VkMemoryBarrier2 MemoryBarrierToVk(barrier: MemoryBarrier)
{
	vkBarrier := VkMemoryBarrier2();
	vkBarrier.sType = VkStructureType.VK_STRUCTURE_TYPE_MEMORY_BARRIER_2;
	vkBarrier.srcStageMask = barrier.srcStages as uint64;
	vkBarrier.srcAccessMask = barrier.srcAccess as uint64;
	vkBarrier.dstStageMask = barrier.dstStages as uint64;
	vkBarrier.dstAccessMask = barrier.dstAccess as uint64;
	return vkBarrier;
}

VkBufferMemoryBarrier2 BufferBarrierToVk(barrier: BufferBarrier, families: *VulkanQueueFamilies)
{
	srcFamily := families.familyIndices[barrier.srcQueue as uint32];
	dstFamily := families.familyIndices[barrier.dstQueue as uint32];
	if (srcFamily == dstFamily)
	{
		srcFamily = VK_QUEUE_FAMILY_IGNORED;
		dstFamily = VK_QUEUE_FAMILY_IGNORED;
	}

	vkBarrier := VkBufferMemoryBarrier2();
	vkBarrier.sType = VkStructureType.VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER_2;
	vkBarrier.srcStageMask = barrier.srcStages as uint64;
	vkBarrier.srcAccessMask = barrier.srcAccess as uint64;
	vkBarrier.dstStageMask = barrier.dstStages as uint64;
	vkBarrier.dstAccessMask = barrier.dstAccess as uint64;
	vkBarrier.srcQueueFamilyIndex = srcFamily;
	vkBarrier.dstQueueFamilyIndex = dstFamily;
	vkBarrier.buffer = barrier.buffer.handle as *VkBuffer_T;
	vkBarrier.offset = barrier.offset;
	vkBarrier.size = barrier.size;
	return vkBarrier;
}

VkImageMemoryBarrier2 ImageBarrierToVk(barrier: ImageBarrier, families: *VulkanQueueFamilies)
{
	srcFamily := families.familyIndices[barrier.srcQueue as uint32];
	dstFamily := families.familyIndices[barrier.dstQueue as uint32];
	if (srcFamily == dstFamily)
	{
		srcFamily = VK_QUEUE_FAMILY_IGNORED;
		dstFamily = VK_QUEUE_FAMILY_IGNORED;
	}

	vkBarrier := VkImageMemoryBarrier2();
	vkBarrier.sType = VkStructureType.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2;
	vkBarrier.srcStageMask = barrier.srcStages as uint64;
	vkBarrier.srcAccessMask = barrier.srcAccess as uint64;
	vkBarrier.dstStageMask = barrier.dstStages as uint64;
	vkBarrier.dstAccessMask = barrier.dstAccess as uint64;
	vkBarrier.oldLayout = layoutTable[barrier.oldLayout];
	vkBarrier.newLayout = layoutTable[barrier.newLayout];
	vkBarrier.srcQueueFamilyIndex = srcFamily;
	vkBarrier.dstQueueFamilyIndex = dstFamily;
	vkBarrier.image = barrier.image.handle as *VkImage_T;
	vkBarrier.subresourceRange = ImageSubresourceRange(barrier.image, barrier.subresource);
	return vkBarrier;
}

VkImageSubresourceRange ImageSubresourceRange(image: Image, subresource: ImageSubresource)
{
	range := VkImageSubresourceRange();
	range.aspectMask = ImageAspectMask(image.desc.format as VkFormat);
	range.baseMipLevel = subresource.baseMip;
	range.levelCount = subresource.mipCount;
	range.baseArrayLayer = subresource.baseLayer;
	range.layerCount = subresource.layerCount;
	return range;
}

VulkanCommandsResolveImage(commands: Commands, src: Image, dst: Image, subresource: ImageSubresource)
{
	vulkanCommands := commands.handle as *VulkanCommands;

	resolve := VkImageResolve();
	resolve.srcSubresource = ImageSubresourceLayers(src, subresource);
	resolve.dstSubresource = ImageSubresourceLayers(dst, subresource);
	resolve.extent.width = src.desc.width >> subresource.baseMip;
	resolve.extent.height = src.desc.height >> subresource.baseMip;
	resolve.extent.depth = 1;

	vkCmdResolveImage(vulkanCommands.commandBuffer,
					  src.handle as *VkImage_T, VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
					  dst.handle as *VkImage_T, VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
					  1, resolve@);
}

VulkanCommandsClearColorImage(commands: Commands, image: Image, subresource: ImageSubresource, clear: ClearValue)
{
	vulkanCommands := commands.handle as *VulkanCommands;

	clearValue := VkClearValue();
	clearValue.value.color = clear.color;
	range := ImageSubresourceRange(image, subresource);

	vkCmdClearColorImage(vulkanCommands.commandBuffer, image.handle as *VkImage_T,
						 VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, clearValue.value.color@, 1, range@);
}

VulkanCommandsClearDepthStencilImage(commands: Commands, image: Image, subresource: ImageSubresource, clear: ClearValue)
{
	vulkanCommands := commands.handle as *VulkanCommands;

	depthStencil := VkClearDepthStencilValue();
	depthStencil.depth = clear.depth;
	depthStencil.stencil = clear.stencil;
	range := ImageSubresourceRange(image, subresource);

	vkCmdClearDepthStencilImage(vulkanCommands.commandBuffer, image.handle as *VkImage_T,
								VkImageLayout.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, depthStencil@, 1, range@);
}

RHIError VkResultToRHIError(result: VkResult)
{
	switch (result)
	{
		case (VkResult.VK_SUCCESS) return RHIError.None;
		case (VkResult.VK_SUBOPTIMAL_KHR) return RHIError.Suboptimal;
		case (VkResult.VK_ERROR_OUT_OF_DATE_KHR) return RHIError.OutOfDate;
		case (VkResult.VK_ERROR_SURFACE_LOST_KHR) return RHIError.SurfaceLost;
		case (VkResult.VK_ERROR_DEVICE_LOST) return RHIError.DeviceLost;
		case (VkResult.VK_TIMEOUT) return RHIError.Timeout;
		case (VkResult.VK_ERROR_OUT_OF_HOST_MEMORY) return RHIError.OutOfMemory;
		case (VkResult.VK_ERROR_OUT_OF_DEVICE_MEMORY) return RHIError.OutOfMemory;
	}

	return RHIError.Unknown;
}

Swapchain VulkanCreateSwapchain(device: *GPUDevice, desc: SwapchainDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanSwapchain := new VulkanSwapchain();
	vulkanSwapchain.device = vulkanDevice;

	if (!SDL.VulkanCreateSurface(desc.window as *SDL.Window, vulkanDevice.instance, null, vulkanSwapchain.surface@))
	{
		puts(SDL.GetError());
		log "Error creating Vulkan surface";
	}

	vulkanSwapchain.Create(desc, null);

	swapchain := Swapchain();
	swapchain.handle = vulkanSwapchain;
	swapchain.desc = desc;
	swapchain.desc.width = vulkanSwapchain.extent.width;
	swapchain.desc.height = vulkanSwapchain.extent.height;
	swapchain.desc.format = vulkanSwapchain.imageFormat as GPUFormat;
	swapchain.desc.imageCount = vulkanSwapchain.imageCount;

	swapchain.AcquireNextImage = VulkanSwapchainAcquireNextImage;
	swapchain.GetImage = VulkanSwapchainGetImage;
	swapchain.GetImageCount = VulkanSwapchainGetImageCount;
	swapchain.Resize = VulkanSwapchainResize;
	return swapchain;
}

VulkanDestroySwapchain(device: *GPUDevice, swapchain: Swapchain)
{
	vulkanSwapchain := swapchain.handle as *VulkanSwapchain;
	vulkanSwapchain.Destroy();
	delete vulkanSwapchain;
	delete swapchain;
}

RHIError VulkanSwapchainAcquireNextImage(swapchain: Swapchain, imageIndex: *uint32)
{
	vulkanSwapchain := swapchain.handle as *VulkanSwapchain;
	semaphore := vulkanSwapchain.acquireSemaphores[vulkanSwapchain.acquireIndex]~;

	result := vkAcquireNextImageKHR(
		vulkanSwapchain.device.device,
		vulkanSwapchain.swapchain,
		uint64(-1),
		semaphore,
		null,
		vulkanSwapchain.currentImage@
	);

	imageIndex~ = vulkanSwapchain.currentImage;
	return VkResultToRHIError(result);
}

Image VulkanSwapchainGetImage(swapchain: Swapchain, index: uint32)
{
	vulkanSwapchain := swapchain.handle as *VulkanSwapchain;

	image := Image();
	image.handle = vulkanSwapchain.images[index]~;
	image.desc.type = ImageType.Image2D;
	image.desc.format = vulkanSwapchain.imageFormat as GPUFormat;
	image.desc.usage = ImageUsageFlags.ColorAttachment | ImageUsageFlags.TransferDst;
	image.desc.width = vulkanSwapchain.extent.width;
	image.desc.height = vulkanSwapchain.extent.height;
	return image;
}

uint32 VulkanSwapchainGetImageCount(swapchain: Swapchain)
{
	vulkanSwapchain := swapchain.handle as *VulkanSwapchain;
	return vulkanSwapchain.imageCount;
}

VulkanSwapchainResize(swapchain: Swapchain, width: uint32, height: uint32)
{
	vulkanSwapchain := swapchain.handle as *VulkanSwapchain;
	device := vulkanSwapchain.device.device;
	vkDeviceWaitIdle(device);

	oldSwapchain := vulkanSwapchain.swapchain;
	vulkanSwapchain.ReleaseImages();

	swapchain.desc.width = width;
	swapchain.desc.height = height;
	vulkanSwapchain.Create(swapchain.desc, oldSwapchain);
	vkDestroySwapchainKHR(device, oldSwapchain, null);

	swapchain.desc.width = vulkanSwapchain.extent.width;
	swapchain.desc.height = vulkanSwapchain.extent.height;
	swapchain.desc.imageCount = vulkanSwapchain.imageCount;
}

Shader VulkanCreateShader(device: *GPUDevice, desc: ShaderDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;
	code := desc.code[0]@;
	codeSize := desc.code.count;

	reflectModule := SpvReflectShaderModule();
	result := spvReflectCreateShaderModule(codeSize, code, reflectModule@);
	if (result != SpvReflectResult.SPV_REFLECT_RESULT_SUCCESS)
	{
		log "Unable to create shader reflection module";
	}
	defer spvReflectDestroyShaderModule(reflectModule@);

	shader := Shader();
	shader.stage = reflectModule.shader_stage as ShaderStageFlags;

	nameLength := uint32(0);
	while (reflectModule.entry_point_name[nameLength]~) nameLength += 1;
	shader.reflection.entryPoint = string(nameLength, reflectModule.entry_point_name).Copy();

	for (i .. reflectModule.descriptor_binding_count)
	{
		reflBinding := reflectModule.descriptor_bindings[i];

		binding := ShaderBinding();
		binding.set = reflBinding.set;
		binding.slot = reflBinding.binding;
		binding.type = reflBinding.descriptor_type as BindingType;
		binding.count = 1;
		for (dimIndex .. reflBinding.array.dims_count)
		{
			binding.count *= reflBinding.array.dims[dimIndex];
		}
		shader.reflection.bindings.Add(binding);
	}

	for (i .. reflectModule.push_constant_block_count)
	{
		block := reflectModule.push_constant_blocks[i];

		range := PushConstantRange();
		range.stages = shader.stage;
		range.offset = block.offset;
		range.size = block.size;
		shader.reflection.pushConstants.Add(range);
	}

	createInfo := VkShaderModuleCreateInfo();
	createInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
	createInfo.codeSize = codeSize;
	createInfo.pCode = code as *uint32;

	shaderModule: *VkShaderModule_T = null;
	VulkanCheck(
		vkCreateShaderModule(vulkanDevice.device, createInfo@, null, shaderModule@),
		"Error creating Vulkan shader module"
	);

	shader.handle = shaderModule;
	return shader;
}

VulkanDestroyShader(device: *GPUDevice, shader: Shader)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDestroyShaderModule(vulkanDevice.device, shader.handle as *VkShaderModule_T, null);
	delete shader;
}

PipelineLayout VulkanCreatePipelineLayout(device: *GPUDevice, desc: PipelineLayoutDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;
	setCount := desc.bindingLayouts.count;
	rangeCount := desc.pushConstants.count;

	setLayouts := Allocator<*VkDescriptorSetLayout_T>();
	ranges := Allocator<VkPushConstantRange>();
	setLayouts.Alloc(setCount);
	ranges.Alloc(rangeCount);
	defer setLayouts.Dealloc(setCount);
	defer ranges.Dealloc(rangeCount);

	for (i .. setCount)
	{
		vulkanBindingLayout := desc.bindingLayouts[i].handle as *VulkanBindingLayout;
		setLayouts[i]~ = vulkanBindingLayout.layout;
	}

	vulkanLayout := new VulkanPipelineLayout();
	for (i .. rangeCount)
	{
		pushConstant := desc.pushConstants[i];
		ranges[i]~ = VkPushConstantRange();
		ranges[i].stageFlags = pushConstant.stages as uint32;
		ranges[i].offset = pushConstant.offset;
		ranges[i].size = pushConstant.size;
		vulkanLayout.pushConstantStages |= pushConstant.stages as uint32;
	}

	pipelineLayoutInfo := VkPipelineLayoutCreateInfo();
	pipelineLayoutInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
	pipelineLayoutInfo.setLayoutCount = setCount;
	pipelineLayoutInfo.pSetLayouts = setLayouts[0];
	pipelineLayoutInfo.pushConstantRangeCount = rangeCount;
	pipelineLayoutInfo.pPushConstantRanges = ranges[0];

	VulkanCheck(
		vkCreatePipelineLayout(vulkanDevice.device, pipelineLayoutInfo@, null, vulkanLayout.layout@),
		"Error creating Vulkan pipeline layout"
	);

	layout := PipelineLayout();
	layout.handle = vulkanLayout;
	return layout;
}

VkStencilOpState StencilOpStateToVk(stencilOp: StencilOpState)
{
	vkState := VkStencilOpState();
	vkState.failOp = stencilOp.failOp as VkStencilOp;
	vkState.passOp = stencilOp.passOp as VkStencilOp;
	vkState.depthFailOp = stencilOp.depthFailOp as VkStencilOp;
	vkState.compareOp = stencilOp.compareOp as VkCompareOp;
	vkState.compareMask = stencilOp.readMask;
	vkState.writeMask = stencilOp.writeMask;
	vkState.reference = stencilOp.reference;
	return vkState;
}

GraphicsPipeline VulkanCreateGraphicsPipeline(device: *GPUDevice, desc: GraphicsPipelineDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanLayout := desc.layout.handle as *VulkanPipelineLayout;

	shaderCount := desc.shaders.count;
	shaderStages := Allocator<VkPipelineShaderStageCreateInfo>();
	shaderStages.Alloc(shaderCount);
	defer shaderStages.Dealloc(shaderCount);
	for (i .. shaderCount)
	{
		shader := desc.shaders[i];
		shaderStages[i]~ = VkPipelineShaderStageCreateInfo();
		shaderStages[i].sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
		shaderStages[i].stage = shader.stage as uint32;
		shaderStages[i].module = shader.handle as *VkShaderModule_T;
		shaderStages[i].pName = shader.reflection.entryPoint[0];
	}

	bindingCount := desc.vertexBindings.count;
	attributeCount := desc.vertexAttributes.count;
	vertexBindings := Allocator<VkVertexInputBindingDescription>();
	vertexAttributes := Allocator<VkVertexInputAttributeDescription>();
	vertexBindings.Alloc(bindingCount);
	vertexAttributes.Alloc(attributeCount);
	defer vertexBindings.Dealloc(bindingCount);
	defer vertexAttributes.Dealloc(attributeCount);
	for (i .. bindingCount)
	{
		binding := desc.vertexBindings[i];
		vertexBindings[i]~ = VkVertexInputBindingDescription();
		vertexBindings[i].binding = binding.binding;
		vertexBindings[i].stride = binding.stride;
		vertexBindings[i].inputRate = binding.inputRate as VkVertexInputRate;
	}
	for (i .. attributeCount)
	{
		attribute := desc.vertexAttributes[i];
		vertexAttributes[i]~ = VkVertexInputAttributeDescription();
		vertexAttributes[i].location = attribute.location;
		vertexAttributes[i].binding = attribute.binding;
		vertexAttributes[i].format = attribute.format as VkFormat;
		vertexAttributes[i].offset = attribute.offset;
	}

	vertexInput := VkPipelineVertexInputStateCreateInfo();
	vertexInput.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO;
	vertexInput.vertexBindingDescriptionCount = bindingCount;
	vertexInput.pVertexBindingDescriptions = vertexBindings[0];
	vertexInput.vertexAttributeDescriptionCount = attributeCount;
	vertexInput.pVertexAttributeDescriptions = vertexAttributes[0];

	inputAssembly := VkPipelineInputAssemblyStateCreateInfo();
	inputAssembly.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO;
	inputAssembly.topology = desc.topology as VkPrimitiveTopology;

	viewportState := VkPipelineViewportStateCreateInfo();
	viewportState.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO;
	viewportState.viewportCount = 1;
	viewportState.scissorCount = 1;

	raster := desc.raster;
	rasterizer := VkPipelineRasterizationStateCreateInfo();
	rasterizer.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO;
	rasterizer.depthClampEnable = raster.depthClamp as uint32;
	rasterizer.polygonMode = raster.fillMode as VkPolygonMode;
	rasterizer.lineWidth = 1.0;
	rasterizer.frontFace = raster.frontFace as VkFrontFace;
	rasterizer.depthBiasEnable = (raster.depthBias != 0.0 || raster.depthBiasSlope != 0.0) as uint32;
	rasterizer.depthBiasConstantFactor = raster.depthBias;
	rasterizer.depthBiasClamp = raster.depthBiasClamp;
	rasterizer.depthBiasSlopeFactor = raster.depthBiasSlope;

	multisampling := VkPipelineMultisampleStateCreateInfo();
	multisampling.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO;
	multisampling.rasterizationSamples = desc.samples as VkSampleCountFlagBits;

	depthState := desc.depthStencil;
	depthStencil := VkPipelineDepthStencilStateCreateInfo();
	depthStencil.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO;
	depthStencil.depthTestEnable = depthState.depthTest as uint32;
	depthStencil.depthWriteEnable = depthState.depthWrite as uint32;
	depthStencil.depthCompareOp = depthState.depthCompare as VkCompareOp;
	depthStencil.stencilTestEnable = depthState.stencilEnable as uint32;
	depthStencil.front = StencilOpStateToVk(depthState.front);
	depthStencil.back = StencilOpStateToVk(depthState.back);
	depthStencil.maxDepthBounds = 1.0;

	blendCount := desc.blend.count;
	blendAttachments := Allocator<VkPipelineColorBlendAttachmentState>();
	blendAttachments.Alloc(blendCount);
	defer blendAttachments.Dealloc(blendCount);
	for (i .. blendCount)
	{
		blend := desc.blend[i];
		attachment := blendAttachments[i];
		attachment~ = VkPipelineColorBlendAttachmentState();
		attachment.blendEnable = blend.enable as uint32;
		attachment.srcColorBlendFactor = blend.srcColor as VkBlendFactor;
		attachment.dstColorBlendFactor = blend.dstColor as VkBlendFactor;
		attachment.colorBlendOp = blend.colorOp as VkBlendOp;
		attachment.srcAlphaBlendFactor = blend.srcAlpha as VkBlendFactor;
		attachment.dstAlphaBlendFactor = blend.dstAlpha as VkBlendFactor;
		attachment.alphaBlendOp = blend.alphaOp as VkBlendOp;
		attachment.colorWriteMask = blend.writeMask as uint32;
	}

	colorBlend := VkPipelineColorBlendStateCreateInfo();
	colorBlend.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO;
	colorBlend.attachmentCount = blendCount;
	colorBlend.pAttachments = blendAttachments[0];

	dynamicStates := [
		VkDynamicState.VK_DYNAMIC_STATE_VIEWPORT,
		VkDynamicState.VK_DYNAMIC_STATE_SCISSOR,
		VkDynamicState.VK_DYNAMIC_STATE_CULL_MODE,
		VkDynamicState.VK_DYNAMIC_STATE_STENCIL_REFERENCE,
		VkDynamicState.VK_DYNAMIC_STATE_BLEND_CONSTANTS
	];
	dynamicState := VkPipelineDynamicStateCreateInfo();
	dynamicState.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO;
	dynamicState.dynamicStateCount = array_count(dynamicStates);
	dynamicState.pDynamicStates = fixed dynamicStates;

	colorFormatCount := desc.colorFormats.count;
	colorFormats := Allocator<VkFormat>();
	colorFormats.Alloc(colorFormatCount);
	defer colorFormats.Dealloc(colorFormatCount);
	for (i .. colorFormatCount) colorFormats[i]~ = desc.colorFormats[i] as VkFormat;

	renderingInfo := VkPipelineRenderingCreateInfo();
	renderingInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO;
	renderingInfo.colorAttachmentCount = colorFormatCount;
	renderingInfo.pColorAttachmentFormats = colorFormats[0];
	renderingInfo.depthAttachmentFormat = desc.depthFormat as VkFormat;
	if (HasStencilComponent(desc.depthFormat as VkFormat)) renderingInfo.stencilAttachmentFormat = desc.depthFormat as VkFormat;

	pipelineInfo := VkGraphicsPipelineCreateInfo();
	pipelineInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO;
	pipelineInfo.pNext = renderingInfo@;
	pipelineInfo.stageCount = shaderCount;
	pipelineInfo.pStages = shaderStages[0];
	pipelineInfo.pVertexInputState = vertexInput@;
	pipelineInfo.pInputAssemblyState = inputAssembly@;
	pipelineInfo.pViewportState = viewportState@;
	pipelineInfo.pRasterizationState = rasterizer@;
	pipelineInfo.pMultisampleState = multisampling@;
	pipelineInfo.pDepthStencilState = depthStencil@;
	pipelineInfo.pColorBlendState = colorBlend@;
	pipelineInfo.pDynamicState = dynamicState@;
	pipelineInfo.layout = vulkanLayout.layout;

	vkPipeline: *VkPipeline_T = null;
	VulkanCheck(
		vkCreateGraphicsPipelines(vulkanDevice.device, null, 1, pipelineInfo@, null, vkPipeline@),
		"Error creating Vulkan graphics pipeline"
	);

	pipeline := GraphicsPipeline();
	pipeline.handle = vkPipeline;
	pipeline.layout = desc.layout;
	return pipeline;
}

VulkanDestroyGraphicsPipeline(device: *GPUDevice, pipeline: GraphicsPipeline)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDestroyPipeline(vulkanDevice.device, pipeline.handle as *VkPipeline_T, null);
	delete pipeline;
}

ComputePipeline VulkanCreateComputePipeline(device: *GPUDevice, desc: ComputePipelineDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanLayout := desc.layout.handle as *VulkanPipelineLayout;

	stageInfo := VkPipelineShaderStageCreateInfo();
	stageInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
	stageInfo.stage = desc.shader.stage as uint32;
	stageInfo.module = desc.shader.handle as *VkShaderModule_T;
	stageInfo.pName = desc.shader.reflection.entryPoint[0];

	pipelineInfo := VkComputePipelineCreateInfo();
	pipelineInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO;
	pipelineInfo.stage = stageInfo;
	pipelineInfo.layout = vulkanLayout.layout;

	vkPipeline: *VkPipeline_T = null;
	VulkanCheck(
		vkCreateComputePipelines(vulkanDevice.device, null, 1, pipelineInfo@, null, vkPipeline@),
		"Error creating Vulkan compute pipeline"
	);

	pipeline := ComputePipeline();
	pipeline.handle = vkPipeline;
	pipeline.layout = desc.layout;
	return pipeline;
}

VulkanDestroyComputePipeline(device: *GPUDevice, pipeline: ComputePipeline)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDestroyPipeline(vulkanDevice.device, pipeline.handle as *VkPipeline_T, null);
	delete pipeline;
}

VulkanDestroyPipelineLayout(device: *GPUDevice, layout: PipelineLayout)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanLayout := layout.handle as *VulkanPipelineLayout;
	vkDestroyPipelineLayout(vulkanDevice.device, vulkanLayout.layout, null);
	delete vulkanLayout;
	delete layout;
}

BindingLayout VulkanCreateBindingLayout(device: *GPUDevice, desc: BindingLayoutDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;
	count := desc.items.count;

	bindings := Allocator<VkDescriptorSetLayoutBinding>();
	bindings.Alloc(count);
	defer bindings.Dealloc(count);

	for (i .. count)
	{
		item := desc.items[i];
		layoutBinding := bindings[i];
		layoutBinding~ = VkDescriptorSetLayoutBinding();
		layoutBinding.binding = item.slot;
		layoutBinding.descriptorType = item.type as VkDescriptorType;
		layoutBinding.descriptorCount = item.count;
		layoutBinding.stageFlags = desc.stages as uint32;
	}

	layoutInfo := VkDescriptorSetLayoutCreateInfo();
	layoutInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
	layoutInfo.bindingCount = count;
	layoutInfo.pBindings = bindings[0];

	vulkanLayout := new VulkanBindingLayout();
	VulkanCheck(
		vkCreateDescriptorSetLayout(vulkanDevice.device, layoutInfo@, null, vulkanLayout.layout@),
		"Error creating Vulkan descriptor set layout"
	);

	layout := BindingLayout();
	layout.handle = vulkanLayout;
	return layout;
}

BindingLayout VulkanCreateBindlessLayout(device: *GPUDevice, desc: BindlessLayoutDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;
	count := desc.types.count;
	limits := vulkanDevice.properties12;

	deviceLimit := limits.maxPerStageUpdateAfterBindResources;

	samplerLimit := Math.Min(limits.maxDescriptorSetUpdateAfterBindSamplers, limits.maxPerStageDescriptorUpdateAfterBindSamplers);
	sampledImageLimit := Math.Min(limits.maxDescriptorSetUpdateAfterBindSampledImages, limits.maxPerStageDescriptorUpdateAfterBindSampledImages);
	for (type in desc.types)
	{
		typeLimit := uint32(0);
		switch (type)
		{
			case (BindingType.Sampler) typeLimit = samplerLimit;
			case (BindingType.CombinedImageSampler) typeLimit = Math.Min(samplerLimit, sampledImageLimit);
			case (BindingType.SampledImage) typeLimit = sampledImageLimit;
			case (BindingType.StorageImage)
				typeLimit = Math.Min(limits.maxDescriptorSetUpdateAfterBindStorageImages, limits.maxPerStageDescriptorUpdateAfterBindStorageImages);
			case (BindingType.UniformBuffer)
				typeLimit = Math.Min(limits.maxDescriptorSetUpdateAfterBindUniformBuffers, limits.maxPerStageDescriptorUpdateAfterBindUniformBuffers);
			case (BindingType.StorageBuffer)
				typeLimit = Math.Min(limits.maxDescriptorSetUpdateAfterBindStorageBuffers, limits.maxPerStageDescriptorUpdateAfterBindStorageBuffers);
		}
		deviceLimit = Math.Min(deviceLimit, typeLimit);
	}

	capacity := Math.Min(desc.maxCapacity, deviceLimit);
	if (desc.maxCapacity == MaxDescriptorCount) capacity = deviceLimit / VulkanMaxDescriptorDivisor;

	bindings := Allocator<VkDescriptorSetLayoutBinding>();
	bindingFlags := Allocator<uint32>();
	bindings.Alloc(count);
	bindingFlags.Alloc(count);
	defer bindings.Dealloc(count);
	defer bindingFlags.Dealloc(count);

	for (i .. count)
	{
		layoutBinding := bindings[i];
		layoutBinding~ = VkDescriptorSetLayoutBinding();
		layoutBinding.binding = desc.firstSlot + i;
		layoutBinding.descriptorType = desc.types[i] as VkDescriptorType;
		layoutBinding.descriptorCount = capacity;
		layoutBinding.stageFlags = desc.stages as uint32;

		bindingFlags[i]~ = VkDescriptorBindingFlagBits.VK_DESCRIPTOR_BINDING_PARTIALLY_BOUND_BIT |
						   VkDescriptorBindingFlagBits.VK_DESCRIPTOR_BINDING_UPDATE_AFTER_BIND_BIT |
						   VkDescriptorBindingFlagBits.VK_DESCRIPTOR_BINDING_UPDATE_UNUSED_WHILE_PENDING_BIT;
	}

	bindingFlagsInfo := VkDescriptorSetLayoutBindingFlagsCreateInfo();
	bindingFlagsInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_BINDING_FLAGS_CREATE_INFO;
	bindingFlagsInfo.bindingCount = count;
	bindingFlagsInfo.pBindingFlags = bindingFlags[0];

	layoutInfo := VkDescriptorSetLayoutCreateInfo();
	layoutInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
	layoutInfo.pNext = bindingFlagsInfo@;
	layoutInfo.flags = VkDescriptorSetLayoutCreateFlagBits.VK_DESCRIPTOR_SET_LAYOUT_CREATE_UPDATE_AFTER_BIND_POOL_BIT;
	layoutInfo.bindingCount = count;
	layoutInfo.pBindings = bindings[0];

	vulkanLayout := new VulkanBindingLayout();
	vulkanLayout.bindlessTypes = desc.types.Copy();
	vulkanLayout.bindlessCapacity = capacity;
	VulkanCheck(
		vkCreateDescriptorSetLayout(vulkanDevice.device, layoutInfo@, null, vulkanLayout.layout@),
		"Error creating bindless descriptor set layout"
	);

	layout := BindingLayout();
	layout.handle = vulkanLayout;
	layout.bindless = true;
	return layout;
}

WriteDescriptor(device: *VkDevice_T, set: *VkDescriptorSet_T, item: BindingSetItem)
{
	write := VkWriteDescriptorSet();
	write.sType = VkStructureType.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
	write.dstSet = set;
	write.dstBinding = item.slot;
	write.dstArrayElement = item.index;
	write.descriptorCount = 1;
	write.descriptorType = item.type as VkDescriptorType;

	bufferInfo := VkDescriptorBufferInfo();
	imageInfo := VkDescriptorImageInfo();

	if (item.type == BindingType.UniformBuffer || item.type == BindingType.StorageBuffer)
	{
		bufferInfo.buffer = item.info.buffer.buffer.handle as *VkBuffer_T;
		bufferInfo.offset = item.info.buffer.offset;
		bufferInfo.range = item.info.buffer.range;
		if (!item.info.buffer.range) bufferInfo.range = VK_WHOLE_SIZE;
		write.pBufferInfo = bufferInfo@;
	}
	else
	{
		imageInfo.sampler = item.info.image.sampler.handle as *VkSampler_T;
		imageInfo.imageView = item.info.image.view.handle as *VkImageView_T;
		imageInfo.imageLayout = VkImageLayout.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
		if (item.type == BindingType.StorageImage) imageInfo.imageLayout = VkImageLayout.VK_IMAGE_LAYOUT_GENERAL;
		write.pImageInfo = imageInfo@;
	}

	vkUpdateDescriptorSets(device, 1, write@, 0, null);
}

DescriptorPool VulkanCreateDescriptorPool(device: *GPUDevice, desc: DescriptorPoolDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;

	counts := [
		desc.samplerCount,
		desc.combinedImageSamplerCount,
		desc.sampledImageCount,
		desc.storageImageCount,
		desc.uniformBufferCount,
		desc.storageBufferCount
	];
	types := [
		VkDescriptorType.VK_DESCRIPTOR_TYPE_SAMPLER,
		VkDescriptorType.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
		VkDescriptorType.VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE,
		VkDescriptorType.VK_DESCRIPTOR_TYPE_STORAGE_IMAGE,
		VkDescriptorType.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
		VkDescriptorType.VK_DESCRIPTOR_TYPE_STORAGE_BUFFER
	];

	poolSizes := [6]VkDescriptorPoolSize;
	poolSizeCount := uint32(0);
	for (i .. 6)
	{
		if (counts[i])
		{
			poolSizes[poolSizeCount].type = types[i];
			poolSizes[poolSizeCount].descriptorCount = counts[i];
			poolSizeCount += 1;
		}
	}

	poolInfo := VkDescriptorPoolCreateInfo();
	poolInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
	poolInfo.flags = VkDescriptorPoolCreateFlagBits.VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT;
	poolInfo.poolSizeCount = poolSizeCount;
	poolInfo.pPoolSizes = poolSizes[0]@;
	poolInfo.maxSets = desc.maxSets;

	vkPool: *VkDescriptorPool_T = null;
	VulkanCheck(
		vkCreateDescriptorPool(vulkanDevice.device, poolInfo@, null, vkPool@),
		"Error creating Vulkan descriptor pool"
	);

	pool := DescriptorPool();
	pool.handle = vkPool;
	return pool;
}

VulkanDestroyDescriptorPool(device: *GPUDevice, pool: DescriptorPool)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDestroyDescriptorPool(vulkanDevice.device, pool.handle as *VkDescriptorPool_T, null);
	delete pool;
}

VulkanResetDescriptorPool(device: *GPUDevice, pool: DescriptorPool)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkResetDescriptorPool(vulkanDevice.device, pool.handle as *VkDescriptorPool_T, 0);
}

BindingSet VulkanCreateBindingSet(device: *GPUDevice, pool: DescriptorPool, layout: BindingLayout, desc: BindingSetDesc)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanLayout := layout.handle as *VulkanBindingLayout;

	allocInfo := VkDescriptorSetAllocateInfo();
	allocInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
	allocInfo.descriptorPool = pool.handle as *VkDescriptorPool_T;
	allocInfo.descriptorSetCount = 1;
	allocInfo.pSetLayouts = vulkanLayout.layout@;

	vkSet: *VkDescriptorSet_T = null;
	VulkanCheck(
		vkAllocateDescriptorSets(vulkanDevice.device, allocInfo@, vkSet@),
		"Error allocating Vulkan descriptor set"
	);

	for (item in desc.items) WriteDescriptor(vulkanDevice.device, vkSet, item);

	set := BindingSet();
	set.handle = vkSet;
	set.layout = layout;
	return set;
}

VulkanDestroyBindingSet(device: *GPUDevice, pool: DescriptorPool, set: BindingSet)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkSet := set.handle as *VkDescriptorSet_T;
	vkFreeDescriptorSets(vulkanDevice.device, pool.handle as *VkDescriptorPool_T, 1, vkSet@);
	delete set;
}

DescriptorTable VulkanCreateDescriptorTable(device: *GPUDevice, layout: BindingLayout)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanLayout := layout.handle as *VulkanBindingLayout;
	typeCount := vulkanLayout.bindlessTypes.count;

	poolSizes := Allocator<VkDescriptorPoolSize>();
	poolSizes.Alloc(typeCount);
	defer poolSizes.Dealloc(typeCount);
	for (i .. typeCount)
	{
		poolSizes[i]~ = VkDescriptorPoolSize();
		poolSizes[i].type = vulkanLayout.bindlessTypes[i] as VkDescriptorType;
		poolSizes[i].descriptorCount = vulkanLayout.bindlessCapacity;
	}

	poolInfo := VkDescriptorPoolCreateInfo();
	poolInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
	poolInfo.flags = VkDescriptorPoolCreateFlagBits.VK_DESCRIPTOR_POOL_CREATE_UPDATE_AFTER_BIND_BIT;
	poolInfo.poolSizeCount = typeCount;
	poolInfo.pPoolSizes = poolSizes[0];
	poolInfo.maxSets = 1;

	vulkanTable := new VulkanDescriptorTable();
	VulkanCheck(
		vkCreateDescriptorPool(vulkanDevice.device, poolInfo@, null, vulkanTable.pool@),
		"Error creating bindless descriptor pool"
	);

	allocInfo := VkDescriptorSetAllocateInfo();
	allocInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
	allocInfo.descriptorPool = vulkanTable.pool;
	allocInfo.descriptorSetCount = 1;
	allocInfo.pSetLayouts = vulkanLayout.layout@;

	VulkanCheck(
		vkAllocateDescriptorSets(vulkanDevice.device, allocInfo@, vulkanTable.set@),
		"Error allocating bindless descriptor set"
	);

	table := DescriptorTable();
	table.handle = vulkanTable;
	table.layout = layout;
	table.capacity = vulkanLayout.bindlessCapacity;
	return table;
}

VulkanDestroyDescriptorTable(device: *GPUDevice, table: DescriptorTable)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanTable := table.handle as *VulkanDescriptorTable;
	vkDestroyDescriptorPool(vulkanDevice.device, vulkanTable.pool, null);
	delete vulkanTable;
	delete table;
}

bool VulkanWriteDescriptorTable(device: *GPUDevice, table: DescriptorTable, item: BindingSetItem)
{
	if (item.index >= table.capacity) return false;

	vulkanDevice := device.handle as *VulkanDevice;
	vulkanTable := table.handle as *VulkanDescriptorTable;
	WriteDescriptor(vulkanDevice.device, vulkanTable.set, item);
	return true;
}

VulkanDestroyBindingLayout(device: *GPUDevice, layout: BindingLayout)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vulkanLayout := layout.handle as *VulkanBindingLayout;
	vkDestroyDescriptorSetLayout(vulkanDevice.device, vulkanLayout.layout, null);
	delete vulkanLayout;
	delete layout;
}

*VkBuffer_T CreateVkBuffer(device: *VkDevice_T, createInfo: VkBufferCreateInfo)
{
	buffer: *VkBuffer_T = null;
	VulkanCheck(
		vkCreateBuffer(device, createInfo@, null, buffer@),
		"Error creating Vulkan buffer"
	);

	return buffer;
}

*VkImage_T CreateVkImage(device: *VkDevice_T, createInfo: VkImageCreateInfo)
{
	image: *VkImage_T = null;
	VulkanCheck(
		vkCreateImage(device, createInfo@, null, image@),
		"Error creating Vulkan image"
	);

	return image;
}

*VkImageView_T CreateVkImageView(device: *VkDevice_T, createInfo: VkImageViewCreateInfo)
{
	imageView: *VkImageView_T = null;
	VulkanCheck(
		vkCreateImageView(device, createInfo@, null, imageView@),
		"Error creating Vulkan image view"
	);

	return imageView;
}

*VkPhysicalDevice_T SelectVulkanPhysicalDevice(instance: *VkInstance_T)
{
    count := uint32(0);
    vkEnumeratePhysicalDevices(instance, count@, null);
    assert count, "No Vulkan devices found";

    physicalDevices := Allocator<*VkPhysicalDevice_T>();
    physicalDevices.Alloc(count);
    defer physicalDevices.Dealloc(count);
    vkEnumeratePhysicalDevices(instance, count@, physicalDevices[0]);

    best: *VkPhysicalDevice_T = null;
    bestScore := -1;
    for (i .. count)
    {
        physicalDevice := physicalDevices[i]~;
        properties := VkPhysicalDeviceProperties();
        vkGetPhysicalDeviceProperties(physicalDevice, properties@);

        score := -1;
        if (properties.apiVersion >= VulkanApiVersion)
        {
            score = 0;
            if (properties.deviceType == VkPhysicalDeviceType.VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU) score = 1;
            if (properties.deviceType == VkPhysicalDeviceType.VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) score = 2;
        }

        if (score > bestScore)
        {
            best = physicalDevice;
            bestScore = score;
        }
    }

    assert bestScore >= 0, "No Vulkan 1.3 device found";
    return best;
}

VulkanQueueFamilies FindVulkanQueueFamilies(physicalDevice: *VkPhysicalDevice_T)
{
    count := uint32(0);
    vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice, count@, null);

    familyProperties := Allocator<VkQueueFamilyProperties>();
    familyProperties.Alloc(count);
    defer familyProperties.Dealloc(count);
    vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice, count@, familyProperties[0]);

    graphicsBit := VkQueueFlagBits.VK_QUEUE_GRAPHICS_BIT;
    computeBit := VkQueueFlagBits.VK_QUEUE_COMPUTE_BIT;
    transferBit := VkQueueFlagBits.VK_QUEUE_TRANSFER_BIT;

    graphics := InvalidGPUIndex;
    compute := InvalidGPUIndex;
    transfer := InvalidGPUIndex;
    for (i .. count)
    {
        flags := familyProperties[i].queueFlags;
        if (graphics == InvalidGPUIndex && (flags & graphicsBit)) graphics = i;
        if (compute == InvalidGPUIndex && (flags & computeBit) && !(flags & graphicsBit)) compute = i;
        if (transfer == InvalidGPUIndex && (flags & transferBit) && !(flags & (graphicsBit | computeBit))) transfer = i;
    }

    assert graphics != InvalidGPUIndex, "No Vulkan graphics queue family found";
    if (compute == InvalidGPUIndex) compute = graphics;
    if (transfer == InvalidGPUIndex) transfer = compute;

    families := VulkanQueueFamilies();
    families.familyIndices[QueueType.Graphics as uint32] = graphics;
    families.familyIndices[QueueType.Compute as uint32] = compute;
    families.familyIndices[QueueType.Transfer as uint32] = transfer;

    for (type .. VulkanQueueTypeCount)
    {
        family := families.familyIndices[type];
        queueIndex := uint32(0);
        for (prev .. type) if (families.familyIndices[prev] == family) queueIndex += 1;

        lastQueue := familyProperties[family].queueCount - 1;
        if (queueIndex > lastQueue) queueIndex = lastQueue;
        families.queueIndices[type] = queueIndex;
    }

    return families;
}

uint32 BuildVulkanQueueCreateInfos(families: VulkanQueueFamilies, infos: *VkDeviceQueueCreateInfo, priorities: *float32)
{
    infoCount := uint32(0);
    for (type .. VulkanQueueTypeCount)
    {
        family := families.familyIndices[type];
        queueCount := families.queueIndices[type] + 1;

        existing := InvalidGPUIndex;
        for (i .. infoCount) if (infos[i].queueFamilyIndex == family) existing = i;

        if (existing == InvalidGPUIndex)
        {
            info := infos[infoCount];
            info~ = VkDeviceQueueCreateInfo();
            info.sType = VkStructureType.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
            info.queueFamilyIndex = family;
            info.queueCount = queueCount;
            info.pQueuePriorities = priorities;
            infoCount += 1;
        }
        else if (infos[existing].queueCount < queueCount)
        {
            infos[existing].queueCount = queueCount;
        }
    }

    return infoCount;
}

*VkDevice_T CreateVulkanLogicalDevice(physicalDevice: *VkPhysicalDevice_T, families: VulkanQueueFamilies)
{
    priorities := [VulkanQueueTypeCount]float32;
    for (i .. VulkanQueueTypeCount) priorities[i] = float32(1.0);

    queueInfos := [VulkanQueueTypeCount]VkDeviceQueueCreateInfo;
    queueInfoCount := BuildVulkanQueueCreateInfos(families, queueInfos[0]@, priorities[0]@);

    features13 := VkPhysicalDeviceVulkan13Features();
    features13.sType = VkStructureType.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES;
    features13.dynamicRendering = VkTrue;
    features13.synchronization2 = VkTrue;

    features12 := VkPhysicalDeviceVulkan12Features();
    features12.sType = VkStructureType.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES;
    features12.pNext = features13@ as *void;
    features12.descriptorIndexing = VkTrue;
    features12.shaderSampledImageArrayNonUniformIndexing = VkTrue;
    features12.runtimeDescriptorArray = VkTrue;
    features12.descriptorBindingPartiallyBound = VkTrue;
    features12.descriptorBindingUpdateUnusedWhilePending = VkTrue;
    features12.descriptorBindingVariableDescriptorCount = VkTrue;
    features12.descriptorBindingSampledImageUpdateAfterBind = VkTrue;
    features12.descriptorBindingStorageBufferUpdateAfterBind = VkTrue;
    features12.bufferDeviceAddress = VkTrue;
    features12.drawIndirectCount = VkTrue;
    features12.timelineSemaphore = VkTrue;

    features2 := VkPhysicalDeviceFeatures2();
    features2.sType = VkStructureType.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2;
    features2.pNext = features12@ as *void;
    vkGetPhysicalDeviceFeatures(physicalDevice, features2.features@);

    createInfo := VkDeviceCreateInfo();
    createInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
    createInfo.pNext = features2@ as *void;
    createInfo.queueCreateInfoCount = queueInfoCount;
    createInfo.pQueueCreateInfos = queueInfos[0]@;
    createInfo.enabledExtensionCount = vulkanDeviceExtensionCount;
    createInfo.ppEnabledExtensionNames = fixed vulkanDeviceExtensions;

    device: *VkDevice_T = null;
    VulkanCheck(vkCreateDevice(physicalDevice, createInfo@, null, device@), "Error creating Vulkan device");
    return device;
}

VulkanDeviceWaitIdle(device: *GPUDevice)
{
	vulkanDevice := device.handle as *VulkanDevice;
	VulkanCheck(vkDeviceWaitIdle(vulkanDevice.device), "Error waiting for Vulkan device");
}

FormatSupportFlags VulkanGetFormatSupport(device: *GPUDevice, format: GPUFormat)
{
	vulkanDevice := device.handle as *VulkanDevice;

	props := VkFormatProperties();
	vkGetPhysicalDeviceFormatProperties(vulkanDevice.physicalDevice, format as VkFormat, props@);

	features := props.optimalTilingFeatures | props.bufferFeatures;
	return (features & (FormatSupportFlags.All as uint32)) as FormatSupportFlags;
}

GPUMemoryBudget VulkanGetMemoryBudget(device: *GPUDevice)
{
	vulkanDevice := device.handle as *VulkanDevice;

	memoryBudget := VkPhysicalDeviceMemoryBudgetPropertiesEXT();
	memoryBudget.sType = VkStructureType.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_BUDGET_PROPERTIES_EXT;

	props2 := VkPhysicalDeviceMemoryProperties2();
	props2.sType = VkStructureType.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_PROPERTIES_2;
	props2.pNext = memoryBudget@ as *void;
	vkGetPhysicalDeviceMemoryProperties2(vulkanDevice.physicalDevice, props2@);

	budget := GPUMemoryBudget();
	for (i .. props2.memoryProperties.memoryHeapCount)
	{
		if (props2.memoryProperties.memoryHeaps[i].flags & VkMemoryHeapFlagBits.VK_MEMORY_HEAP_DEVICE_LOCAL_BIT)
		{
			budget.deviceBudget += memoryBudget.heapBudget[i];
			budget.deviceUsage += memoryBudget.heapUsage[i];
		}
		else
		{
			budget.hostBudget += memoryBudget.heapBudget[i];
			budget.hostUsage += memoryBudget.heapUsage[i];
		}
	}

	return budget;
}

VulkanDestroyDevice(device: *GPUDevice)
{
	vulkanDevice := device.handle as *VulkanDevice;
	vkDeviceWaitIdle(vulkanDevice.device);

	for (type .. VulkanQueueTypeCount)
	{
		delete vulkanDevice.queues[type].handle as *VulkanQueue;
	}

	vkDestroyDevice(vulkanDevice.device, null);
	delete vulkanDevice;
	device.handle = null;
}

GPUQueue VulkanGetQueue(device: *GPUDevice, type: QueueType)
{
    vulkanDevice := device.handle as *VulkanDevice;
    return vulkanDevice.queues[type as uint32];
}

*GPUDevice GetOrCreateVulkanDevice(rhi: RHIInstance)
{
    if (activeVulkanDevice) return activeVulkanDevice;

    vulkanDevice := new VulkanDevice();
    vulkanDevice.instance = rhi.handle as *VkInstance_T;
    vulkanDevice.physicalDevice = SelectVulkanPhysicalDevice(vulkanDevice.instance);
    vkGetPhysicalDeviceProperties(vulkanDevice.physicalDevice, vulkanDevice.properties@);

    vulkanDevice.properties12.sType = VkStructureType.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_PROPERTIES;
    properties2 := VkPhysicalDeviceProperties2();
    properties2.sType = VkStructureType.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2;
    properties2.pNext = vulkanDevice.properties12@ as *void;
    vkGetPhysicalDeviceProperties2(vulkanDevice.physicalDevice, properties2@);
    vkGetPhysicalDeviceMemoryProperties(vulkanDevice.physicalDevice, vulkanDevice.memoryProperties@);

    vulkanDevice.queueFamilies = FindVulkanQueueFamilies(vulkanDevice.physicalDevice);
    vulkanDevice.device = CreateVulkanLogicalDevice(vulkanDevice.physicalDevice, vulkanDevice.queueFamilies);

    for (type .. VulkanQueueTypeCount)
    {
        vulkanQueue := new VulkanQueue();
        vulkanQueue.familyIndex = vulkanDevice.queueFamilies.familyIndices[type];
        queueIndex := vulkanDevice.queueFamilies.queueIndices[type];
        vkGetDeviceQueue(vulkanDevice.device, vulkanQueue.familyIndex, queueIndex, vulkanQueue.queue@);

        queue := vulkanDevice.queues[type]@;
        queue.handle = vulkanQueue;
        queue.type = type as QueueType;
        queue.Submit = VulkanQueueSubmit;
        queue.Present = VulkanQueuePresent;
        queue.WaitIdle = VulkanQueueWaitIdle;
    }

	activeVulkanDevice = new GPUDevice();
    activeVulkanDevice.handle = vulkanDevice;
    activeVulkanDevice.WaitIdle = VulkanDeviceWaitIdle;
    activeVulkanDevice.Destroy = VulkanDestroyDevice;
    activeVulkanDevice.GetQueue = VulkanGetQueue;
    activeVulkanDevice.GetFormatSupport = VulkanGetFormatSupport;
    activeVulkanDevice.GetMemoryBudget = VulkanGetMemoryBudget;

    activeVulkanDevice.AllocateMemory = VulkanAllocateMemory;
    activeVulkanDevice.FreeMemory = VulkanFreeMemory;
    activeVulkanDevice.MapMemory = VulkanMapMemory;
    activeVulkanDevice.UnmapMemory = VulkanUnmapMemory;
    activeVulkanDevice.FlushMemory = VulkanFlushMemory;
    activeVulkanDevice.InvalidateMemory = VulkanInvalidateMemory;

    activeVulkanDevice.CreateBuffer = VulkanCreateBuffer;
    activeVulkanDevice.DestroyBuffer = VulkanDestroyBuffer;
    activeVulkanDevice.GetBufferMemoryRequirements = VulkanGetBufferMemoryRequirements;
    activeVulkanDevice.BindBufferMemory = VulkanBindBufferMemory;
    activeVulkanDevice.GetBufferAddress = VulkanGetBufferAddress;

    activeVulkanDevice.CreateImage = VulkanCreateImage;
    activeVulkanDevice.DestroyImage = VulkanDestroyImage;
    activeVulkanDevice.GetImageMemoryRequirements = VulkanGetImageMemoryRequirements;
    activeVulkanDevice.BindImageMemory = VulkanBindImageMemory;
    activeVulkanDevice.CreateImageView = VulkanCreateImageView;
    activeVulkanDevice.DestroyImageView = VulkanDestroyImageView;
    activeVulkanDevice.CreateSampler = VulkanCreateSampler;
    activeVulkanDevice.DestroySampler = VulkanDestroySampler;

    activeVulkanDevice.CreateBindingLayout = VulkanCreateBindingLayout;
    activeVulkanDevice.CreateBindlessLayout = VulkanCreateBindlessLayout;
    activeVulkanDevice.DestroyBindingLayout = VulkanDestroyBindingLayout;
    activeVulkanDevice.CreateDescriptorPool = VulkanCreateDescriptorPool;
    activeVulkanDevice.DestroyDescriptorPool = VulkanDestroyDescriptorPool;
    activeVulkanDevice.ResetDescriptorPool = VulkanResetDescriptorPool;
    activeVulkanDevice.CreateBindingSet = VulkanCreateBindingSet;
    activeVulkanDevice.DestroyBindingSet = VulkanDestroyBindingSet;
    activeVulkanDevice.CreateDescriptorTable = VulkanCreateDescriptorTable;
    activeVulkanDevice.DestroyDescriptorTable = VulkanDestroyDescriptorTable;
    activeVulkanDevice.WriteDescriptorTable = VulkanWriteDescriptorTable;

    activeVulkanDevice.CreateShader = VulkanCreateShader;
    activeVulkanDevice.DestroyShader = VulkanDestroyShader;
    activeVulkanDevice.CreatePipelineLayout = VulkanCreatePipelineLayout;
    activeVulkanDevice.DestroyPipelineLayout = VulkanDestroyPipelineLayout;
    activeVulkanDevice.CreateGraphicsPipeline = VulkanCreateGraphicsPipeline;
    activeVulkanDevice.DestroyGraphicsPipeline = VulkanDestroyGraphicsPipeline;
    activeVulkanDevice.CreateComputePipeline = VulkanCreateComputePipeline;
    activeVulkanDevice.DestroyComputePipeline = VulkanDestroyComputePipeline;

    activeVulkanDevice.CreateSwapchain = VulkanCreateSwapchain;
    activeVulkanDevice.DestroySwapchain = VulkanDestroySwapchain;

    activeVulkanDevice.CreateCommands = VulkanCreateCommands;
    activeVulkanDevice.DestroyCommands = VulkanDestroyCommands;
    activeVulkanDevice.ResetCommands = VulkanResetCommands;

    activeVulkanDevice.CreateFence = VulkanCreateFence;
    activeVulkanDevice.DestroyFence = VulkanDestroyFence;
    activeVulkanDevice.GetFenceValue = VulkanGetFenceValue;
    activeVulkanDevice.WaitFence = VulkanWaitFence;
    activeVulkanDevice.SignalFence = VulkanSignalFence;

	activeVulkanDevice.deviceTimeline = VulkanCreateFence(activeVulkanDevice, 0);

    return activeVulkanDevice;
}

CreateVulkanRHIInstance(rhi: *RHIInstance)
{
    appInfo := VkApplicationInfo();
    appInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_APPLICATION_INFO;
    appInfo.pApplicationName = "Spite Engine"[0];
    appInfo.pEngineName = "Spite Engine"[0];
    appInfo.apiVersion = VulkanApiVersion;

    extensionCount := uint32(0);
    extensionNames := SDL.VulkanGetInstanceExtensions(extensionCount@);

    createInfo := VkInstanceCreateInfo();
    createInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    createInfo.pApplicationInfo = appInfo@;
    createInfo.enabledExtensionCount = extensionCount;
    createInfo.ppEnabledExtensionNames = extensionNames;
    if (VulkanValidation)
    {
        createInfo.enabledLayerCount = vulkanValidationLayerCount;
        createInfo.ppEnabledLayerNames = fixed vulkanValidationLayers;
    }

    instance: *VkInstance_T = null;
    VulkanCheck(vkCreateInstance(createInfo@, null, instance@), "Error creating Vulkan instance");

    rhi.handle = instance;
    rhi.GetDevice = GetOrCreateVulkanDevice;
}

state VulkanQueueFamilies
{
    familyIndices: [VulkanQueueTypeCount]uint32,
    queueIndices: [VulkanQueueTypeCount]uint32
}

state VulkanQueue
{
    queue: *VkQueue_T,
    familyIndex: uint32
}

state VulkanDevice
{
    instance: *VkInstance_T,
    physicalDevice: *VkPhysicalDevice_T,
    device: *VkDevice_T,
    properties: VkPhysicalDeviceProperties,
    properties12: VkPhysicalDeviceVulkan12Properties,
    memoryProperties: VkPhysicalDeviceMemoryProperties,
    queueFamilies: VulkanQueueFamilies,
    queues: [VulkanQueueTypeCount]GPUQueue
}

state VulkanPipelineLayout
{
    layout: *VkPipelineLayout_T,
    pushConstantStages: uint32
}

state VulkanCommands
{
    commandPool: *VkCommandPool_T,
    commandBuffer: *VkCommandBuffer_T,
    queueFamilies: *VulkanQueueFamilies
}

state VulkanSwapchain
{
	device: *VulkanDevice,
	surface: *VkSurfaceKHR_T,
	swapchain: *VkSwapchainKHR_T,
	images: Allocator<*VkImage_T>,

	acquireSemaphores: Allocator<*VkSemaphore_T>,
	presentSemaphores: Allocator<*VkSemaphore_T>,

	extent: VkExtent2D,

	imageFormat: VkFormat,
	colorSpace: VkColorSpaceKHR,

	acquireIndex: uint32,
	imageCount: uint32,
	currentImage: uint32
}

VulkanSwapchain::SelectFormat(desc: SwapchainDesc)
{
	physicalDevice := this.device.physicalDevice;

	surfaceFormats := Allocator<VkSurfaceFormatKHR>();
	surfaceFormatCount := uint32(0);
	vkGetPhysicalDeviceSurfaceFormatsKHR(physicalDevice, this.surface, surfaceFormatCount@, null);
	if (surfaceFormatCount)
	{
		surfaceFormats.Alloc(surfaceFormatCount);
		vkGetPhysicalDeviceSurfaceFormatsKHR(physicalDevice, this.surface, surfaceFormatCount@, surfaceFormats[0]);
	}
	defer surfaceFormats.Dealloc(surfaceFormatCount);

	for (i .. surfaceFormatCount)
	{
		surfaceFormat := surfaceFormats[i];
		if (surfaceFormat.format == desc.format as VkFormat &&
			surfaceFormat.colorSpace == VkColorSpaceKHR.VK_COLOR_SPACE_SRGB_NONLINEAR_KHR)
		{
			this.imageFormat = surfaceFormat.format;
			this.colorSpace = surfaceFormat.colorSpace;
			return;
		}
	}

	log "Using default swapchain format";
	this.imageFormat = VkFormat.VK_FORMAT_B8G8R8A8_UNORM;
	this.colorSpace = VkColorSpaceKHR.VK_COLOR_SPACE_SRGB_NONLINEAR_KHR;
}

VulkanSwapchain::SelectSwapExtent(capabilities: VkSurfaceCapabilitiesKHR, width: uint32, height: uint32)
{
	if (capabilities.currentExtent.width != uint32(-1))
	{
		this.extent = capabilities.currentExtent;
		return;
	}

	this.extent.width = Math.Clamp(width, capabilities.minImageExtent.width, capabilities.maxImageExtent.width);
	this.extent.height = Math.Clamp(height, capabilities.minImageExtent.height, capabilities.maxImageExtent.height);
}

VulkanSwapchain::Create(desc: SwapchainDesc, oldSwapchain: *VkSwapchainKHR_T)
{
	physicalDevice := this.device.physicalDevice;
	device := this.device.device;
	graphicsFamily := this.device.queueFamilies.familyIndices[QueueType.Graphics as uint32];

	presentSupported := uint32(0);
	vkGetPhysicalDeviceSurfaceSupportKHR(physicalDevice, graphicsFamily, this.surface, presentSupported@);
	assert presentSupported, "Graphics queue family cannot present to the swapchain surface";

	surfaceCapabilities := VkSurfaceCapabilitiesKHR();
	VulkanCheck(
		vkGetPhysicalDeviceSurfaceCapabilitiesKHR(physicalDevice, this.surface, surfaceCapabilities@),
		"Error querying physical device surface capabilities"
	);

	this.SelectFormat(desc);
	this.SelectSwapExtent(surfaceCapabilities, desc.width, desc.height);

	minImageCount := Math.Max(desc.imageCount, surfaceCapabilities.minImageCount);
	if (surfaceCapabilities.maxImageCount) minImageCount = Math.Min(minImageCount, surfaceCapabilities.maxImageCount);

	createInfo := VkSwapchainCreateInfoKHR();
	createInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR;
	createInfo.surface = this.surface;
	createInfo.minImageCount = minImageCount;
	createInfo.imageFormat = this.imageFormat;
	createInfo.imageColorSpace = this.colorSpace;
	createInfo.imageExtent = this.extent;
	createInfo.imageArrayLayers = 1;
	createInfo.imageUsage = VkImageUsageFlagBits.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT |
							VkImageUsageFlagBits.VK_IMAGE_USAGE_TRANSFER_DST_BIT;
	createInfo.imageSharingMode = VkSharingMode.VK_SHARING_MODE_EXCLUSIVE;
	createInfo.preTransform = surfaceCapabilities.currentTransform;
	createInfo.compositeAlpha = VkCompositeAlphaFlagBitsKHR.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
	createInfo.presentMode = presentModeTable[desc.presentMode];
	createInfo.clipped = VkTrue;
	createInfo.oldSwapchain = oldSwapchain;

	VulkanCheck(vkCreateSwapchainKHR(device, createInfo@, null, this.swapchain@), "Error creating swapchain");

	vkGetSwapchainImagesKHR(device, this.swapchain, this.imageCount@, null);
	this.images.Alloc(this.imageCount);
	vkGetSwapchainImagesKHR(device, this.swapchain, this.imageCount@, this.images[0]);

	semaphoreInfo := VkSemaphoreCreateInfo();
	semaphoreInfo.sType = VkStructureType.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO;

	this.acquireSemaphores.Alloc(this.imageCount);
	this.presentSemaphores.Alloc(this.imageCount);
	for (i .. this.imageCount)
	{
		vkCreateSemaphore(device, semaphoreInfo@, null, this.acquireSemaphores[i]);
		vkCreateSemaphore(device, semaphoreInfo@, null, this.presentSemaphores[i]);
	}
	this.acquireIndex = 0;
}

VulkanSwapchain::ReleaseImages()
{
	device := this.device.device;
	for (i .. this.imageCount)
	{
		vkDestroySemaphore(device, this.acquireSemaphores[i]~, null);
		vkDestroySemaphore(device, this.presentSemaphores[i]~, null);
	}

	this.acquireSemaphores.Dealloc(this.imageCount);
	this.presentSemaphores.Dealloc(this.imageCount);
	this.images.Dealloc(this.imageCount);
}

VulkanSwapchain::Destroy()
{
	this.ReleaseImages();
	vkDestroySwapchainKHR(this.device.device, this.swapchain, null);
	vkDestroySurfaceKHR(this.device.instance, this.surface, null);
}

state VulkanBindingLayout
{
	layout: *VkDescriptorSetLayout_T,
	bindlessTypes: Array<BindingType>,
	bindlessCapacity: uint32
}

VulkanBindingLayout::delete
{
	delete this.bindlessTypes;
}

state VulkanDescriptorTable
{
	pool: *VkDescriptorPool_T,
	set: *VkDescriptorSet_T
}