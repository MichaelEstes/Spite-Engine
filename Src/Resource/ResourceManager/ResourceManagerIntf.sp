package Resource

state ResourceArg<Type = any>
{
	manager: *ResourceManager,
	arg: *Type,
	key: ResourceKey,
	handle: ResourceHandle,
}

state ResourceManager
{
    resourceKeyToHandle := Map<ResourceKey, ResourceHandle, HashResourceKey, ResourceKeyEquals>(),
    resourceHandleToKey := Map<ResourceHandle, ResourceKey, HashResourceHandle, ResourceHandleEquals>(),
    resources := Map<*_Type, UntypedHandleSet>(),

    deleteCallbacks := Map<*_Type, ::(*any)>(),
    keyCallbacks := Map<*_Type, ::ResourceKey(*any)>(),
    loadCallbacks := Map<*_Type, ::(*ResourceArg<>, *Resource<any>)>(),

	onRelease: ::(ResourceHandle),

    subResources := HandleSet<Array<ResourceHandle>>();

	id: uint32
}

ResourceManager::RegisterResourceType<Type>(
    createKey: ::ResourceKey(*any),
    load: ::(*ResourceArg<>, *Resource<Type>)
)
{
    type := #typeof Type;
    resourceTypeSize := #sizeof Resource<Type>;

    this.resources.Insert(type, UntypedHandleSet(resourceTypeSize));
    this.deleteCallbacks.Insert(type, ::(valPtr: *Type) {
        delete valPtr~;
    });
    this.keyCallbacks.Insert(type, createKey);
    this.loadCallbacks.Insert(type, load);
}

ResourceHandle ResourceManager::LoadResource<Type>(arg: *any, root: ResourceHandle = ResourceHandle())
{
    resourceType := #typeof Type;
    assert this.keyCallbacks.Has(resourceType), "Create key function missing for type";
    assert this.resources.Has(resourceType), "Resources set missing for type";
    assert this.loadCallbacks.Has(resourceType), "Load callback missing for type";

    createKeyFunc := this.keyCallbacks.Find(resourceType)~;
	resourceKey := createKeyFunc(arg);
    resourceKey.root = root;

    if (this.resourceKeyToHandle.Has(resourceKey))
    {
        handle := this.resourceKeyToHandle.Find(resourceKey)~;
        delete resourceKey;
        return handle;
    }

    resourceSet := this.resources.Find(resourceType);
    resourceHandleValue := resourceSet.GetNext();

    resource := resourceHandleValue.value as *Resource<any>;
    resource~ = Resource<any>();
    resource.key = resourceKey;
    resource.refCount = Atomic<uint32>(0);
    resource.result = ResourceResult.Loading;

    handle := ResourceHandle();
    handle.type = resourceType;
	handle.id = resourceHandleValue.handle;
	handle.manager = this.id;

    resourceArg := ResourceArg<>();
    resourceArg.manager = this@;
    resourceArg.arg = arg;
    resourceArg.key = resourceKey;
    resourceArg.handle = handle;

    loadFunc := this.loadCallbacks.Find(resourceType)~;
    loadFunc(resourceArg@, resource);

    this.resourceKeyToHandle.Insert(resourceKey, handle);
    this.resourceHandleToKey.Insert(handle, resourceKey);

    if (root.Valid())
    {
        AddSubResource(root, handle);
    }

    return handle;
}

*Resource<Type> ResourceManager::GetResource<Type>(handle: ResourceHandle)
{
    if (!this.resources.Has(handle.type)) return null;

    resources := this.resources[handle.type];
    if (!resources.Has(handle.id)) return null;

    return resources.Get(handle.id) as *Resource<Type>;
}

ResourceManager::ReferenceResource(handle: ResourceHandle)
{
    if (!this.resources.Has(handle.type)) return;
    resource := this.GetResource<any>(handle);
    if (resource) resource.refCount.Add(1);
}

ResourceManager::DeleteResource(type: *_Type, val: *any)
{
    if (this.deleteCallbacks.Has(type))
    {
        deleteCallback := this.deleteCallbacks[type]~;
        deleteCallback(val);
    }
}

ResourceManager::ReleaseResource(handle: ResourceHandle)
{
    id := handle.id;
    type := handle.type;

    if (!this.resources.Has(type)) return;

    resources := this.resources[type]; 
    resource := resources.Get(id) as *Resource<any>;
    if (!resource) return;

    if (resource.refCount.Sub(1) == 1)
    {
        if (this.onRelease) this.onRelease(handle);

        resourceKey := resource.key;
        defer delete resourceKey;
        subResourceHandle := resource.subResourceHandle;
        this.DeleteResource(type, resource.data@);
        
        resources.Remove(id);
        this.resourceKeyToHandle.Remove(resourceKey);
        this.resourceHandleToKey.Remove(handle);

        if (subResourceHandle)
        {
            subResources := this.subResources.Get(subResourceHandle);
            if (subResources)
            {
                for (subResource in subResources)
                {
                    ReleaseResourceRef(subResource);
                }

                delete subResources~;
                this.subResources.Remove(subResourceHandle);
            }
        }
    }
}

ResourceManager::AddSubResource(root: ResourceHandle, child: ResourceHandle)
{
    dependencyType := child.type;

    parentResource := this.GetResource<any>(root);
    dependencyResource := GetResource<any>(child);

    if (!parentResource.subResourceHandle)
    {
        value := this.subResources.GetNext();
        parentResource.subResourceHandle = value.handle;
    }

    subResources := this.subResources.Get(parentResource.subResourceHandle);
    subResources.Add(child);

    TakeResourceRef(child);
}

bool ResourceManager::ResourceHasReference(handle: ResourceHandle)
{
	resource := this.GetResource<any>(handle);
    return resource.refCount.Load();
}
