package Renderer

import ECS
import RenderComponents

initialized := false;

InitializeRendererEvents(device: *GPUDevice)
{
    if (initialized) return;

    initialized = true;

	renderResourceManager.Init(device);

    ECS.instance.events.On(
		MeshEntitySetEvent,
		::(sceneEntity: SceneEntity, data: *void)
		{
			// log "Mesh Entity Added";
			scene := sceneEntity.scene;
			entity := sceneEntity.entity;
			mesh := scene.GetComponent<Mesh>(entity);
			renderResourceManager.UploadMesh(scene, entity, mesh);
		}
	);

	ECS.instance.events.On(
		MeshEntityRemovedEvent,
		::(sceneEntity: SceneEntity, data: *void)
		{
			// log "Mesh Entity Removed";
			scene := sceneEntity.scene;
			entity := sceneEntity.entity;
			mesh := scene.GetComponent<Mesh>(entity);

		}
	);

	ECS.instance.events.On(
		MeshDeletedEvent,
		::(mesh: *Mesh, data: *void)
		{
			// log "Mesh Deleted";
		}
	);

	ECS.instance.events.On(
		ImageDeletedEvent,
		::(id: uint32, data: *void)
		{
			// log "Image Deleted";
		}
	);

	ECS.instance.events.On(
		GeometryVariableUpdateEvent,
		::(update: MeshPropertyUpdate, data: *void)
		{
			// log "Geometry variable update";
		}
	);

	ECS.instance.events.On(
		GeometryAttributeUpdateEvent,
		::(update: MeshPropertyUpdate, data: *void)
		{
			// log "Geometry attribute update";
		}
	);

	ECS.instance.events.On(
		MaterialVariableUpdateEvent,
		::(update: MeshPropertyUpdate, data: *void)
		{
			// log "Material variable update";
		}
	);

	ECS.instance.events.On(
		MaterialTextureUpdateEvent,
		::(update: MeshPropertyUpdate, data: *void)
		{
			// log "Material texture update";
		}
	);

	GetGlobalEventEmitter().On(
		SDL.EventType.WINDOW_RESIZED, 
		::(event: SDL.Event, data: *void) 
		{
			windowID := event.data.window.windowID;

			for (scene in ECS.Scenes())
			{
				for (ec in scene.Iterate<Renderer>())
				{
					renderer := ec.component;
					if (renderer.window.id == windowID)
					{
						log "Window Resized";
					}
				}
			}
		}
	);
}