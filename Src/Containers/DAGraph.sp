package DAGraph

import Array

state DAGNode<Data>
{
	data: Data,
}

state DAGraph<Data>
{
	roots: Array<*DAGNode<Data>>,
}