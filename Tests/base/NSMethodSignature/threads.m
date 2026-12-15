#import <Foundation/Foundation.h>
#import "ObjectTesting.h"

/* A signature made from types seen before is shared by every thread, and
 * works out what its arguments are when it is first asked.  Threads which
 * are the first to ask, at the same moment, must all be told the same.
 */

#define	THREADS	4
#define	ROUNDS	2000

static NSMethodSignature	*signature = nil;
static int			current = 0;	/* Set to start a round. */
static int			answered = 0;	/* Threads done with it. */
static int			wrong = 0;

static void
waitUntil(int *value, int wanted)
{
  unsigned	tries = 0;

  while (__atomic_load_n(value, __ATOMIC_ACQUIRE) != wanted)
    {
      if (++tries % 10000 == 0)
	{
	  [NSThread sleepForTimeInterval: 0.0001];
	}
    }
}

@interface Asker : NSObject
- (void) ask: (id)unused;
@end

@implementation Asker
- (void) ask: (id)unused
{
  ENTER_POOL
  int	i;

  for (i = 1; i <= ROUNDS; i++)
    {
      const char	*type;

      waitUntil(&current, i);
      type = [signature getArgumentTypeAtIndex: 8];
      if (0 == type || strcmp(type, "@") != 0)
	{
	  __atomic_add_fetch(&wrong, 1, __ATOMIC_ACQ_REL);
	}
      __atomic_add_fetch(&answered, 1, __ATOMIC_ACQ_REL);
    }
  LEAVE_POOL
}
@end

int
main(int argc, char *argv[])
{
  START_SET("NSMethodSignature shared by threads")
  Asker	*asker = AUTORELEASE([Asker new]);
  int	i;

  for (i = 0; i < THREADS; i++)
    {
      [NSThread detachNewThreadSelector: @selector(ask:)
			       toTarget: asker
			     withObject: nil];
    }
  for (i = 1; i <= ROUNDS; i++)
    {
      char	types[64];

      /* Types of its own for each round: a signature not yet asked. */
      snprintf(types, sizeof(types), "v@:{S%d=ii}iiqqd@", i);
      signature = [NSMethodSignature signatureWithObjCTypes: types];
      __atomic_store_n(&answered, 0, __ATOMIC_RELEASE);
      __atomic_store_n(&current, i, __ATOMIC_RELEASE);
      waitUntil(&answered, THREADS);
    }
  PASS(0 == wrong, "threads first to ask a signature are told its types")
  END_SET("NSMethodSignature shared by threads")
  return 0;
}
