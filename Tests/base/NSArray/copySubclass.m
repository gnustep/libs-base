#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSEnumerator.h>
#import <Foundation/NSException.h>

@interface Uncopyable : NSObject
@end
@implementation Uncopyable
@end

/* Not the concrete class, so copying it goes through NSArray's own
 * -copyWithZone:.
 */
@interface WrappedArray : NSArray
{
  NSArray *backing;
}
- (id) initWithBacking: (NSArray*)aBacking;
@end
@implementation WrappedArray
- (id) initWithBacking: (NSArray*)aBacking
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
@end

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Uncopyable        *item = [[Uncopyable new] autorelease];
  NSArray             *original;
  NSArray             *copy = nil;

  original = [[[WrappedArray alloc] initWithBacking:
    [NSArray arrayWithObject: item]] autorelease];
  NS_DURING
    copy = [[original copy] autorelease];
  NS_HANDLER
    copy = nil;
  NS_ENDHANDLER
  PASS(copy != nil, "a copy does not copy the members of a subclass of NSArray");
  PASS([copy count] == 1 && [copy objectAtIndex: 0] == item,
    "a copy of a subclass of NSArray holds the same members");

  [arp release]; arp = nil;
  return 0;
}
