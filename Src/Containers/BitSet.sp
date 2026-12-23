package BitSet

import Atomic

itemSize := #sizeof uint;
bitsInByte := 8;
itemBits := itemSize * bitsInByte;

state BitSet
{
	itemCount: uint,
	mem: ?{
		alloc: ZeroedAllocator<uint>,
		bytes: uint
	}
}

BitSet::()
{
	this = BitSet(itemBits);
}

BitSet::(count: uint)
{
	this.itemCount = (count + (itemBits - 1)) / itemBits;

	if (this.IsAllocated())
	{
		this.mem.alloc.Alloc(this.itemCount);
	}
	else
	{
		this.itemCount = #sizeof this.mem.bytes / itemSize;
		this.mem.bytes = uint(0);
	}
}

BitSet::delete 
{
	if (this.IsAllocated())
	{
		this.mem.alloc.Dealloc(this.itemCount);
	}
}

Iterator BitSet::operator::in()
{
	return {this.GetMemory(), -1};
}

bool BitSet::next(it: Iterator)
{
	it.index += 1;
	mem := it.current as *uint;
	blockIndex := it.index / itemBits;
	if (blockIndex >= this.itemCount) return false;

	word := mem[blockIndex]~ & (^uint(0) << this.GetBlockOffset(it.index));
	while (word == uint(0))
	{
		blockIndex += 1;
		if (blockIndex >= this.itemCount) return false;
		word = mem[blockIndex]~;
	}

	it.index = blockIndex * itemBits + ctz(word);
	return true;
}

uint BitSet::current(it: Iterator)
{
	return it.index;
}

BitSet::Resize(count: uint)
{
	this.CheckResize(count);
}

bool BitSet::IsAllocated() =>
{
	return this.itemCount > 1;
}

*uint BitSet::GetMemory() =>
{
	start := null as *uint;
	if (this.IsAllocated())
	{
		start = this.mem.alloc[0];
	}
	else
	{
		start = this.mem.bytes@;
	}

	return start;
}

*uint BitSet::GetBlockPtr(itemIndex: uint)
{
	start := this.GetMemory();

	blockOffset := itemIndex / itemBits;
	return start[blockOffset];
}

ubyte BitSet::GetBlockOffset(itemIndex: uint) => itemIndex % itemBits;

bool BitSet::operator::[](i: uint)  
{ 
	if(!this.Inbounds(i)) return false;
	block := this.GetBlockPtr(i)~;
	offset :=  this.GetBlockOffset(i);
	return (block >> offset) & 1;
}

bool BitSet::Inbounds(i: uint) => i < this.itemCount * itemBits;

BitSet::CheckResize(i: uint)
{
	if(!this.Inbounds(i))
	{
		resizedItemCount := Math.Max(this.itemCount * 2, i / itemBits + 1);
		if (this.IsAllocated())
		{
			this.mem.alloc.Resize(resizedItemCount, this.itemCount);
		}
		else
		{
			bytes := this.mem.bytes;
			this.mem.alloc.Alloc(resizedItemCount);
			copy_bytes(this.mem.alloc[0], bytes@, #sizeof this.mem.bytes);
		}

		this.itemCount = resizedItemCount;
	}
}

BitSet::Set(i: uint)
{
	this.CheckResize(i);
	block := this.GetBlockPtr(i);
	offset := this.GetBlockOffset(i);
	block~ = block~ | (uint(1) << offset);
}

BitSet::AtomicSet(i: uint)
{
	this.CheckResize(i);
	offset := this.GetBlockOffset(i);
	mask := uint(1) << offset;
	atomicValue := this.GetBlockPtr(i) as *Atomic<uint>;

	while (1)
	{
		expected := atomicValue.Load(MemoryOrder.Relaxed);
		value := expected | mask;

		if (expected == value)
		{
			return;
		}

		if (atomicValue.CompareExchange(expected@, value, MemoryOrder.Sequential, MemoryOrder.Relaxed))
		{
			return;
		}
	}
}

BitSet::Clear(i: uint)
{
	if(!this.Inbounds(i)) return;
	block := this.GetBlockPtr(i);
	offset := this.GetBlockOffset(i);
	block~ = block~ &^ (uint(1) << offset);
}

BitSet::AtomicClear(i: uint)
{
	if(!this.Inbounds(i)) return;
	offset := this.GetBlockOffset(i);
	mask := uint(1) << offset;
	atomicValue := this.GetBlockPtr(i) as *Atomic<uint>;

	while (1)
	{
		expected := atomicValue.Load(MemoryOrder.Relaxed);
		value := expected &^ mask;

		if (expected == value)
		{
			return;
		}

		if (atomicValue.CompareExchange(expected@, value, MemoryOrder.Sequential, MemoryOrder.Relaxed))
		{
			return;
		}
	}
}

BitSet::Toggle(i: uint)
{
	this.CheckResize(i);
	block := this.GetBlockPtr(i);
	offset := this.GetBlockOffset(i);
	block~ = block~ ^ (uint(1) << offset);
}

BitSet::AtomicToggle(i: uint)
{
	this.CheckResize(i);
	offset := this.GetBlockOffset(i);
	atomicValue := this.GetBlockPtr(i) as *Atomic<uint>;
	atomicValue.XOr(uint(1) << offset);
}

BitSet BitSet::Clone()
{
	cloned := BitSet(this.itemCount * itemBits);
	byteCount := this.itemCount * itemSize;
	copy_bytes(cloned.GetMemory(), this.GetMemory(), byteCount);

	return cloned;
}

BitSet::ClearAll()
{
	byteCount := this.itemCount * itemSize;
	zero_out_bytes(this.GetMemory(), byteCount);
}

uint BitSet::CountOfSetBits()
{
	count := uint(0);
	start := this.GetMemory();
	for (i .. this.itemCount)
	{
		value := start[i]~;
		count += popcount(value);
	}

	return count;
}
