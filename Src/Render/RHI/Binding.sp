package RHI

import Array

enum BindingType: uint32
{
    Sampler = 0,
    CombinedImageSampler = 1,
    SampledImage = 2,
    StorageImage = 3,
    UniformBuffer = 6,
    StorageBuffer = 7
}

MaxDescriptorCount := uint32(-1);

state BindingLayoutItem
{
    slot: uint32,
    type: BindingType,
    count: uint32 = 1
}

state BindingLayoutDesc
{
    stages: ShaderStageFlags,
    items: Array<BindingLayoutItem>
}

BindingLayoutDesc::delete
{
    delete this.items;
}

state BindlessLayoutDesc
{
    stages: ShaderStageFlags,
    firstSlot: uint32,
    maxCapacity: uint32 = MaxDescriptorCount,
    types: Array<BindingType>
}

BindlessLayoutDesc::delete
{
    delete this.types;
}

state BindingLayout
{
    handle: *any,
    bindless: bool
}

state BindingSetItem
{
    info: ?{
        buffer: {
            buffer: Buffer,
            offset: uint64,
            range: uint64
        },
        image: {
            view: ImageView,
            sampler: Sampler
        }
    },

    slot: uint32,
    arrayElement: uint32,
    type: BindingType
}

state BindingSetDesc
{
    items: Array<BindingSetItem>
}

BindingSetDesc::delete
{
    delete this.items;
}

state BindingSet
{
    handle: *any,
    layout: BindingLayout
}

state DescriptorTable
{
    handle: *any,
    layout: BindingLayout,
    capacity: uint32
}

state DescriptorPoolDesc
{
    maxSets: uint32,
    uniformBufferCount: uint32,
    storageBufferCount: uint32,
    sampledImageCount: uint32,
    storageImageCount: uint32,
    samplerCount: uint32,
    combinedImageSamplerCount: uint32
}

state DescriptorPool
{
    handle: *any
}
