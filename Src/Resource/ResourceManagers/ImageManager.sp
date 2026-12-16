package ImageManager

import Resource
import RenderComponents
import Image
import SDL
import ECS
import Event

ImageDeletedEvent := RegisterEvent<uint32>();

state ImageResource
{
	image: *SDL.Surface
}

state ImageResourceArg
{
	uri: string,
	basePath: string,
	uriIsImage := false
}

ImageResourceManager := Resource.CreateResourceManager(
	['i', 'm', 'g', '_'],
	::(manager: *ResourceManager) {
		manager.RegisterResourceType<ImageResource>(CreateImageKey, ImageManagerLoad);
	},
	::(handle: ResourceHandle) {
		ECS.instance.events.Emit<uint32>(ImageDeletedEvent, handle.id);
		resource := Resource.GetResource<ImageResource>(handle);
		SDL.DestroySurface(resource.data.image);
	}
);

ResourceKey CreateImageKey(param: *ImageResourceArg)
{
	if (param.uriIsImage)
	{
		return ResourceKey(param.uri.mem as uint);
	}

	return ResourceKey(OS.JoinPaths([param.basePath, param.uri]));
}

ImageManagerLoad(resourceArg: *ResourceArg<ImageResourceArg>, resource: *Resource<ImageResource>)
{
	param := resourceArg.arg;

	uri := param.uri;
	uriIsImage := param.uriIsImage;

	resourceData := resource.data;

	if (uriIsImage)
	{
		resourceData.image = Image.CreateTextureImage(uri[0], uri.count);
	}
	else if (File.IsDataURI(uri))
    {

    }
    else
    {
		path := resourceArg.key.value.name;
		resourceData.image = Image.LoadTextureImage(path);
	}

	resource.result = ResourceResult.Loaded;
}

ResourceHandle LoadImageResource(uri: string, basePath: string = "", parent: ResourceHandle = InvalidResourceHandle)
{
	textureParam := ImageResourceArg();
	textureParam.uri = uri;
	textureParam.basePath = basePath;

	return ImageResourceManager.LoadResource<ImageResource>(textureParam@, parent);
}

ResourceHandle CreateImageResource(imageData: string, basePath: string = "", parent: ResourceHandle = InvalidResourceHandle)
{
	textureParam := ImageResourceArg();
	textureParam.uri = imageData;
	textureParam.basePath = basePath;
	textureParam.uriIsImage = true;

	return ImageResourceManager.LoadResource<ImageResource>(textureParam@, parent);
}
