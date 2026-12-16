package RenderComponents

import Array
import ArrayView
import Vec
import ECS
import Transform
import RenderAssetDef
import Common

state LineMesh
{
    start: Vec3,
    end: Vec3,
    color: Color,
    thickness: float32 = 1.0
}

LineMesh::(start: Vec3, end: Vec3, color: Color, thickness: float32 = 1.0)
{
    this.start = start;
    this.end = end;
    this.color = color;
    this.thickness = thickness;
}

BuildThinLine(entity: Entity, lineMesh: *LineMesh, scene: Scene)
{
    positions := Array<Vec3>(Vec3:[lineMesh.start, lineMesh.end]);
    indices := Array<uint16>(uint16:[0, 1]);

    mesh := Mesh(AssetDefNameToHandle("Unlit"));
    mesh.geometry.topologyKind = TopologyKind.LineList;
    mesh.geometry.indexKind = IndexKind.I16;

    mesh.geometry.SetAttribute<Vec3>("position", Attribute<Vec3>(positions));
    mesh.geometry.SetIndices(Attribute<uint16>(indices));

    mesh.material.SetVariable<Color>("color", lineMesh.color);

    scene.SetComponent<Transform>(entity, Transform());
    scene.SetComponent<Mesh>(entity, mesh);
}

BuildThickLine(entity: Entity, lineMesh: *LineMesh, scene: Scene)
{
    positions := Array<Vec3>(Vec3:[lineMesh.start, lineMesh.start, lineMesh.end, lineMesh.end]);
    otherEnds := Array<Vec3>(Vec3:[lineMesh.end, lineMesh.end, lineMesh.start, lineMesh.start]);
    sides := Array<float32>(float32:[1.0, -1.0, 1.0, -1.0]);
    indices := Array<uint16>(uint16:[0, 1, 2, 2, 1, 3]);

    mesh := Mesh(AssetDefNameToHandle("ThickLine"));
    mesh.geometry.topologyKind = TopologyKind.TriangleList;
    mesh.geometry.indexKind = IndexKind.I16;

    mesh.geometry.SetAttribute<Vec3>("position", Attribute<Vec3>(positions));
    mesh.geometry.SetAttribute<Vec3>("otherEnd", Attribute<Vec3>(otherEnds));
    mesh.geometry.SetAttribute<float32>("side", Attribute<float32>(sides));
    mesh.geometry.SetIndices(Attribute<uint16>(indices));

    mesh.material.SetVariable<Color>("color", lineMesh.color);
    mesh.material.SetVariable<Color>("thickness", lineMesh.thickness);

    scene.SetComponent<Transform>(entity, Transform());
    scene.SetComponent<Mesh>(entity, mesh);
}

LineMeshComponent := ECS.RegisterComponent<LineMesh>(
    ComponentKind.Sparse,
    null,
    ::(entity: Entity, lineMesh: *LineMesh, scene: Scene)
    {
        scene.RemoveComponent<Mesh>(entity);

        if (lineMesh.thickness > 1.0)
        {
            BuildThickLine(entity, lineMesh, scene);
        }
        else
        {
            BuildThinLine(entity, lineMesh, scene);
        }
    }
);
