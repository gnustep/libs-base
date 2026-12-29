#import "Foundation/Foundation.h"
#import "GNUstepBase/GSMinHeap.h"
#import "Testing.h"

static BOOL
checkHeap(GSMinHeap *heap, NSArray *expected)
{
  NSUInteger i, count = [expected count];

  if ([heap count] != count)
    return NO;

  for (i = 0; i < count; i++)
    {
      id actual = [heap pop];

      if (![actual isEqual: [expected objectAtIndex: i]])
        return NO;
    }

  return ([heap count] == 0);
}

static void
testSortedArrayIntoEmptyHeap()
{
  GSMinHeap	*heap;
  NSArray	*values;

  heap = [[GSMinHeap alloc] init];
  values = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 1],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 5],
    nil];

  PASS([heap addSortedObjectsFromArray: values],
    "Add sorted array to empty heap")

  PASS(checkHeap(heap, values),
    "Pop objects from heap in sorted order")

  DESTROY(heap);
}

static void
testSortedArrayWithoutHeapification()
{
  GSMinHeap *heap;
  NSArray *expected;

  heap = [[GSMinHeap alloc] init];

  [heap push: [NSNumber numberWithInt: 1]];
  [heap push: [NSNumber numberWithInt: 3]];
  [heap push: [NSNumber numberWithInt: 4]];

  PASS(([heap addSortedObjectsFromArray:
    [NSArray arrayWithObjects:
      [NSNumber numberWithInt: 10],
      [NSNumber numberWithInt: 11],
      [NSNumber numberWithInt: 12],
      nil]]),
    "Add sorted objects above existing heap elements")

  expected = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 1],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 10],
    [NSNumber numberWithInt: 11],
    [NSNumber numberWithInt: 12],
    nil];

  PASS(checkHeap(heap, expected),
    "Heap remains valid after append without heapification")

  DESTROY(heap);
}

static void
testSortedArrayWithHeapification()
{
  GSMinHeap *heap;
  NSArray *values;
  NSArray *expected;

  heap = [[GSMinHeap alloc] init];

  [heap push: [NSNumber numberWithInt: 10]];
  [heap push: [NSNumber numberWithInt: 20]];
  [heap push: [NSNumber numberWithInt: 30]];

  values = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 1],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 5],
    nil];

  PASS([heap addSortedObjectsFromArray: values],
    "Add sorted objects requiring heapification")

  expected = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 1],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 5],
    [NSNumber numberWithInt: 10],
    [NSNumber numberWithInt: 20],
    [NSNumber numberWithInt: 30],
    nil];

  PASS(checkHeap(heap, expected),
    "Heap property restored after heapification")

  DESTROY(heap);
}

static void
testSortedArrayWithMixedValues()
{
  GSMinHeap *heap;
  NSArray *values;
  NSArray *expected;

  heap = [[GSMinHeap alloc] init];

  [heap push: [NSNumber numberWithInt: 5]];
  [heap push: [NSNumber numberWithInt: 10]];
  [heap push: [NSNumber numberWithInt: 15]];
  [heap push: [NSNumber numberWithInt: 20]];

  values = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 7],
    [NSNumber numberWithInt: 12],
    [NSNumber numberWithInt: 18],
    [NSNumber numberWithInt: 25],
    nil];

  PASS([heap addSortedObjectsFromArray: values],
    "Add mixed sorted values")

  expected = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 5],
    [NSNumber numberWithInt: 7],
    [NSNumber numberWithInt: 10],
    [NSNumber numberWithInt: 12],
    [NSNumber numberWithInt: 15],
    [NSNumber numberWithInt: 18],
    [NSNumber numberWithInt: 20],
    [NSNumber numberWithInt: 25],
    nil];

  PASS(checkHeap(heap, expected),
    "Mixed values produce correctly ordered heap")

  DESTROY(heap);
}

