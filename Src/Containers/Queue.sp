package Queue

import ArrayView

state Queue<Type, InitialCapacity = 16>
{
	mem: Allocator<Type>
	front: uint32,
	back: uint32
	count: uint32,
	capacity: uint32
}

Queue::()
{
	this.mem.Alloc(InitialCapacity);
	this.capacity = InitialCapacity;
}

Queue::(size: uint32)
{
	this.mem.Alloc(size);
	this.capacity = size;
}

Queue::delete
{
	this.mem.Dealloc(this.capacity);
}

Queue::Enqueue(value: Type)
{
	if(this.count >= this.capacity) this.Expand();	

	this.mem[this.back]~ = value;
	this.back = (this.back + 1) % this.capacity;
	this.count += 1;
}

Type Queue::Dequeue()
{
	assert this.count != 0, "Cannot dequeue from an empty queue";

	value := this.mem[this.front]~;
	this.front = (this.front + 1) % this.capacity;
	this.count -= 1;
	return value;
}

*Type Queue::Peak()
{
	if (this.count == 0) return null;

	return this.mem[this.front];
}

bool Queue::Has(item: Type, equals: ::bool(Type, Type) = DefaultEqual<Type>)
{
	for (i .. this.count)
	{
		index := (this.front + i) % this.capacity;
		arrItem := this.mem[index]~;
		if (equals(arrItem, item)) return true;
	}

	return false;
}

Queue::Expand()
{
	this.SizeTo((this.capacity + 1) * 2);
}

Queue::ExpandAtLeastTo(size: uint)
{
	capacity := this.capacity;
	while (capacity < size) capacity = (capacity + 1) * 2;
	this.SizeTo(capacity);
}

Queue::SizeTo(capacity: uint)
{
	mem := Allocator<Type>().Alloc(capacity);
	for (i .. this.count)
	{
		index := (this.front + i) % this.capacity;
		mem[i]~ = this.mem[index]~;
	}

	this.mem.Dealloc(this.capacity);
	this.mem = mem;
	this.front = 0;
	this.back = this.count;
	this.capacity = capacity;
}

Queue::Clear()
{
	this.count = 0;
	this.back = 0;
	this.front = 0;
}