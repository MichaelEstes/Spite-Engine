package ECS

state EntityTagComponentIterator
{
	scene: *Scene,
	container: *BitSet,
	kind: ComponentKind
}

EntityTagComponentIterator::(scene: *Scene, componentKind: ComponentKind, 
							 container: *BitSet)
{
	this.scene = scene;
	this.container = container;
	this.kind = componentKind;
}

Iterator EntityTagComponentIterator::operator::in()
{
	if (!this.container) return {null, -1};
	return {this.container.GetMemory(), -1};
}

bool EntityTagComponentIterator::next(it: Iterator)
{
	if (!this.container) return false;
	return this.container.next(it);
}

Entity EntityTagComponentIterator::current(it: Iterator)
{
	return this.scene.RegisterEntity(it.index);
}