package Renderer

import ECS
import Array
import SparseSet

meshEnterQuery := RegisterReactiveQuery<Mesh>(OnComponent.Enter);

scenePassName: string = "ScenePass";

state SceneMeshBatch
{
    meshes: Array<uint32>,
    
}

state SceneMeshBatches
{
    assetDefToBatch := SparseSet<SceneMeshBatch>()
}

RenderPass ScenePass()
{
    scenePass := RenderPass();

    scenePass.name = scenePassName;
    scenePass.Init = ScenePassInit;
    scenePass.Setup = ScenePassSetup;
    scenePass.Execute = ScenePassExecute;

    return scenePass; 
}

bool ScenePassInit(self: RenderPass, scene: Scene, rendererEntity: Entity, renderGraph: RenderGraph)
{
    log "Scene Pass Init";

    renderGraph.SetPassData<SceneMeshBatches>(SceneMeshBatches());

    return true;
}

bool ScenePassSetup(self: RenderPass, scene: Scene, rendererEntity: Entity, renderGraph: RenderGraph)
{
    log "Scene Pass Setup";

    return true;
}

ScenePassExecute(self: RenderPass, scene: Scene, rendererEntity: Entity, renderGraph: RenderGraph)
{
    log "Scene Pass Execute";

    sceneMeshBatches := renderGraph.GetPassData<SceneMeshBatches>();

    for (meshEntity in IterateReactiveQuery(meshEnterQuery, scene))
    {   
        mesh := scene.GetComponent<Mesh>(meshEntity);
        assetDefHandle := mesh.defHandle.id;

        if (!sceneMeshBatches.assetDefToBatch.Has(assetDefHandle))
        {
            sceneMeshBatches.assetDefToBatch.Insert(assetDefHandle, SceneMeshBatch());
        }

        meshBatch := sceneMeshBatches.assetDefToBatch.GetUnsafe(assetDefHandle);



    }

}