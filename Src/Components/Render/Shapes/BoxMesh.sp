package RenderComponents

import Array
import ArrayView
import Vec
import ECS
import Transform
import RenderAssetDef
import Common

state BoxMesh
{
    color: Color,
    width: float32,
    height: float32,
    depth: float32
}

BoxMesh::(width: float32, height: float32, depth: float32, color: Color)
{
    this.color = color;
    this.width = width;
    this.height = height;
    this.depth = depth;
}

BoxMeshComponent := ECS.RegisterComponent<BoxMesh>(
    ComponentKind.Sparse,
    null,
    ::(scene: Scene, entity: Entity, boxMesh: *BoxMesh)
    {
        scene.RemoveComponent<Mesh>(entity);

        halfWidth := boxMesh.width * 0.5;
        halfHeight := boxMesh.height * 0.5;
        halfDepth := boxMesh.depth * 0.5;

        positions := Array<Vec3>(
            Vec3:[
                Vec3(-halfWidth, -halfHeight, -halfDepth),
                Vec3(halfWidth, -halfHeight, -halfDepth),
                Vec3(-halfWidth, halfHeight, -halfDepth),
                Vec3(halfWidth, halfHeight, -halfDepth),
                Vec3(-halfWidth, -halfHeight, halfDepth),
                Vec3(halfWidth, -halfHeight, halfDepth),
                Vec3(-halfWidth, halfHeight, halfDepth),
                Vec3(halfWidth, halfHeight, halfDepth)
            ]
        );
        indices := Array<uint16>(
            uint16:[
                4, 5, 6, 6, 5, 7,
                1, 0, 3, 3, 0, 2,
                0, 4, 2, 2, 4, 6,
                5, 1, 7, 7, 1, 3,
                6, 7, 2, 2, 7, 3,
                0, 1, 4, 4, 1, 5
            ]
        );

        mesh := Mesh(AssetDefNameToHandle("Unlit"));
        mesh.geometry.topologyKind = TopologyKind.TriangleList;
        mesh.geometry.indexKind = IndexKind.I16;

        mesh.geometry.SetAttribute<Vec3>("position", Attribute<Vec3>(positions));
        mesh.geometry.SetIndices(Attribute<uint16>(indices));
        
        mesh.material.SetVariable<Color>("color", boxMesh.color);

        scene.SetComponent<Mesh>(entity, mesh);
    }
);
