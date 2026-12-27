#define GS_SUPPRESS_NON_PORTABLE_CODE_WARNINGS 1
#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSSortDescriptor.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

int main()
{
  START_SET("NSSortDescriptor comparator")
  NSSortDescriptor	*s;

  s = [NSSortDescriptor sortDescriptorWithKey: @"self" ascending: YES];
  PASS([s comparator] == NULL,
    "-comparator is NULL for a selector based descriptor");

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(blocks)
  {
    NSComparator	c;
    NSSortDescriptor	*r;
    NSSortDescriptor	*o;
    NSNumber		*one = [NSNumber numberWithInt: 1];
    NSNumber		*two = [NSNumber numberWithInt: 2];

    s = [NSSortDescriptor sortDescriptorWithKey: @"self"
				      ascending: YES
				     comparator: ^(id a, id b) {
      return [(NSNumber*)b compare: (NSNumber*)a];
    }];
    c = [s comparator];
    PASS(c != NULL, "-comparator returns the block of the descriptor");
    PASS(c != NULL && c([NSNumber numberWithInt: 1],
      [NSNumber numberWithInt: 2]) == NSOrderedDescending,
      "the returned comparator can be called");
    PASS([[s copy] autorelease] != nil
      && [[[s copy] autorelease] comparator] != NULL,
      "a copied descriptor keeps its comparator");

    r = [s reversedSortDescriptor];
    PASS([r comparator] == c, "a reversed descriptor keeps its comparator");
    PASS([r ascending] == NO, "a reversed descriptor has the opposite order");
    PASS([s compareObject: one toObject: two] == NSOrderedDescending
      && [r compareObject: one toObject: two] == NSOrderedAscending,
      "a reversed descriptor reverses the result of the comparator");
    PASS_EQUAL([r reversedSortDescriptor], s,
      "reversing twice gives an equal descriptor");

    o = [NSSortDescriptor sortDescriptorWithKey: @"self"
				      ascending: YES
				     comparator: c];
    PASS([s isEqual: o] && [s hash] == [o hash],
      "descriptors with the same comparator are equal");
    o = [NSSortDescriptor sortDescriptorWithKey: @"self"
				      ascending: YES
				     comparator: ^(id a, id b) {
      return [(NSNumber*)a compare: (NSNumber*)b];
    }];
    PASS(![s isEqual: o],
      "descriptors with different comparators are not equal");
    o = [NSSortDescriptor sortDescriptorWithKey: @"self" ascending: YES];
    PASS(![s isEqual: o] && ![o isEqual: s],
      "comparator and selector based descriptors are not equal");
  }
#else
  SKIP("Blocks support unavailable")
#endif
  END_SET("NSSortDescriptor comparator")
  return 0;
}
