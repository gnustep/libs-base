#import "ObjectTesting.h"
#import <Foundation/NSThread.h>
#import <Foundation/NSValue.h>

/* A thread GNUstep knows of (one that asked for its NSThread) may end
 * while the process exits, after the exit clean-up of NSValue (+atExit)
 * has destroyed its placeholders: an application's worker thread, say,
 * finishing as the application quits.  Its pthread clean-up must not abort
 * the process because no NSValue can be made any more.
 */

#if defined(_WIN32)
int main(void)
{
  START_SET("A thread ending after NSValue's exit clean-up")
  SKIP("pthreads only")
  END_SET("A thread ending after NSValue's exit clean-up")
  return 0;
}

#else

#include <pthread.h>

static pthread_mutex_t  lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t   changed = PTHREAD_COND_INITIALIZER;
static int              registered = 0;
static int              mayEnd = 0;

static void *
worker(void *unused)
{
  /* Known to GNUstep from here on: ending, it is cleaned up. */
  [NSThread currentThread];
  pthread_mutex_lock(&lock);
  registered = 1;
  pthread_cond_broadcast(&changed);
  while (!mayEnd)
    {
      pthread_cond_wait(&changed, &lock);
    }
  pthread_mutex_unlock(&lock);
  return NULL;
}

int main(void)
{
  NSAutoreleasePool     *arp = [NSAutoreleasePool new];
  pthread_t             thread;

  START_SET("A thread ending after NSValue's exit clean-up")

  pthread_create(&thread, NULL, worker, NULL);
  pthread_mutex_lock(&lock);
  while (!registered)
    {
      pthread_cond_wait(&changed, &lock);
    }
  pthread_mutex_unlock(&lock);

  /* What exiting does first. */
  [NSValue performSelector: @selector(atExit)];

  pthread_mutex_lock(&lock);
  mayEnd = 1;
  pthread_cond_broadcast(&changed);
  pthread_mutex_unlock(&lock);
  pthread_join(thread, NULL);
  PASS(YES, "the thread ended, and the process goes on")

  END_SET("A thread ending after NSValue's exit clean-up")
  [arp release];
  return 0;
}

#endif
