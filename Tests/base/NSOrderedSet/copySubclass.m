#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSOrderedSet.h>
#import <Foundation/NSEnumerator.h>
#import <Foundation/NSException.h>

@interface Uncopyable : NSObject
@end
@implementation Uncopyable
@end

/* Not the concrete class, so copying it goes through NSOrderedSet's own
 * -copyWithZone:.
 */
@interface WrappedOrderedSet : NSOrderedSet
{
  NSOrderedSet *backing;
}
- (id) initWithBacking: (NSOrderedSet*)aBacking;
@end
@implementation WrappedOrderedSet
- (id) initWithBacking: (NSOrderedSet*)aBacking
{
  backing = [aBacking retain];
  return self;
}
- (void) dealloc
{
  [backing release];
  [super dealloc];
}
- (NSUInteger) count
{
  return [backing count];
}
- (id) objectAtIndex: (NSUInteger)index
{
  return [backing objectAtIndex: index];
}
- (NSUInteger) indexOfObject: (id)anObject
{
  return [backing indexOfObject: anObject];
}
@end

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Uncopyable        *item = [[Uncopyable new] autorelease];
  NSOrderedSet             *original;
  NSOrderedSet             *copy = nil;

  original = [[[WrappedOrderedSet alloc] initWithBacking:
    [NSOrderedSet orderedSetWithObject: item]] autorelease];
  NS_DURING
    copy = [[original copy] autorelease];
  NS_HANDLER
    copy = nil;
  NS_ENDHANDLER
  PASS(copy != nil, "a copy does not copy the members of a subclass of NSOrderedSet");
  PASS([copy count] == 1 && [copy objectAtIndex: 0] == item,
    "a copy of a subclass of NSOrderedSet holds the same members");

  [arp release]; arp = nil;
  return 0;
}
