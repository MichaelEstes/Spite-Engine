package RHI

import Array

enum PipelineStageFlags: uint64
{
    None = 0,
    IndirectArguments = 1 << 1,
    VertexInput = 1 << 2,
    VertexShader = 1 << 3,
    TaskShader = 1 << 19,
    MeshShader = 1 << 20,
    FragmentShader = 1 << 7,
    DepthStencil = (1 << 8) | (1 << 9),
    ColorOutput = 1 << 10,
    ComputeShader = 1 << 11,
    RayTracingShader = 1 << 21,
    AccelerationStructureBuild = 1 << 25,
    Copy = 1 << 32,
    Resolve = 1 << 33,
    Blit = 1 << 34,
    Clear =  1 << 35

    AllTransfer = 1 << 12,
    Host = 1 << 14,
    AllGraphics = 1 << 15,
    All = 1 << 16
}

enum PrimitiveTopology: uint32
{
    PointList,
    LineList,
    LineStrip,
    TriangleList,
    TriangleStrip
}

enum FillMode: uint32
{
    Solid,
    Wireframe
}

enum CullMode: uint32
{
    None,
    Front,
    Back
}

enum FrontFace: uint32
{
    CounterClockwise,
    Clockwise
}

enum CompareOp: uint32
{
    Never,
    Less,
    Equal,
    LessOrEqual,
    Greater,
    NotEqual,
    GreaterOrEqual,
    Always
}

enum StencilOp: uint32
{
    Keep,
    Zero,
    Replace,
    IncrementAndClamp,
    DecrementAndClamp,
    Invert,
    IncrementAndWrap,
    DecrementAndWrap
}

enum BlendFactor: uint32
{
    Zero,
    One,
    SrcColor,
    OneMinusSrcColor,
    DstColor,
    OneMinusDstColor,
    SrcAlpha,
    OneMinusSrcAlpha,
    DstAlpha,
    OneMinusDstAlpha
}

enum BlendOp: uint32
{
    Add,
    Subtract,
    ReverseSubtract,
    Min,
    Max
}

enum ColorWriteMask: uint32
{
    R = 1 << 0,
    G = 1 << 1,
    B = 1 << 2,
    A = 1 << 3,
    All = ColorWriteMask.R | ColorWriteMask.G | ColorWriteMask.B | ColorWriteMask.A
}

enum VertexInputRate: uint32
{
    Vertex,
    Instance
}

state VertexBinding
{
    binding: uint32,
    stride: uint32,
    inputRate: VertexInputRate
}

state VertexAttribute
{
    location: uint32,
    binding: uint32,
    format: GPUFormat,
    offset: uint32
}

state RasterState
{
    fillMode: FillMode,
    frontFace: FrontFace,
    depthClamp: bool,
    depthBias: float32,
    depthBiasSlope: float32,
    depthBiasClamp: float32
}

state StencilOpState
{
    failOp: StencilOp,
    passOp: StencilOp,
    depthFailOp: StencilOp,
    compareOp: CompareOp = CompareOp.Always,
    readMask: uint32 = 0xFF,
    writeMask: uint32 = 0xFF,
    reference: uint32
}

state DepthStencilState
{
    depthTest: bool = true,
    depthWrite: bool = true,
    depthCompare: CompareOp = CompareOp.Less,
    stencilEnable: bool,
    front: StencilOpState,
    back: StencilOpState
}

state BlendAttachment
{
    enable: bool,
    srcColor: BlendFactor = BlendFactor.One,
    dstColor: BlendFactor = BlendFactor.Zero,
    colorOp: BlendOp,
    srcAlpha: BlendFactor = BlendFactor.One,
    dstAlpha: BlendFactor = BlendFactor.Zero,
    alphaOp: BlendOp,
    writeMask: ColorWriteMask = ColorWriteMask.All
}

state PushConstantRange
{
    stages: ShaderStageFlags,
    offset: uint32,
    size: uint32
}

state PipelineLayoutDesc
{
    bindingLayouts: Array<BindingLayout>,
    pushConstants: Array<PushConstantRange>
}

PipelineLayoutDesc::delete
{
    this.bindingLayouts.Free();
    delete this.pushConstants;
}

state PipelineLayout
{
    handle: *any
}

state GraphicsPipelineDesc
{
    shaders: Array<Shader>,
    layout: PipelineLayout,

    vertexBindings: Array<VertexBinding>,
    vertexAttributes: Array<VertexAttribute>,
    topology: PrimitiveTopology = PrimitiveTopology.TriangleList,

    raster: RasterState,
    depthStencil: DepthStencilState,
    blend: Array<BlendAttachment>,

    colorFormats: Array<GPUFormat>,
    depthFormat: GPUFormat,
    samples: SampleCount = SampleCount.One
}

GraphicsPipelineDesc::delete
{
    this.shaders.Free();
    delete this.vertexBindings;
    delete this.vertexAttributes;
    delete this.blend;
    delete this.colorFormats;
}

state GraphicsPipeline
{
    handle: *any,
    layout: PipelineLayout
}

state ComputePipelineDesc
{
    shader: Shader,
    layout: PipelineLayout
}

state ComputePipeline
{
    handle: *any,
    layout: PipelineLayout
}
