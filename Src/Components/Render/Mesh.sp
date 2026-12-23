package RenderComponents

import ECS
import RHI
import Array
import Event
import Resource
import ImageManager

MeshEntitySetEvent := RegisterEvent<SceneEntity>();
MeshEntityRemovedEvent := RegisterEvent<SceneEntity>();
MeshDeletedEvent := RegisterEvent<*Mesh>();

state MeshPropertyUpdate
{
    sceneEntity: SceneEntity,
    index: uint32
}

GeometryVariableUpdateEvent := RegisterEvent<MeshPropertyUpdate>();
GeometryAttributeUpdateEvent := RegisterEvent<MeshPropertyUpdate>();

MaterialVariableUpdateEvent := RegisterEvent<MeshPropertyUpdate>();
MaterialTextureUpdateEvent := RegisterEvent<MeshPropertyUpdate>();


UpdatedMeshGeoVariable(scene: Scene, entity: Entity, index: uint32)
{
    event := MeshPropertyUpdate();
    event.sceneEntity = SceneEntity(scene@, entity);
    event.index = index;
    ECS.instance.events.Emit<MeshPropertyUpdate>(GeometryVariableUpdateEvent, event);
}

UpdatedMeshAttribute(scene: Scene, entity: Entity, index: uint32)
{
    event := MeshPropertyUpdate();
    event.sceneEntity = SceneEntity(scene@, entity);
    event.index = index;
    ECS.instance.events.Emit<MeshPropertyUpdate>(GeometryAttributeUpdateEvent, event);
}

UpdatedMeshMatVariable(scene: Scene, entity: Entity, index: uint32)
{
    event := MeshPropertyUpdate();
    event.sceneEntity = SceneEntity(scene@, entity);
    event.index = index;
    ECS.instance.events.Emit<MeshPropertyUpdate>(MaterialVariableUpdateEvent, event);
}

UpdatedMeshTexture(scene: Scene, entity: Entity, index: uint32)
{
	event := MeshPropertyUpdate();
    event.sceneEntity = SceneEntity(scene@, entity);
    event.index = index;
    ECS.instance.events.Emit<MeshPropertyUpdate>(MaterialTextureUpdateEvent, event);
}

state ShaderVariables
{
    data: *void,
    gpuHandle: uint32
}

state Mesh
{
	geometry: Geometry,
    material: Material,

	resourceHandle: ResourceHandle,
    defHandle: AssetDefHandle,
    
	gpuResourceID: uint32,
    gpuInstanceID: uint32
}

Mesh::(defHandle: AssetDefHandle)
{
    this.defHandle = defHandle;
    this.geometry = Geometry(defHandle);
    this.material = Material(defHandle);
}

Mesh::(defHandle: AssetDefHandle, resourceHandle: ResourceHandle)
{
    this.defHandle = defHandle;
	this.resourceHandle = resourceHandle;
    this.geometry = Geometry(defHandle);
    this.material = Material(defHandle);
}

Mesh::delete
{
	if (!ResourceHasReference(this.resourceHandle)) 
    {
		ECS.instance.events.Emit<*Mesh>(MeshDeletedEvent, this@);
		delete this.geometry;
		delete this.material;
    }
}

Mesh::Init()
{
	// Mesh resources are owned by a resource manager
	if (this.resourceHandle.Valid()) return;

	for (textureMap in this.material.textures)
	{
		TakeResourceRef(textureMap.texture.imageHandle);
	}
}

MeshComponent := ECS.RegisterComponent<Mesh>(
	ComponentKind.Common,
	::(scene: Scene, entity: Entity, mesh: *Mesh)
	{
		ECS.instance.events.Emit<SceneEntity>(MeshEntityRemovedEvent, SceneEntity(scene@, entity));
		delete mesh~;
	}
	::(scene: Scene, entity: Entity, mesh: *Mesh)
	{
		ECS.instance.events.Emit<SceneEntity>(MeshEntitySetEvent, SceneEntity(scene@, entity));
	}
);