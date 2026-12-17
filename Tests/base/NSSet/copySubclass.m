#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSEnumerator.h>
#import <Foundation/NSException.h>

@interface Uncopyable : NSObject
@end
@implementation Uncopyable
@end

/* Not the concrete class, so copying it goes through NSSet's own
 * -copyWithZone:.
 */
@interface WrappedSet : NSSet
{
  NSSet *backing;
}
- (id) initWithBacking: (NSSet*)aBacking;
@end
@implementation WrappedSet
- (id) initWithBacking: (NSSet*)aBacking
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
- (id) member: (id)anObject
{
  return [backing member: anObject];
}
- (NSEnumerator*) objectEnumerator
{
  return [backing objectEnumerator];
}
@end

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Uncopyable        *item = [[Uncopyable new] autorelease];
  NSSet             *original;
  NSSet             *copy = nil;

  original = [[[WrappedSet alloc] initWithBacking:
    [NSSet setWithObject: item]] autorelease];
  NS_DURING
    copy = [[original copy] autorelease];
  NS_HANDLER
    copy = nil;
  NS_ENDHANDLER
  PASS(copy != nil, "a copy does not copy the members of a subclass of NSSet");
  PASS([copy count] == 1 && [copy anyObject] == item,
    "a copy of a subclass of NSSet holds the same members");

  [arp release]; arp = nil;
  return 0;
}
