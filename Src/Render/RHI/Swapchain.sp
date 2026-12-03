package RHI

enum PresentMode: uint32
{
    VSync,
    AdaptiveVSync,
    Uncapped,
    Immediate
}

state SwapchainDesc
{
    window: *any,
    width: uint32,
    height: uint32,
    format: GPUFormat = GPUFormat.B8G8R8A8_SRGB,
    imageCount: uint32 = 2,
    presentMode: PresentMode = PresentMode.VSync
}

state Swapchain
{
    handle: *any,
    desc: SwapchainDesc,

    AcquireNextImage: ::RHIError(Swapchain, *uint32),
    GetImage: ::Image(Swapchain, uint32),
    GetImageCount: ::uint32(Swapchain),
    Resize: ::(Swapchain, uint32, uint32),
}
