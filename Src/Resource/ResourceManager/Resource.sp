package Resource

import Atomic
import UntypedHandleSet
import MurmurHash

InvalidResourceHandle := ResourceHandle();

enum ResourceResult: uint32
{
	Loading,
	Loaded,
	NotFound,
	LoadFailed,
	Released,
	Invalid
}

state ResourceHandle
{
    type: *_Type,

    id: uint32,
	manager: uint32
}

bool ResourceHandle::operator::==(right: ResourceHandle)
{
	return this.type == right.type &&
		   this.id == right.id &&
		   this.manager == right.manager;
}

bool ResourceHandle::Valid() => return this.id;

uint HashResourceHandle(resourceHandle: ResourceHandle)
{
	return MHash<ResourceHandle>(resourceHandle);
}

bool ResourceHandleEquals(left: ResourceHandle, right: ResourceHandle)
{
	return left == right;
}

state ResourceKey
{
	root: ResourceHandle,
	value: ?{
		name: string,
		id: uint
	}
}

ResourceKey::(name: string, root: ResourceHandle = InvalidResourceHandle)
{
	assert name.count, "Resource keys cannot be empty";
	this.root = root;
	this.value.name = name;
}

ResourceKey::(id: uint, root: ResourceHandle = InvalidResourceHandle)
{
	this.root = root;
	zero_out_bytes(this.value@, #sizeof this.value);
	this.value.id = id;
}

ResourceKey::delete
{
	if (this.IsString()) delete this.value.name;
}

bool ResourceKey::IsString()
{
	return (this.value as [2]uint)[1];
}

uint HashResourceKey(resourceKey: ResourceKey)
{
	rootHash := HashResourceHandle(resourceKey.root);
	if (resourceKey.IsString())
	{
		return DefaultHash<string>(resourceKey.value.name) ^ rootHash;
	}

	return MHash<ResourceKey>(resourceKey);
}

bool ResourceKeyEquals(left: ResourceKey, right: ResourceKey)
{
	if (!(left.root == right.root)) return false;

	if (left.IsString())
	{
		if (right.IsString())
		{
			return left.value.name == right.value.name;
		}

		return false;
	}

	return left.value.id == right.value.id;
}

state Resource<Type>
{
    key: ResourceKey,
    refCount: Atomic<uint32>,
    result: ResourceResult,
	subResourceHandle: uint32,

    data: Type 
}