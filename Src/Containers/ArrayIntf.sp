package Array

CountType SortedInsert<Type, CountType>(mem: *Type, count: *CountType, capacity: CountType, item: Type, compare: ::int(Type, Type), add: ::CountType(Type, *any), expand: ::*Type(*any), data: *any)
{
	if (count~ && compare(mem[count~ - 1]~, item) <= 0)
	{
		return add(item, data);
	}

	low := 0 as CountType;
	high := count~;
	while (low < high)
	{
		mid := low + (high - low) / 2;
		if (compare(mem[mid]~, item) > 0) high = mid;
		else low = mid + 1;
	}

	if (count~ >= capacity) mem = expand(data);

	i := count~;
	while (i > low)
	{
		mem[i]~ = mem[i - 1]~;
		i -= 1;
	}

	mem[low]~ = item;
	count~ = count~ + 1;
	return low;
}

CountType SortedInsertUnique<Type, CountType>(mem: *Type, count: *CountType, capacity: CountType, item: Type, compare: ::int(Type, Type), add: ::CountType(Type, *any), expand: ::*Type(*any), data: *any)
{
	if (!count~ || compare(mem[count~ - 1]~, item) < 0)
	{
		return add(item, data);
	}

	low := 0 as CountType;
	high := count~;
	while (low < high)
	{
		mid := low + (high - low) / 2;
		if (compare(mem[mid]~, item) < 0) low = mid + 1;
		else high = mid;
	}

	if (compare(mem[low]~, item) == 0) return low;

	if (count~ >= capacity) mem = expand(data);

	i := count~;
	while (i > low)
	{
		mem[i]~ = mem[i - 1]~;
		i -= 1;
	}

	mem[low]~ = item;
	count~ = count~ + 1;
	return low;
}

bool SortedRemove<Type, CountType>(mem: *Type, count: *CountType, item: Type, compare: ::int(Type, Type))
{
	low := 0 as CountType;
	high := count~;
	while (low < high)
	{
		mid := low + (high - low) / 2;
		if (compare(mem[mid]~, item) < 0) low = mid + 1;
		else high = mid;
	}

	if (low >= count~ || compare(mem[low]~, item) != 0) return false;

	while (low + 1 < count~)
	{
		mem[low]~ = mem[low + 1]~;
		low += 1;
	}

	count~ = count~ - 1;
	return true;
}

*Type SortedFind<Type, CountType>(mem: *Type, count: *CountType, item: Type, compare: ::int(Type, Type))
{
	low := 0 as CountType;
	high := count~;
	while (low < high)
	{
		mid := low + (high - low) / 2;
		if (compare(mem[mid]~, item) < 0) low = mid + 1;
		else high = mid;
	}

	if (low >= count~ || compare(mem[low]~, item) != 0) return null;

	return mem[low];
}

