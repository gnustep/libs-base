#import <Foundation/Foundation.h>
#import "ObjectTesting.h"

#if	!defined(_WIN32)
#include <errno.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#endif

/* A child process which was not started by NSTask belongs to the code
 * which started it:  NSTask must leave its exit status alone, however
 * many tasks start and end in the meantime.
 */
int
main()
{
  START_SET("NSTask and other child processes")
#if	defined(_WIN32)
  SKIP("child processes are not collected with waitpid() on Windows")
#else
  NSString		*path;
  NSDate		*limit;
  NSTask		*task;
  pid_t			pid;
  pid_t			result = 0;
  int			status = 0;
  int			e = 0;
  int			i;

  path = [[[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"Helpers"]
    stringByAppendingPathComponent: @"obj"]
    stringByAppendingPathComponent: @"testsimple"];

  /* Make sure that NSTask is watching for the end of child processes
   * before our own child ends.
   */
  task = [NSTask launchedTaskWithLaunchPath: path arguments: [NSArray array]];
  [task waitUntilExit];

  pid = fork();
  if (0 == pid)
    {
      _exit(7);
    }
  PASS(pid > 0, "can start a child process with fork()")

  /* Let NSTask notice the end of that child and of children of its own.
   */
  for (i = 0; i < 3; i++)
    {
      task = [NSTask launchedTaskWithLaunchPath: path
				      arguments: [NSArray array]];
      [task waitUntilExit];
      PASS(NO == [task isRunning] && 0 == [task terminationStatus],
	"a task started while another child exists ends normally")
    }
  limit = [NSDate dateWithTimeIntervalSinceNow: 1.0];
  while ([limit timeIntervalSinceNow] > 0.0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
			       beforeDate: limit];
    }

  /* The child has long ended:  we give up after ten seconds anyway.
   */
  for (i = 0; i < 100; i++)
    {
      errno = 0;
      result = waitpid(pid, &status, WNOHANG);
      e = errno;
      if (0 != result)
	{
	  break;
	}
      [NSThread sleepForTimeInterval: 0.1];
    }
  PASS(result == pid, "waitpid() finds the child started with fork() (%s)",
    result < 0 ? strerror(e) : "found")
  PASS(result == pid && WIFEXITED(status) && 7 == WEXITSTATUS(status),
    "the child started with fork() has its exit status")
#endif
  END_SET("NSTask and other child processes")
  return 0;
}
