package RHI

import Array

enum ShaderStageFlags: uint32
{
    Vertex = 1 << 0,
    Fragment = 1 << 4,
    Compute = 1 << 5,
    Task = 1 << 6,
    Mesh = 1 << 7,
    RayGen = 1 << 8,
    AnyHit = 1 << 9,
    ClosestHit = 1 << 10,
    Miss = 1 << 11,
    Intersection = 1 << 12,
    Callable = 1 << 13,
    AllGraphics = ShaderStageFlags.Vertex | 
                  ShaderStageFlags.Fragment | 
                  ShaderStageFlags.Task | 
                  ShaderStageFlags.Mesh,
    All = 0x7FFFFFFF
}

state ShaderDesc
{
    code: Array<byte>
}

ShaderDesc::delete
{
    delete this.code;
}

state ShaderBinding
{
    set: uint32,
    slot: uint32,
    type: BindingType,
    count: uint32
}

state ShaderReflection
{
    entryPoint: string,
    bindings: Array<ShaderBinding>,
    pushConstants: Array<PushConstantRange>
}

ShaderReflection::delete
{
    delete this.entryPoint;
    delete this.bindings;
    delete this.pushConstants;
}

state Shader
{
    handle: *any,
    stage: ShaderStageFlags,
    reflection: ShaderReflection
}

Shader::delete
{
    delete this.reflection;
}
