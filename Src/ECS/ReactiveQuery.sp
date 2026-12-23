package ECS

enum OnComponent: uint32
{
    Enter,
    Remove
}

ReactiveQueryIterator IterateReactiveQuery(queryHandle: ReactiveQueryHandle, scene: Scene)
{
    componentSet: *SparseSet<Array<ReactiveQuery>> = null;
    switch (queryHandle.on)
    {
        case (OnComponent.Enter) componentSet = instance.componentEnterReactiveQueries@;
        case (OnComponent.Remove) componentSet = instance.componentEnterReactiveQueries@;
        default
        {
            assert false "Not a valid reactive query event kind";
        }
    }

    queries := componentSet.GetUnsafe(queryHandle.componentID);
    query := queries[queryHandle.id];
    entitySet := query.sceneToMatchedEntities.Get(scene.id);
    return ReactiveQueryIterator(entitySet);
}

state ReactiveQueryHandle
{
    id: uint32,
    componentID: uint32,
    on: OnComponent
}

state ReactiveQuery
{
    sceneToMatchedEntities := SparseSet<EntitySet>(),
    component: Component
}

ReactiveQuery::Update(scene: Scene, entity: Entity)
{
    sceneID := scene.id;
    if (!this.sceneToMatchedEntities.Has(sceneID))
    {
        this.sceneToMatchedEntities.Insert(sceneID, EntitySet());
    }
    this.sceneToMatchedEntities.GetUnsafe(sceneID).Insert(entity);
}

state ReactiveQueryIterator
{
    entitySet: *EntitySet
}

ReactiveQueryIterator::(entitySet: *EntitySet)
{
    this.entitySet = entitySet;
}

Iterator ReactiveQueryIterator::operator::in()
{
	return {null, 0};
}

bool ReactiveQueryIterator::next(it: Iterator)
{
    if (!this.entitySet) return false
	hasNext := this.entitySet.next(it);
    if (!hasNext) this.entitySet.Clear();
    return hasNext;
}

Entity ReactiveQueryIterator::current(it: Iterator)
{
	return this.entitySet.current(it);
}

ReactiveQueryHandle RegisterReactiveQuery<Type>(on: OnComponent)
{
    component := instance.GetComponent<Type>();
    componentID := component.id;
    
    query := ReactiveQuery();
    query.component = component;

    componentSet: *SparseSet<Array<ReactiveQuery>> = null;
    switch (on)
    {
        case (OnComponent.Enter) componentSet = instance.componentEnterReactiveQueries@;
        case (OnComponent.Remove) componentSet = instance.componentEnterReactiveQueries@;
        default
        {
            assert false "Not a valid reactive query event kind";
        }
    }

    if (!componentSet.Has(componentID))
    {
        componentSet.Insert(componentID, Array<ReactiveQuery>());
    }

    queryArr := componentSet.GetUnsafe(componentID);
    queryID := queryArr.Add(query);

    queryHandle := ReactiveQueryHandle();
    queryHandle.id = queryID;
    queryHandle.componentID = componentID;
    queryHandle.on = on;
    return queryHandle;
}