static void
testSortedArrayWithDuplicates()
{
  GSMinHeap *heap;
  NSArray *values;
  NSArray *expected;

  heap = [[GSMinHeap alloc] init];

  [heap push: [NSNumber numberWithInt: 2]];
  [heap push: [NSNumber numberWithInt: 4]];

  values = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 1],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 4],
    nil];

  PASS([heap addSortedObjectsFromArray: values],
    "Add sorted array containing duplicates")

  expected = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 1],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 4],
    nil];

  PASS(checkHeap(heap, expected),
    "All duplicate objects are returned")

  DESTROY(heap);
}

static void
testEmptyAndSingleElementArrays()
{
  GSMinHeap *heap;

  heap = [[GSMinHeap alloc] init];

  PASS([heap addSortedObjectsFromArray: [NSArray array]],
    "Add empty array")

  PASS([heap count] == 0,
    "Empty array leaves heap unchanged")

  PASS([heap addSortedObjectsFromArray:
    [NSArray arrayWithObject:
      [NSNumber numberWithInt: 42]]],
    "Add single-element array")

  PASS([heap count] == 1,
    "Single element added")

  PASS([[heap pop] isEqual: [NSNumber numberWithInt: 42]],
    "Single element can be popped")

  DESTROY(heap);
}

static void
testSortedCArrayIntoEmptyHeap()
{
  GSMinHeap	*heap;
  id		values[5];
  NSArray	*expected;
  int		index;

  heap = [[GSMinHeap alloc] init];

  values[0] = [NSNumber numberWithInt: 1];
  values[1] = [NSNumber numberWithInt: 2];
  values[2] = [NSNumber numberWithInt: 3];
  values[3] = [NSNumber numberWithInt: 4];
  values[4] = [NSNumber numberWithInt: 5];
  for (index = 0; index < 5; index++) RETAIN(values[index]);

  PASS([heap addSortedObjects: values count: 5],
    "Add sorted C array to empty heap")

  expected = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 1],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 5],
    nil];

  PASS(checkHeap(heap, expected),
    "C array contents popped in sorted order")

  DESTROY(heap);
}

static void
testSortedCArrayWithHeapification()
{
  GSMinHeap	*heap;
  id		values[5];
  NSArray	*expected;
  int		index;

  heap = [[GSMinHeap alloc] init];

  [heap push: [NSNumber numberWithInt: 10]];
  [heap push: [NSNumber numberWithInt: 20]];
  [heap push: [NSNumber numberWithInt: 30]];

  values[0] = [NSNumber numberWithInt: 1];
  values[1] = [NSNumber numberWithInt: 2];
  values[2] = [NSNumber numberWithInt: 3];
  values[3] = [NSNumber numberWithInt: 4];
  values[4] = [NSNumber numberWithInt: 5];
  for (index = 0; index < 5; index++) RETAIN(values[index]);

  PASS([heap addSortedObjects: values count: 5],
    "Add sorted C array requiring heapification")

  expected = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 1],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 5],
    [NSNumber numberWithInt: 10],
    [NSNumber numberWithInt: 20],
    [NSNumber numberWithInt: 30],
    nil];

  PASS(checkHeap(heap, expected),
    "C array insertion restores heap ordering")

  DESTROY(heap);
}

static void
testEmptyAndSingleElementCArray()
{
  GSMinHeap	*heap;
  id		value;

  heap = [[GSMinHeap alloc] init];
  value = RETAIN([NSNumber numberWithInt: 42]);

  PASS([heap addSortedObjects: NULL count: 0],
    "Add empty C array")

  PASS([heap count] == 0,
    "Empty C array leaves heap unchanged")

  PASS([heap addSortedObjects: &value count: 1],
    "Add single-element C array")

  PASS([heap count] == 1,
    "Single element added")

  PASS([[heap pop] isEqual: [NSNumber numberWithInt: 42]],
    "Single element can be popped")

  DESTROY(heap);
}

static NSComparisonResult
ReverseComparator(id a, id b)
{
  return [b compare: a];
}

