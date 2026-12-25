/*
 * Regression test for the run-loop timer re-entrancy fix.
 *
 * Firing a timer can re-enter the run loop: a timer whose handler performs a
 * synchronous connection (such as +[NSURLConnection
 * sendSynchronousRequest:returningResponse:error:]) runs a nested loop in the
 * same mode while it waits, so other timers fire re-entrantly while the first
 * timer is still mid-fire.
 *
 * The firing code removes the timer from every mode heap before firing it and
 * re-inserts it afterwards.  If, while the timer is mid-fire, it is added to
 * an additional run loop mode, the nested loop re-fires it re-entrantly and
 * that nested firing re-inserts it.  The re-insertion after the outer fire
 * must therefore be driven by the timer's *current* mode membership and must
 * not add a timer which is already present in a heap.  Otherwise a duplicate
 * heap entry is created, which unbalances the heap's retain counts and leads
 * to an over-release; the timer is then deallocated while a dangling heap slot
 * still refers to it, and firing from that slot crashes (this is the GSWTaskD
 * SIGSEGV in -[NSRunLoop _limitDateForContext:]).
 *
 * This test drives that scenario deterministically and checks that the timer
 * is present exactly once in each mode heap it belongs to after the re-entrant
 * fire.  Against the unfixed library the default-mode heap ends up holding the
 * timer twice and the assertion fails.
 */
#define EXPOSE_NSTimer_IVARS	1
#import <Foundation/Foundation.h>
#import <GNUstepBase/GSMinHeap.h>
#import "Testing.h"

/*
 * The run loop's internal state is not part of the public API, but the
 * -internal method (implemented in NSRunLoop.m's Private category) returns the
 * GSRLInternal structure that indexes the per-mode contexts.  The two structs
 * below mirror the layout of GSRLInternal and GSRunLoopCtxtBase in
 * Source/GSRunLoopCtxt.h; only the fields needed to reach a mode's timer heap
 * are declared.  If that layout ever changes these definitions must be updated
 * to match.
 */
@interface NSRunLoop (TestPrivate)
- (void *) internal;
@end

typedef struct {
  void		*sharedContextInfo;
  uint8_t	 modeCount;
  BOOL		 isMainThread;
  BOOL		 isWaiting;
  BOOL		 isStopped;
  void		*dispatchHandle;
  uint64_t	 commonModeMask;
  void		*contextMap;		/* NSMapTable*		*/
  void		*contexts[64];	/* GSRunLoopCtxt*		*/
  void		*currentThread;	/* NSThread*			*/
  void		*threadInfo;		/* GSRunLoopThreadInfo*	*/
  void		*currentContext;	/* GSRunLoopCtxt*		*/
  void		*savedContext;	/* GSRunLoopCtxt*		*/
} TestRLInternal;

typedef struct {
  void		*isa;
  void		*loop;		/* GSRLInternal*	*/
  void		*mode;		/* NSString*		*/
  unsigned	 modeIndex;
  void		*watchers;	/* GSIArray*		*/
  void		*timerHeap;	/* GSMinHeap*		*/
} TestRunLoopContext;

static GSMinHeap *
timerHeapForMode(NSRunLoop *loop, NSString *mode)
{
  TestRLInternal	*vars = (TestRLInternal *)[loop internal];
  unsigned		 i;

  for (i = 0; i < vars->modeCount; i++)
    {
      TestRunLoopContext *ctx = (TestRunLoopContext *)vars->contexts[i];

      if (ctx != nil && [(NSString *)ctx->mode isEqualToString: mode])
	{
	  return (GSMinHeap *)ctx->timerHeap;
	}
    }
  return nil;
}

/*
 * Counts how many times obj occurs in the heap.  GSMinHeap does not expose
 * iteration, but -repositionObject: collapses duplicates: it removes every
 * occurrence except one and re-inserts that one, leaving the heap with a
 * single copy.  So the number of occurrences is (count before) - (count after)
 * + 1 when the object was present at all.
 */
static NSUInteger
occurrencesInHeap(GSMinHeap *heap, id obj)
{
  NSUInteger before;
  NSUInteger after;

  if ([heap containsObjectIdenticalTo: obj] == NO)
    {
      return 0;
    }
  before = [heap count];
  [heap repositionObject: obj];
  after = [heap count];
  return before - after + 1;
}

