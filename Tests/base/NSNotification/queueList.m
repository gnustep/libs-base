#import <Foundation/Foundation.h>
#import "Testing.h"

/* Each thread keeps a list of its notification queues, which posts their
 * ASAP and idle notifications.  Deallocating a queue must remove only that
 * queue from the list, wherever it is in the list.
 */

static NSString	*name = @"QueueListTestNotification";

@interface	Counter : NSObject
{
@public
  unsigned	count;
}
- (void) notified: (NSNotification*)n;
@end

@implementation	Counter
- (void) notified: (NSNotification*)n
{
  count++;
}
@end

static NSNotificationQueue *
newQueue(void)
{
  return [[NSNotificationQueue alloc]
    initWithNotificationCenter: [NSNotificationCenter defaultCenter]];
}

static void
enqueue(NSNotificationQueue *q, id object)
{
  [q enqueueNotification: [NSNotification notificationWithName: name
							 object: object]
	    postingStyle: NSPostASAP
	    coalesceMask: NSNotificationNoCoalescing
		forModes: nil];
}

static unsigned
postQueued(Counter *counter)
{
  counter->count = 0;
  [[NSRunLoop currentRunLoop] acceptInputForMode: NSDefaultRunLoopMode
				      beforeDate: [NSDate date]];
  return counter->count;
}

@interface	QueueListThread : NSObject
{
@public
  unsigned	posted;
  volatile BOOL	done;
}
- (void) run;
@end

@implementation	QueueListThread
- (void) run
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  Counter		*counter = [[Counter new] autorelease];
  NSNotificationQueue	*first = newQueue();
  NSNotificationQueue	*second = newQueue();
  NSNotificationQueue	*third = newQueue();

  [[NSNotificationCenter defaultCenter] addObserver: counter
					   selector: @selector(notified:)
					       name: name
					     object: self];
  [first release];
  enqueue(second, self);
  enqueue(third, self);
  posted = postQueued(counter);
  [[NSNotificationCenter defaultCenter] removeObserver: counter];
  [second release];
  [third release];
  [arp release];
  done = YES;
}
@end

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  Counter		*counter = [[Counter new] autorelease];
  NSNotificationQueue	*a;
  NSNotificationQueue	*b;
  NSNotificationQueue	*c;
  NSNotificationQueue	*d;
  QueueListThread	*thread;
  NSDate		*limit;

  START_SET("NSNotificationQueue list of queues")

  [[NSNotificationCenter defaultCenter] addObserver: counter
					   selector: @selector(notified:)
					       name: name
					     object: counter];
  [NSNotificationQueue defaultQueue];
  a = newQueue();
  b = newQueue();
  c = newQueue();

  [b release];
  enqueue(a, counter);
  enqueue(c, counter);
  PASS(postQueued(counter) == 2,
    "queues after a deallocated queue further down the list still post");

  [a release];
  enqueue(c, counter);
  PASS(postQueued(counter) == 1,
    "a queue after a deallocated second queue still posts");

  d = newQueue();
  enqueue(c, counter);
  enqueue(d, counter);
  PASS(postQueued(counter) == 2,
    "a queue added after deallocating queues posts along with the others");
  [c release];
  [d release];

  [[NSNotificationCenter defaultCenter] removeObserver: counter];

  thread = [[QueueListThread new] autorelease];
  [NSThread detachNewThreadSelector: @selector(run)
			   toTarget: thread
			 withObject: nil];
  limit = [NSDate dateWithTimeIntervalSinceNow: 10.0];
  while (thread->done == NO && [limit timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.01];
    }
  PASS(thread->done && thread->posted == 2,
    "queues after a deallocated first queue of a thread still post");

  END_SET("NSNotificationQueue list of queues")

  [arp release];
  return 0;
}
