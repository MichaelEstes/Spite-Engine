package RHI

enum QueueType: uint32
{
    Graphics = 0,
    Compute = 1,
    Transfer = 2
}

state SubmitDesc
{
    commands: Array<Commands>,
    waits: Array<FenceSubmit>,
    signals: Array<FenceSubmit>,
    swapchain: *Swapchain = null
}

SubmitDesc::delete
{
    this.commands.Free();
    delete this.waits;
    delete this.signals;
}

state GPUQueue
{
    handle: *any,
    type: QueueType,

    Submit: ::(GPUQueue, SubmitDesc),
    Present: ::RHIError(GPUQueue, Swapchain),
    WaitIdle: ::(GPUQueue),
}