static void
testSortedArrayWithReverseComparator()
{
  GSMinHeap	*heap;
  NSArray	*values;
  NSArray	*expected;

  heap = [[GSMinHeap alloc]
    initWithCapacity: 4
    andComparator: ReverseComparator];

  [heap push: [NSNumber numberWithInt: 5]];
  [heap push: [NSNumber numberWithInt: 3]];

  values = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 9],
    [NSNumber numberWithInt: 8],
    [NSNumber numberWithInt: 7],
    [NSNumber numberWithInt: 6],
    nil];

  PASS([heap addSortedObjectsFromArray: values],
    "Add reverse-sorted objects")

  expected = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 9],
    [NSNumber numberWithInt: 8],
    [NSNumber numberWithInt: 7],
    [NSNumber numberWithInt: 6],
    [NSNumber numberWithInt: 5],
    [NSNumber numberWithInt: 3],
    nil];

  PASS(checkHeap(heap, expected),
    "Reverse comparator ordering is preserved")

  DESTROY(heap);
}

static void
testSortedArrayStartingWithHeapRoot()
{
  GSMinHeap	*heap;
  NSArray	*values;
  NSArray	*expected;

  heap = [[GSMinHeap alloc] init];

  [heap push: [NSNumber numberWithInt: 2]];
  [heap push: [NSNumber numberWithInt: 4]];
  [heap push: [NSNumber numberWithInt: 6]];

  values = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 5],
    [NSNumber numberWithInt: 7],
    nil];

  PASS([heap addSortedObjectsFromArray: values],
    "Add sorted array starting with existing heap root")

  expected = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 5],
    [NSNumber numberWithInt: 6],
    [NSNumber numberWithInt: 7],
    nil];

  PASS(checkHeap(heap, expected),
    "Heap ordering preserved when first added object equals root")

  DESTROY(heap);
}

static void
testFastEnumeration()
{
  GSMinHeap	*heap;
  NSArray	*values;
  NSMutableSet	*expected;
  NSMutableSet	*enumerated;
  BOOL 		valid;

  heap = [[GSMinHeap alloc] init];

  values = [NSArray arrayWithObjects:
    [NSNumber numberWithInt: 7],
    [NSNumber numberWithInt: 2],
    [NSNumber numberWithInt: 9],
    [NSNumber numberWithInt: 1],
    [NSNumber numberWithInt: 5],
    [NSNumber numberWithInt: 3],
    [NSNumber numberWithInt: 8],
    [NSNumber numberWithInt: 4],
    [NSNumber numberWithInt: 6],
    nil];

  expected = [NSMutableSet setWithArray: values];
  enumerated = [NSMutableSet set];

  for (id obj in values)
    {
      [heap push: obj];
    }

  valid = YES;
  for (id obj in heap)
    {
      if (![expected containsObject: obj]
        || [enumerated containsObject: obj])
        {
          valid = NO;
          break;
        }
      [enumerated addObject: obj];
    }

  PASS(valid,
    "Fast enumeration visits only objects in the heap")

  PASS([enumerated count] == [values count],
    "Fast enumeration visits every object exactly once")

  PASS([enumerated isEqual: expected],
    "Fast enumeration visits all heap objects")

  PASS([heap count] == [values count],
    "Fast enumeration does not remove objects from heap")

  DESTROY(heap);
}

int
main(void)
{
  START_SET("bulk addition")

  testSortedArrayIntoEmptyHeap();
  testSortedArrayWithoutHeapification();
  testSortedArrayWithHeapification();
  testSortedArrayWithMixedValues();
  testSortedArrayWithDuplicates();
  testEmptyAndSingleElementArrays();
  testSortedCArrayIntoEmptyHeap();
  testSortedCArrayWithHeapification();
  testEmptyAndSingleElementCArray();
  testSortedArrayWithReverseComparator();
  testSortedArrayStartingWithHeapRoot();
  testFastEnumeration();

  END_SET("bulk addition")

  return 0;
}
