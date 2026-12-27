#import <Foundation/Foundation.h>
#import "ObjectTesting.h"

/* Each thread launches short lived tasks and waits for each of them.  A task
 * whose process ends before -launch has recorded it must not lose its exit
 * status to another thread which is collecting ended processes, since
 * -waitUntilExit would then never return.
 */
#define	THREADS		16
#define	TASKS		60
#define	STUCK		20.0

@interface	Waiter : NSObject
{
  NSLock	*lock;
  NSString	*path;
  unsigned	finished;
  unsigned	succeeded;
}
- (id) initWithPath: (NSString*)aPath;
- (unsigned) finished;
- (void) run: (id)ignored;
- (unsigned) succeeded;
@end

@implementation	Waiter

- (void) dealloc
{
  DESTROY(lock);
  DESTROY(path);
  DEALLOC
}

- (id) initWithPath: (NSString*)aPath
{
  if (nil != (self = [super init]))
    {
      lock = [NSLock new];
      path = [aPath copy];
    }
  return self;
}

- (unsigned) finished
{
  unsigned	result;

  [lock lock];
  result = finished;
  [lock unlock];
  return result;
}

- (void) run: (id)ignored
{
  int	i;

  for (i = 0; i < TASKS; i++)
    {
      NSAutoreleasePool	*pool = [NSAutoreleasePool new];
      NSTask		*task = [[NSTask new] autorelease];
      NSPipe		*pipe = [NSPipe pipe];
      BOOL		ok;

      [task setLaunchPath: path];
      [task setArguments: [NSArray array]];
      [task setStandardOutput: pipe];
      [task launch];
      [[pipe fileHandleForReading] readDataToEndOfFile];
      [task waitUntilExit];
      ok = ([task terminationStatus] == 0) ? YES : NO;
      [pool release];

      [lock lock];
      finished++;
      if (YES == ok)
	{
	  succeeded++;
	}
      [lock unlock];
    }
}

- (unsigned) succeeded
{
  unsigned	result;

  [lock lock];
  result = succeeded;
  [lock unlock];
  return result;
}

@end

int
main()
{
  START_SET("NSTask waiting in threads")
#if defined(_WIN32)
  SKIP("child processes are not collected with waitpid() on Windows")
#else
  NSString	*path;
  Waiter	*waiter;
  NSDate	*progress;
  unsigned	last = 0;
  unsigned	done = 0;
  unsigned	good;
  int		i;

  path = [[[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"Helpers"]
    stringByAppendingPathComponent: @"obj"]
    stringByAppendingPathComponent: @"testsimple"];

  waiter = [[Waiter alloc] initWithPath: path];
  for (i = 0; i < THREADS; i++)
    {
      [NSThread detachNewThreadSelector: @selector(run:)
			       toTarget: waiter
			     withObject: nil];
    }

  /* Give up only when no thread gets anywhere, however slow the system is.
   */
  progress = [NSDate date];
  while (done < THREADS * TASKS && [progress timeIntervalSinceNow] > -STUCK)
    {
      [NSThread sleepForTimeInterval: 0.1];
      done = [waiter finished];
      if (done != last)
	{
	  last = done;
	  progress = [NSDate date];
	}
    }
  good = [waiter succeeded];

  PASS(THREADS * TASKS == done,
    "-waitUntilExit returns in every thread (%u of %d tasks)",
    done, THREADS * TASKS);
  PASS(good == done,
    "every task which ended has its exit status (%u of %u)", good, done);

  RELEASE(waiter);
#endif
  END_SET("NSTask waiting in threads")
  return 0;
}
