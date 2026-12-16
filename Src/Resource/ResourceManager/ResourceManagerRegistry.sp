package Resource

resourceManagers := Map<uint32, *ResourceManager>();

*ResourceManager CreateResourceManager(
		name: [4]byte,
		initializeTypes: ::(*ResourceManager),
		onRelease: ::(ResourceHandle) = null
	)
{
	id := ((fixed name) as *uint32)~;
	assert id, "Resource manager name can be not null";

	resourceManager := new ResourceManager();
	resourceManager.id = id;
	resourceManager.onRelease = onRelease;

	initializeTypes(resourceManager);

	resourceManagers.Insert(id, resourceManager);

	return resourceManager;
}

*Resource<Type> GetResource<Type>(handle: ResourceHandle)
{
	resourceManager := resourceManagers[handle.manager]~;
	return resourceManager.GetResource<Type>(handle);
}

TakeResourceRef(handle: ResourceHandle)
{
	if (!handle.Valid()) return;
	resourceManager := resourceManagers[handle.manager]~;
	resourceManager.ReferenceResource(handle);
}

ReleaseResourceRef(handle: ResourceHandle)
{
	if (!handle.Valid()) return;
	resourceManager := resourceManagers[handle.manager]~;
	resourceManager.ReleaseResource(handle);
}

AddSubResource(parent: ResourceHandle, dependency: ResourceHandle)
{
	resourceManager := resourceManagers[parent.manager]~;
	resourceManager.AddSubResource(parent, dependency);
}

bool ResourceHasReference(handle: ResourceHandle)
{
	if (!handle.Valid()) return false;
	resourceManager := resourceManagers[handle.manager]~;
	return resourceManager.ResourceHasReference(handle);
}