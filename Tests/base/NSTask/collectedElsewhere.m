#import <Foundation/Foundation.h>
#import "ObjectTesting.h"

#if	!defined(_WIN32)
#include <errno.h>
#include <signal.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#endif

#ifndef __has_feature
#define __has_feature(x) 0
#endif

/* When other code in the process collects the exit status of a task's
 * child (waitpid() for any child, a library, a SIGCHLD handler), or when
 * the process ignores SIGCHLD, the task must still be seen to end, once.
 */
#define	LIMIT	30.0

@interface	Watcher : NSObject
{
@public
  unsigned	notified;
  BOOL		returned;
}
- (void) ended: (NSNotification*)n;
- (void) wait: (NSTask*)task;
@end

@implementation	Watcher
- (void) ended: (NSNotification*)n
{
  notified++;
}
- (void) wait: (NSTask*)task
{
  NSAutoreleasePool	*pool = [NSAutoreleasePool new];

  [task waitUntilExit];
  returned = YES;
  [pool release];
}
@end

#if	!defined(_WIN32)
static unsigned	handled = 0;

/* Wait until the task is seen to have ended, but not for ever.
 */
static BOOL
ends(NSTask *task)
{
  NSDate	*limit = [NSDate dateWithTimeIntervalSinceNow: LIMIT];

  while ([task isRunning] && [limit timeIntervalSinceNow] > 0.0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
	beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
  return [task isRunning] ? NO : YES;
}

/* Take the exit status of the task's child away from NSTask.
 */
static BOOL
collect(NSTask *task)
{
  pid_t	pid = (pid_t)[task processIdentifier];
  pid_t	result;
  int	status;

  do
    {
      result = waitpid(pid, &status, 0);
    }
  while (result < 0 && EINTR == errno);
  return (result == pid) ? YES : NO;
}
#endif

int
main()
{
  START_SET("NSTask child collected by other code")
#if	defined(_WIN32)
  SKIP("child processes are not collected with waitpid() on Windows")
#else
  Watcher		*watcher = [[Watcher new] autorelease];
  NSString		*path;
  NSTask		*task;
  NSDate		*limit;

  path = [[[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"Helpers"]
    stringByAppendingPathComponent: @"obj"]
    stringByAppendingPathComponent: @"testsimple"];

  [[NSNotificationCenter defaultCenter] addObserver: watcher
    selector: @selector(ended:)
    name: NSTaskDidTerminateNotification
    object: nil];

  /* The status is collected by other code before NSTask looks for it.
   */
#if	__has_feature(blocks)
  task = [NSTask launchedTaskWithExecutableURL: [NSURL fileURLWithPath: path]
    arguments: [NSArray arrayWithObject: @"3"]
    error: 0
    terminationHandler: ^(void){ handled++; }];
#else
  task = [NSTask launchedTaskWithLaunchPath: path
    arguments: [NSArray arrayWithObject: @"3"]];
  handled = 1;
#endif
  PASS(collect(task), "other code can collect the child of a task")
  PASS(ends(task), "a task whose child was collected elsewhere ends")
  PASS_RUNS([task terminationStatus]; [task terminationReason];,
    "a task whose child was collected elsewhere has a status and reason")
  PASS(ends(task) && -1 == [task terminationStatus]
    && NSTaskTerminationReasonExit == [task terminationReason],
    "the unknown status is reported as -1 with an exit as the reason")
  limit = [NSDate dateWithTimeIntervalSinceNow: 0.5];
  while ([limit timeIntervalSinceNow] > 0.0)
    {
      [task isRunning];
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
			       beforeDate: limit];
    }
  PASS(1 == watcher->notified, "the end of that task is notified once (%u)",
    watcher->notified)
  PASS(1 == handled, "its termination handler is called once (%u)", handled)

  /* -waitUntilExit, in a thread of its own so that we can give up.
   */
  task = [NSTask launchedTaskWithLaunchPath: path
				  arguments: [NSArray array]];
  PASS(collect(task), "other code can collect the child of a second task")
  [NSThread detachNewThreadSelector: @selector(wait:)
			   toTarget: watcher
			 withObject: task];
  limit = [NSDate dateWithTimeIntervalSinceNow: LIMIT];
  while (NO == watcher->returned && [limit timeIntervalSinceNow] > 0.0)
    {
      [NSThread sleepForTimeInterval: 0.05];
    }
  PASS(YES == watcher->returned,
    "-waitUntilExit returns when the child was collected elsewhere")

  /* A task which ends normally is not affected.
   */
  task = [NSTask launchedTaskWithLaunchPath: path
				  arguments: [NSArray arrayWithObject: @"3"]];
  PASS(ends(task) && 3 == [task terminationStatus],
    "a task whose child nobody else collected has its exit status")

  /* With SIGCHLD ignored the system keeps no exit status at all.
   */
  signal(SIGCHLD, SIG_IGN);
  task = [NSTask launchedTaskWithLaunchPath: path
				  arguments: [NSArray array]];
  PASS(ends(task), "a task ends when the process ignores SIGCHLD")

  [[NSNotificationCenter defaultCenter] removeObserver: watcher];
#endif
  END_SET("NSTask child collected by other code")
  return 0;
}
