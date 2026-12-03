package EditorPanels

import EditorWindow
import ECS
import ImGui
import VulkanRenderer

vulkanImagesLabelStr := "Images: ";
vulkanBuffersLabelStr := "Buffers: ";
vulkanMemoryUsedLabelStr := "Memory used (KB): ";
vulkanMemoryReservedLabelStr := "Memory reserved (KB): ";

VulkanMetricsLine(label: string, value: uint)
{
	valueStr := UIntToString(value);
	line := label.Copy();
	defer {
		delete valueStr;
		delete line;
	}

	line.AppendIn(valueStr);
	ImGui_Text(line[0]);
}

ImGuiRenderFunc CreateVulkanMetricsPanel(panel: EditorPanel, entity: Entity, scene: *Scene)
{
	return ImGuiRenderFunc(::(window: *ImGuiWindow, data: *any)
	{
		windowOpen := true;
		if (!ImGui_Begin("Vulkan Metrics"[0], windowOpen@, 0))
		{
			ImGui_End();
			return;
		}

		allocator := vulkanInstance.allocator;

		imageCount := uint(0);
		bufferCount := uint(0);
		usedBytes := uint(0);
		for (handleValue in allocator.allocationHandles)
		{
			alloc := handleValue.value;
			if (alloc.freed) continue;

			if (alloc.kind == VulkanAllocationKind.Image) imageCount += 1;
			else bufferCount += 1;
			usedBytes += alloc.size as uint;
		}

		reservedBytes := uint(0);
		for (block in allocator.blocks) reservedBytes += block.size as uint;

		VulkanMetricsLine(vulkanImagesLabelStr, imageCount);
		VulkanMetricsLine(vulkanBuffersLabelStr, bufferCount);
		VulkanMetricsLine(vulkanMemoryUsedLabelStr, usedBytes / 1024);
		VulkanMetricsLine(vulkanMemoryReservedLabelStr, reservedBytes / 1024);

		ImGui_End();
	});
}

VulkanMetricsPanel := RegisterEditorPanel(EditorPanel("Vulkan Metrics", CreateVulkanMetricsPanel));
