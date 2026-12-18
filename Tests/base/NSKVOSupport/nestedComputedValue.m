#import <Foundation/Foundation.h>
#import "ObjectTesting.h"

/* A key path observed through a key whose getter makes a new object on
 * every call, as NSArrayController's selectedObjects does, with the key's
 * changes announced by hand.  The object the rest of the key path is
 * observed on must outlive the autorelease pool it came from, for as long
 * as it is observed: a change detaches the old one's observation, and must
 * not send to an object already freed.
 */

static int made = 0;
static int freed = 0;

@interface Counted : NSObject
{
  NSUInteger _n;
}
- (id) initWithCount: (NSUInteger)n;
- (NSUInteger) n;
@end

@implementation Counted
- (id) initWithCount: (NSUInteger)n
{
  if ((self = [super init]) != nil)
    {
      _n = n;
      made++;
    }
  return self;
}
- (NSUInteger) n
{
  return _n;
}
- (void) dealloc
{
  freed++;
  [super dealloc];
}
@end

@interface Holder : NSObject
{
  NSUInteger _count;
}
- (Counted *) value;
- (void) setCount: (NSUInteger)count;
@end

@implementation Holder
+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *)key
{
  return NO;
}
- (Counted *) value
{
  return [[[Counted alloc] initWithCount: _count] autorelease];
}
- (void) setCount: (NSUInteger)count
{
  [self willChangeValueForKey: @"value"];
  _count = count;
  [self didChangeValueForKey: @"value"];
}
@end

@interface Watcher : NSObject
{
@public
  int seen;
  NSUInteger last;
}
@end

@implementation Watcher
- (void) observeValueForKeyPath: (NSString *)keyPath
                       ofObject: (id)object
                         change: (NSDictionary *)change
                        context: (void *)context
{
  seen++;
  last = [[object valueForKeyPath: keyPath] unsignedIntegerValue];
}
@end

int
main(int argc, char *argv[])
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Holder            *holder = [Holder new];
  Watcher           *watcher = [Watcher new];
  int               i;

  START_SET("a key path through a value made on each read")

  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [holder addObserver: watcher
           forKeyPath: @"value.n"
              options: 0
              context: NULL];
  [pool release];
  PASS(made - freed == 1,
    "the value the rest of the key path is observed on outlives its pool")

  for (i = 1; i <= 3; i++)
    {
      pool = [NSAutoreleasePool new];
      [holder setCount: i];
      [pool release];
    }
  PASS(watcher->seen == 3, "each change is reported")
  PASS(watcher->last == 3, "with the new value")
  PASS(made - freed == 1, "only the value observed now is kept")

  pool = [NSAutoreleasePool new];
  [holder removeObserver: watcher forKeyPath: @"value.n"];
  [pool release];
  PASS(made == freed, "and it is let go when the observation is removed")

  END_SET("a key path through a value made on each read")

  [watcher release];
  [holder release];
  [arp release];
  return 0;
}
