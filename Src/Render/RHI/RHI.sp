package RHI

import Atomic

enum RHIAPI
{
    Vulkan,
    DX12
}

enum RHIError: uint32
{
    None,
    Suboptimal,
    OutOfDate,
    SurfaceLost,
    DeviceLost,
    Timeout,
    OutOfMemory,
    Unknown
}

state RefCounted<Type>
{
    value: Type,
    refCount: Atomic<uint32> 
}

RefCounted::TakeReference()
{
    this.refCount.Add(1);
}

bool RefCounted::ReleaseReference()
{
    current := this.refCount.Load(MemoryOrder.Relaxed);
    while (current != 0)
    {
        if (this.refCount.CompareExchangeWeak(current@, current - 1))
        {
            if (current == 1) return true;
            return false;
        }
    }

    return false;
}

state RHIInstance
{
    handle: *any

    GetDevice: ::*GPUDevice(RHIInstance)
}

rhiInstance: RHIInstance = RHIInstance();

InitializeRHIInstance(api: RHIAPI = RHIAPI.Vulkan)
{
    if (rhiInstance.handle) return;

    switch (api)
    {
        case (RHIAPI.Vulkan)
        {
            CreateVulkanRHIInstance(rhiInstance@);
        }
        case (RHIAPI.DX12)
        {
            assert false, "DX12 support not available yet";
        }
    }
}

*GPUDevice GetRHIDevice()
{
    if (!rhiInstance.handle) return null;
    return rhiInstance.GetDevice(rhiInstance);
}