@interface ReentrantPoller : NSObject
{
@public
  NSRunLoop	*loop;
  unsigned	fires;
}
- (void) poll: (NSTimer*)timer;
@end

@implementation ReentrantPoller
- (void) poll: (NSTimer*)timer
{
  fires++;

  if (fires == 1)
    {
      /* Mid-fire: schedule the timer in an additional mode.  The timer has
       * already been removed from every heap by the firing code, so this
       * inserts it into the common-modes heap while it is still mid-fire.
       */
      [loop addTimer: timer forMode: NSRunLoopCommonModes];

      /* Spin a nested loop in the default mode.  The default mode is a common
       * mode, so the firing code recurses into the common-modes context, finds
       * this timer (its fire date is still in the past because it has not been
       * updated yet), and fires it re-entrantly.  That nested firing
       * re-inserts the timer into the default-mode and common-modes heaps.
       * When this handler returns, the outer firing code re-inserts the timer
       * again; with the unfixed code this creates a duplicate default-mode
       * heap entry.
       */
      [loop runMode: NSDefaultRunLoopMode
	 beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]];
    }
}
@end

int main()
{
  ENTER_POOL
  NSRunLoop	*loop = [NSRunLoop currentRunLoop];
  ReentrantPoller *poller = AUTORELEASE([ReentrantPoller new]);
  NSTimer	*pollTimer;
  GSMinHeap	*defaultHeap;
  GSMinHeap	*commonHeap;
  NSUInteger	defaultBaseline;
  NSUInteger	commonBaseline;
  NSUInteger	defaultOccurrences;
  NSUInteger	commonOccurrences;

  START_SET("timer re-insertion after a re-entrant fire")

  poller->loop = loop;
  poller->fires = 0;

  /* Record the baseline heap contents (the run loop may already hold
   * internal timers, e.g. for NSNotificationCenter, so we measure the change
   * caused by our timer rather than an absolute count).
   */
  defaultHeap = timerHeapForMode(loop, NSDefaultRunLoopMode);
  commonHeap = timerHeapForMode(loop, NSRunLoopCommonModes);
  defaultBaseline = [defaultHeap count];
  commonBaseline = [commonHeap count];

  pollTimer = AUTORELEASE([[NSTimer alloc]
	initWithFireDate: [NSDate dateWithTimeIntervalSinceNow: 0.0]
		interval: 0.02
		target: poller
		selector: @selector(poll:)
		userInfo: @"reentrant-poll"
		 repeats: YES]);
  [loop addTimer: pollTimer forMode: NSDefaultRunLoopMode];

  /* Run the loop until the poller has fired and run its nested loop. */
  {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 0.2];
    while ([limit timeIntervalSinceNow] > 0.0 && poller->fires == 0)
      {
	[loop runMode: NSDefaultRunLoopMode
	     beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
      }
  }

  PASS(poller->fires >= 1, "polling timer fired (%u times)", poller->fires)

  /* The heap sizes must reflect a single entry per mode.  Check this before
   * counting occurrences below, because counting collapses duplicates.
   */
  PASS([defaultHeap count] == defaultBaseline + 1,
	"default-mode heap holds one extra timer (count %lu, baseline %lu)",
	(unsigned long)[defaultHeap count], (unsigned long)defaultBaseline)
  PASS([commonHeap count] == commonBaseline + 1,
	"common-modes heap holds one extra timer (count %lu, baseline %lu)",
	(unsigned long)[commonHeap count], (unsigned long)commonBaseline)

  /* After the re-entrant fire the timer must be present exactly once in the
   * default-mode heap (it was scheduled there and the nested firing
   * re-inserted it) and exactly once in the common-modes heap (the handler
   * added it to that mode mid-fire).  A duplicate default-mode entry means the
   * re-insertion after the fire added a timer that was already present.
   */
  defaultOccurrences = occurrencesInHeap(defaultHeap, pollTimer);
  commonOccurrences = occurrencesInHeap(commonHeap, pollTimer);

  PASS(defaultOccurrences == 1,
	"timer present exactly once in the default-mode heap (found %lu)",
	(unsigned long)defaultOccurrences)
  PASS(commonOccurrences == 1,
	"timer present exactly once in the common-modes heap (found %lu)",
	(unsigned long)commonOccurrences)

  [pollTimer invalidate];

  END_SET("timer re-insertion after a re-entrant fire")

  LEAVE_POOL
  return 0;
}