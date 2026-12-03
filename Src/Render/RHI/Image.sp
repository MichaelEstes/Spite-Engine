package RHI

enum ImageType: uint32
{
    Image1D,
    Image2D,
    Image3D,
    Cube
}

enum ImageUsageFlags: uint32
{
    TransferSrc = 1 << 0,
    TransferDst = 1 << 1,
    Sampled = 1 << 2,
    Storage = 1 << 3,
    ColorAttachment = 1 << 4,
    DepthStencilAttachment = 1 << 5
}

enum SampleCount: uint32
{
    One = 1,
    Two = 2,
    Four = 4,
    Eight = 8
}

enum ImageLayout: uint32
{
    Undefined,
    General,
    ColorTarget,
    DepthStencilTarget,
    DepthStencilRead,
    ShaderRead,
    ShaderWrite,
    CopySrc,
    CopyDst,
    Present
}

state ImageDesc
{
    type: ImageType,
    format: GPUFormat,
    usage: ImageUsageFlags,
    width: uint32,
    height: uint32,
    depth: uint32 = 1,
    layerCount: uint32 = 1,
    mipLevels: uint32 = 1,
    samples: SampleCount = SampleCount.One
}

state ImageSubresource
{
    baseMip: uint32,
    mipCount: uint32 = 1,
    baseLayer: uint32,
    layerCount: uint32 = 1
}

state Image
{
    handle: *any,
    desc: ImageDesc
}

enum ImageViewType: uint32
{
    View1D,
    View2D,
    View2DArray,
    View3D,
    Cube,
    CubeArray
}

enum ImageAspectFlags: uint32
{
    Color = 1 << 0,
    Depth = 1 << 1,
    Stencil = 1 << 2
}

state ImageViewDesc
{
    image: Image,
    type: ImageViewType,
    format: GPUFormat,
    aspect: ImageAspectFlags,
    subresource: ImageSubresource
}

state ImageView
{
    handle: *any,
    desc: ImageViewDesc
}

enum Filter: uint32
{
    Nearest,
    Linear
}

enum AddressMode: uint32
{
    Repeat,
    MirroredRepeat,
    ClampToEdge,
    ClampToBorder
}

enum BorderColor: uint32
{
    TransparentBlack,
    OpaqueBlack,
    OpaqueWhite
}

state SamplerDesc
{
    minFilter: Filter,
    magFilter: Filter,
    mipFilter: Filter,
    addressU: AddressMode,
    addressV: AddressMode,
    addressW: AddressMode,
    mipLodBias: float32,
    maxAnisotropy: float32 = 1.0,
    compareEnable: bool,
    compareOp: CompareOp,
    minLod: float32,
    maxLod: float32 = 1000.0,
    borderColor: BorderColor
}

state Sampler
{
    handle: *any
}
