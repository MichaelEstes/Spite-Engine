package TypeMap

import Arena

state TypeMap
{
	typePtrMap := Map<*_Type, *void>(),
	arena := Arena()
}

TypeMap::delete
{
	delete this.typePtrMap;
	delete this.arena;
}

TypeMap::Insert<Type>(value: Type)
{
	type := #typeof Type;
	if (this.typePtrMap.Has(type))
	{
		valuePtr := this.typePtrMap[type]~ as *Type;
		valuePtr~ = value;
		return;
	}
	
	valuePtr := this.arena.Insert<Type>(value);
	this.typePtrMap.Insert(type, valuePtr);
}

bool TypeMap::Has<Type>()
{
	type := #typeof Type;
	return this.typePtrMap.Has(type);
}

*Type TypeMap::Get<Type>()
{
	type := #typeof Type;
	return this.typePtrMap[type]~;
}