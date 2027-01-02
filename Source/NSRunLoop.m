/** Implementation of object for waiting on several input sources
  NSRunLoop.m

   Copyright (C) 1996-1999 Free Software Foundation, Inc.

   Original by:  Andrew Kachites McCallum <mccallum@gnu.ai.mit.edu>
   Created: March 1996
   OPENSTEP version by: Richard Frith-Macdonald <richard@brainstorm.co.uk>
   Created: August 1997

   This file is part of the GNUstep Base Library.

   This library is free software; you can redistribute it and/or
   modify it under the terms of the GNU Lesser General Public
   License as published by the Free Software Foundation; either
   version 2 of the License, or (at your option) any later version.

   This library is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
   Lesser General Public License for more details.

   You should have received a copy of the GNU Lesser General Public
   License along with this library; if not, write to the Free
   Software Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.

   <title>NSRunLoop class reference</title>
   $Date$ $Revision$
*/

#import "common.h"
#define	EXPOSE_NSRunLoop_IVARS	1
#define	EXPOSE_NSTimer_IVARS	1
#import "Foundation/NSMapTable.h"
#import "Foundation/NSDate.h"
#import "Foundation/NSValue.h"
#import "Foundation/NSAutoreleasePool.h"
#import "Foundation/NSPort.h"
#import "Foundation/NSTimer.h"
#import "Foundation/NSNotification.h"
#import "Foundation/NSNotificationQueue.h"
#import "Foundation/NSRunLoop.h"
#import "Foundation/NSStream.h"
#import "Foundation/NSThread.h"
#import "Foundation/NSInvocation.h"
#import "GSRunLoop.h"
#import "GSRunLoopWatcher.h"
#import "GSStream.h"

#import "GSPrivate.h"

#ifdef HAVE_SYS_TYPES_H
#include <sys/types.h>
#endif
#ifdef HAVE_SYS_TIME_H
#include <sys/time.h>
#endif
#include <math.h>
#include <time.h>

#if defined(HAVE_FCNTL_H)
#  include <fcntl.h>
#elif defined(HAVE_SYS_FCNTL_H)
#  include <sys/fcntl.h>
#endif
#if defined(HAVE_SYS_EVENTFD_H)
#  include <sys/eventfd.h>
#endif
#if GS_USE_LIBDISPATCH_RUNLOOP
#  import "GSDispatch.h"

#pragma GCC diagnostic push
/* We have no declarations for libdispatch private functions, so we ignore
 * warnings here, knowing that we are using an undocumented feature which
 * may go away in later releases (in which case we will use another library)
 */
#pragma GCC diagnostic ignored "-Wimplicit-function-declaration"

#if HAVE_DISPATCH_MAIN_QUEUE_DRAIN_NP
extern void dispatch_main_queue_drain_np();
#elif HAVE__DISPATCH_MAIN_QUEUE_CALLBACK_4CF
extern uintptr_t _dispatch_get_main_queue_handle_4CF();
extern void _dispatch_main_queue_callback_4CF(void *);
#if defined(__FreeBSD__)
#  include <errno.h>
#  include <sys/event.h>
#elif defined(HAVE_SYS_EVENTFD_H)
#  include <sys/eventfd.h>
#elif defined(__linux__)
extern int eventfd_read(int, uint64_t*);
#endif  // HAVE_SYS_EVENTFD_H
#endif

void GSPrivateDispatchDrain(void *handle)
{
#if HAVE_DISPATCH_MAIN_QUEUE_DRAIN_NP
  dispatch_main_queue_drain_np();
#elif HAVE__DISPATCH_MAIN_QUEUE_CALLBACK_4CF
#if defined(__linux__)
  uint64_t value;
  int fd = (int)(intptr_t)handle;
  int n = eventfd_read(fd, &value);
  (void) n;
#elif defined(__FreeBSD__)
  int fd = (int)(intptr_t)handle;
  struct kevent event;
  const struct timespec timeout = { 0, 0 };
  int n;

  /* Receive the EV_CLEAR wakeup so poll() can wait again. */
  do
    {
      n = kevent(fd, NULL, 0, &event, 1, &timeout);
    }
  while (n == -1 && errno == EINTR);
#endif
  _dispatch_main_queue_callback_4CF(NULL);
#else
#error libdispatch missing main queue callback function
#endif
  return;
}

void * GSPrivateDispatchHandle()
{
#if HAVE_DISPATCH_GET_MAIN_QUEUE_HANDLE_NP
  return (void*)(uintptr_t)dispatch_get_main_queue_handle_np();
#elif HAVE__DISPATCH_GET_MAIN_QUEUE_HANDLE_4CF
  return (void*)(uintptr_t)_dispatch_get_main_queue_handle_4CF();
#else
#error libdispatch missing main queue handle function
#endif
}

#pragma GCC diagnostic pop
#endif

/* Efficient code to find the indices of bits in a bitmask (which must
 * not be zero), clearing the bits as they are processed.
 */
#define	GET_INDEX_AND_CLEAR_BIT(mask) ({\
  int	index = __builtin_ctzll((unsigned long long)mask); \
  mask &= (mask - 1); \
  index; \
})

NSRunLoopMode const NSDefaultRunLoopMode = @"NSDefaultRunLoopMode";
NSRunLoopMode const NSRunLoopCommonModes = @"NSRunLoopCommonModes";

//static uint64_t		DefaultRunLoopModeBit = 1;
static uint64_t		RunLoopCommonModesBit = 2;

static NSDate		*theFuture = nil;
static GSRLEvents	sharedEvents;	// shared between all run loops

static NSString *
timestamp(NSDate *date)
{
  if (nil == date)
    {
      return @"(null)";
    }
  else
    {
      static gs_mutex_t 	myLock = GS_MUTEX_INIT_STATIC;
      static NSDateFormatter	*formatter = nil;

      GS_MUTEX_LOCK(myLock);
      if (nil == formatter)
	{
	  NSDateFormatter	*f;
	  NSLocale		*l;
	  NSTimeZone	*z;

	  l = [[NSLocale alloc] initWithLocaleIdentifier: @"en_US_POSIX"];
	  z = [NSTimeZone timeZoneForSecondsFromGMT: 0];

	  f = [[NSDateFormatter alloc] init];
	  [f setLocale: l];
	  [f setTimeZone: z];
	  [f setDateFormat: @"yyyy-MM-dd'T'HH:mm:ss.SSSSSS'Z'"];
	  RELEASE(l);
	  formatter = f;
	}
      GS_MUTEX_UNLOCK(myLock);
      return [formatter stringFromDate: date];
    }
}



/*
 *	The GSRunLoopPerformer class is used to hold information about
 *	messages which are due to be sent to objects once each runloop
 *	iteration has passed.
 */
@interface GSRunLoopPerformer: NSObject
{
@public
  SEL		selector;
  id		target;
  id		argument;
  uint64_t	bits;
  unsigned	order;
  BOOL		invalidated;
}

- (void) fire;
- (id) initWithSelector: (SEL)aSelector
		 target: (id)target
	       argument: (id)argument
		  order: (NSUInteger)order;
@end

static NSComparisonResult
performerCmp(GSIArrayItem a, GSIArrayItem b)
{
  GSRunLoopPerformer	*pa = a.obj;
  GSRunLoopPerformer	*pb = b.obj;

  if (pa->order < pb->order)
    {
      return NSOrderedAscending;
    }
  if (pa->order > pb->order)
    {
      return NSOrderedDescending;
    }
  return NSOrderedSame; 
}

@implementation GSRunLoopPerformer

- (void) dealloc
{
  RELEASE(target);
  RELEASE(argument);
  [super dealloc];
}

- (void) fire
{
  if (invalidated)
    {
      return;
    }
  NS_DURING
    {
      invalidated = YES;
      [target performSelector: selector withObject: argument];
    }
  NS_HANDLER
    {
      NSLog(@"*** NSRunLoop ignoring exception '%@' (reason '%@') "
        @"raised during performSelector... with target %s(%s) "
        @"and selector '%s'",
        [localException name], [localException reason],
        GSClassNameFromObject(target),
        GSObjCIsInstance(target) ? "instance" : "class",
        sel_getName(selector));
    }
  NS_ENDHANDLER
}

- (id) initWithSelector: (SEL)aSelector
		 target: (id)aTarget
	       argument: (id)anArgument
		  order: (NSUInteger)theOrder
{
  self = [super init];
  if (self)
    {
      selector = aSelector;
      target = RETAIN(aTarget);
      argument = RETAIN(anArgument);
      order = theOrder;
    }
  return self;
}

@end



/*
 *      Setup for inline operation of arrays.
 */

#ifndef GSI_ARRAY_TYPES
#define GSI_ARRAY_TYPES       GSUNION_OBJ

#define GSI_ARRAY_RELEASE(A, X)	[(X).obj release]
#define GSI_ARRAY_RETAIN(A, X)	[(X).obj retain]

#include "GNUstepBase/GSIArray.h"
#endif

static inline NSDate *timerDate(NSTimer *t)
{
  return t->_date;
}
static inline BOOL timerInvalidated(NSTimer *t)
{
  return t->_invalidated;
}
static NSComparisonResult
timerCmp(GSIArrayItem a, GSIArrayItem b)
{
  return [a.obj compare: b.obj];
}

/* See GSRunLoop.h
 */
#define myvars	((GSRLInternal*)_internal)
                                              
/* Get the context for the mode name in the current run loop,
 * creating it if it if necessary.
 * Raises an exception if too many modes are created.
 */
static GSRunLoopCtxt*
contextForMode(GSRLInternal *loop, NSString *mode)
{
  unsigned	limit = (loop->modeCount < 8) ? loop->modeCount : 8;
  unsigned	index;
  GSRunLoopCtxt	*c;

  if (nil == mode)
    {
      if (loop->currentContext)
	{
	  mode = loop->currentContext->mode;
	}
      else
	{
	  mode = NSDefaultRunLoopMode;
	}
    }

  if (limit > 0)
    {
      BOOL	(*eq)(id, SEL, id);

      /* The vast majority of applications almost exclusively use just a few
       * modes and use standard constants (mostly NSRunLoopDefaultMode).
       *
       * For efficiency, try the first using direct pointer comparison.
       * If that doesn't work, try more using the -isEqualtoString: method
       * (we can cache the implementation of the mode we are looking for).
       * Only when both strategies fail do we resort to a hash table lookup
       * (which is more efficient when we have a lot of modes).
       */
      if (loop->contexts[0]->mode == mode)
	{
	  return loop->contexts[0];	// NSDefaultRunLoopMode
	}

      eq = (BOOL (*)(id, SEL, id))
	[mode methodForSelector: @selector(isEqualToString:)];
      for (index = 0; index < limit; index++)
	{
	  c = loop->contexts[index];
	  if ((*eq)(mode, @selector(isEqualToString:), c->mode))
	    {
	      return c;
	    }
	}
      if ((c = (GSRunLoopCtxt*)NSMapGet(loop->contextMap, (void*)mode)) != nil)
	{
	  return c;
	}
    }

  if (loop->modeCount > 63)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"Too many nodes added to run loop"];
    }

  if ([mode isEqualToString: NSRunLoopCommonModes])
    {
      /* This is not a real mode, but a special group mode to which event
       * sources can be added.  This modes is not runnable.
       */
      c = (GSRunLoopCtxt*)[[GSRunLoopCtxt alloc] initWithMode: mode for: loop];
    }
  else                                        
    {
      c = [[GSRunLoopCtxt alloc] initWithMode: mode for: loop];
    }

  c->modeIndex = loop->modeCount;
  loop->contexts[loop->modeCount] = c;
  loop->modeCount++;
  NSMapInsert(loop->contextMap, c->mode, c);
  RELEASE(c);
  return c;
}


static void
consolidateTimers(GSRLInternal *loop)
{
  unsigned	count;

  if ((count = GSIArrayCount(loop->timersUnused)) > 0)
    {
      id	*items = (id*)loop->timersUnused->ptr;

      /* When we change modes, we must take any timers which were
       * unused by the old mode and replace them in the pending
       * heap so that the new mode will check them.
       */
      if ([loop->timersPending addSortedObjects: items count: count])
	{
	  loop->timersUnused->count = 0;
	}
    }
}

/* Function to handle starting running in a (possibly new) mode.
 * Raises an exception if the supplied mode is not valid or if the
 * loop is started in the wrong thread.
 * Returns the context before the call.
 * Must be matched by a call to runRestore() unless it raises.
 */
static GSRunLoopCtxt *
runStart(GSRLInternal *loop, NSString *mode)
{
  GSRunLoopCtxt	*context;
  GSRunLoopCtxt	*saved = loop->currentContext;
  NSThread	*thread = GSCurrentThread();

  if (nil == mode)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"Attempt to run loop with nil mode"];
    }
  else if (NO == [mode isKindOfClass: [NSString class]]
    || [mode isEqualToString: NSRunLoopCommonModes])
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"Attempt to run loop with bad mode - '%@'", mode];
    }

  if (loop->currentThread)
    {
      if (loop->currentThread != thread)
	{
	  [NSException raise: NSInternalInconsistencyException
		      format: @"NSRunLoop used in wrong thread"];
	}
    }

  context = contextForMode(loop, mode);
  if (NO == [context runnable])
    {
      [NSException raise: NSInvalidArgumentException
	format: @"Attempt to run loop with unusable mode - '%@'", mode];
    }

  if (context != loop->currentContext)
    {
      /* Things that need to be done only if the mode changed.
       */
      loop->currentContext = context;
      if (nil == loop->currentThread)
	{
	  loop->currentThread = thread;
	  loop->isMainThread = [thread isMainThread];
#if	GS_USE_LIBDISPATCH_RUNLOOP
	  if (loop->isMainThread)
	    {
	      loop->dispatchHandle = GSPrivateDispatchHandle();
	    }
#endif
	}
      GS_MUTEX_LOCK(loop->timersLock);
      consolidateTimers(loop);
      GS_MUTEX_UNLOCK(loop->timersLock);
    }
  return saved;
}

static inline void
runRestore(GSRLInternal *loop, GSRunLoopCtxt *context)
{
  if (context != loop->currentContext)
    {
      /* Things that need to be done only if the mode changed.
       */
      loop->currentContext = context;
    }
}


@interface NSRunLoop (Private)

- (void) _addWatcher: (GSRunLoopWatcher*)item
	     forMode: (NSString*)mode;
- (BOOL) _checkPerformers: (GSRunLoopCtxt*)context;
- (GSRunLoopWatcher*) _getWatcher: (void*)data
			     type: (RunLoopEventType)type
			  forMode: (NSString*)mode;
- (void) _removeWatcher: (void*)data
		   type: (RunLoopEventType)type
		forMode: (NSString*)mode;

@end

@implementation NSRunLoop (Private)

/* Add a watcher to the list for the specified mode.  Keep the list in
   limit-date order. */
- (void) _addWatcher: (GSRunLoopWatcher*) item forMode: (NSString*)mode
{
  GSRunLoopCtxt	*context = contextForMode(myvars, mode);
  uint64_t	modeBit = (UINT64_C(1) << context->modeIndex);
  GSIArray	watchers;
  unsigned	i;

  item->modeMask |= modeBit;
  watchers = myvars->watchers;
  GSIArrayAddItem(watchers, (GSIArrayItem)((id)item));
  [context resetWatcher: item->data type: item->type];
  i = GSIArrayCount(watchers);
  if (i % 1000 == 0 && i > myvars->maxWatchers)
    {
      myvars->maxWatchers = i;
      NSLog(@"WARNING ... there are %u watchers scheduled in %@",
	i, self);
    }
}

/* This method should be called once per loop iteratiion, before the loop
 * blocks (to match OSX behavior).  Performers scheduled after this starts
 * should therefore be fired during the next run loop iteration.
 */
- (BOOL) _checkPerformers: (GSRunLoopCtxt*)context
{
  BOOL	found = NO;	// Set this if one or more performer fired.

  if (context != nil)
    {
      GSIArray			performers;
      unsigned			count;
      unsigned			index;

      GS_MUTEX_LOCK(myvars->performersLock);
      performers = myvars->performers;
      count = GSIArrayCount(performers);

      if (count > 0)
	{
	  uint64_t		bits = (UINT64_C(1) << context->modeIndex);
	  unsigned		total;
	  unsigned		pos;
	  GSRunLoopPerformer	*p;
	  CREATE_AUTORELEASE_POOL(arp);
	  GS_BEGINITEMBUF(candidates, count, GSRunLoopPerformer*) 

	  /* If this context/mode is a member of the common modes set, we must
	   * also fire performers which were scheduled to fire in common modes
	   * so we add those to the total count of potential performers.
	   */
	  if (myvars->commonModeMask & bits)
	    {
	      bits |= RunLoopCommonModesBit;
	    }

	  /* Accumulate all the potential performers into a buffer.  We do not
	   * want to fire performers added after this point (or the firing of
	   * a performer could schedule another performer resulting in a loop).
	   * We also cannot unconditionaly fire these performers because one
	   * performer may run the loop causng other performers to fire and
	   * if we unconditionally fired them all we would get duplicates.
	   * Performers are ordered, so when combining those from the current
	   * mode with those from common modes, we must maintain that.
	   */
	  for (pos = index = 0; index < count; index++)
	    {
	      p = GSIArrayItemAtIndex(performers, index).obj;
	      if ((p->bits & bits) != 0)
		{
		  candidates[pos++] = RETAIN(p);
		}
	    }
	  total = pos;
	  GS_MUTEX_UNLOCK(myvars->performersLock);

	  /* Now try to fire all the performers which existed when this
	   * method was called.  We do not fire performers which are
	   * scheduled after this, and we do not fire performers which
	   * are fired in a nested run loop.
	   */
	  for (index = 0; index < total; index++)
	    {
	      IF_NO_ARC( if (index % 1000 == 999) [arp emptyPool]; )
	      p = candidates[index];

	      GS_MUTEX_LOCK(myvars->performersLock);
	      performers = myvars->performers;
	      if (NO == p->invalidated)
		{
		  unsigned	i = GSIArrayCount(performers);

		  while (i-- > 0)
		    {
		      if (GSIArrayItemAtIndex(performers, i).obj == p)
			{
			  GSIArrayRemoveItemAtIndex(performers, i);
			  break;
			}
		    }
		}
	      GS_MUTEX_UNLOCK(myvars->performersLock);
	      if (NO == p->invalidated)
		{
		  /* Finally, fire the request and release it using a pool
		   * to prevent leaks (and ensure timely release of objects
		   * autoreleased during the firing of the performer).
		   */
		  [p fire];
		  found = YES;
		}
	      RELEASE(p);
	    }
	  GS_ENDITEMBUF() 
	  RELEASE(arp);
	}
      else
	{
	  GS_MUTEX_UNLOCK(myvars->performersLock);
	}
    }
  return found;
}

/**
 * Locates a runloop watcher matching the specified data and type in this
 * runloop.  If the mode is nil, either the current mode is used (if the
 * loop is running) or NSDefaultRunLoopMode is used.
 */
- (GSRunLoopWatcher*) _getWatcher: (void*)data
			     type: (RunLoopEventType)type
			  forMode: (NSString*)mode
{
  GSRunLoopCtxt	*context;

  if (mode == nil)
    {
      mode = [self currentMode];
      if (mode == nil)
	{
	  mode = NSDefaultRunLoopMode;
	}
    }

  context = contextForMode(myvars, mode);
  if (context != nil)
    {
      uint64_t	modeBit = (UINT64_C(1) << context->modeIndex);
      GSIArray	watchers = myvars->watchers;
      unsigned	i = GSIArrayCount(watchers);

      while (i-- > 0)
	{
	  GSRunLoopWatcher	*info;

	  info = GSIArrayItemAtIndex(watchers, i).obj;
	  if (NO == info->_invalidated
	    && (info->modeMask & modeBit) != 0
	    && info->type == type && info->data == data)
	    {
	      return info;
	    }
	}
    }
  return nil;
}

- (void) setDebug: (BOOL)aFlag
{
  myvars->isDebugging = (aFlag ? YES : NO);
}

/**
 * Removes a runloop watcher matching the specified data and type in this
 * runloop.  If the mode is nil, either the current mode is used (if the
 * loop is running) or NSDefaultRunLoopMode is used.
 */
- (void) _removeWatcher: (void*)data
                   type: (RunLoopEventType)type
                forMode: (NSString*)mode
{
  GSRunLoopCtxt	*context;

  if (mode == nil)
    {
      mode = [self currentMode];
      if (mode == nil)
	{
	  mode = NSDefaultRunLoopMode;
	}
    }

  context = contextForMode(myvars, mode);
  if (context != nil)
    {
      uint64_t	modeBit = (UINT64_C(1) << context->modeIndex);
      GSIArray	watchers = myvars->watchers;
      unsigned	i = GSIArrayCount(watchers);
      BOOL	found = NO;
      BOOL	stillWatched = NO;

      while (i-- > 0)
	{
	  GSRunLoopWatcher	*info;

	  info = GSIArrayItemAtIndex(watchers, i).obj;
	  if (info->type == type && info->data == data)
	    {
	      if ((info->modeMask & modeBit) != 0)
		{
		  info->modeMask &= ~modeBit;
		  if (0 == info->modeMask)
		    {
		      info->_invalidated = YES;
		      GSIArrayRemoveItemAtIndex(watchers, i);
		    }
		  found = YES;
		}
	      if (NO == info->_invalidated && info->modeMask != 0)
		{
		  stillWatched = YES;
		}
	    }
	}
      if (found && NO == stillWatched)
	{
	  /* Perform any cleanup of file descriptor monitoring by clearing
	   * the descriptor in the loop only when no modes watch it anymore.
	   */
	  [context clearWatcher: data type: type];
	}
    }
}

@end


@implementation NSRunLoop(GNUstepExtensions)

+ (BOOL) signalEvent: (void*)data
	        type: (RunLoopEventType)type 
		with: (void*)extra
{
  BOOL		debug = GSDebugSet(@"NSRunLoop");
  BOOL		result;

  GS_MUTEX_LOCK(sharedEvents.lock);
  result = GSPrivateEventSignal(&sharedEvents, type, data, extra, debug);
  GS_MUTEX_UNLOCK(sharedEvents.lock);
  return result;
}

- (void) addCommonMode: (NSString*)mode
{
  GSRunLoopCtxt	*context;

  context = contextForMode(myvars, mode);
  /* NB. a mode can be added to the common group only if it is runnable.
   * This prevents the common group itself being added (which would be bad).
   */
  if ([context runnable])
    {
      myvars->commonModeMask |= (UINT64_C(1) << context->modeIndex);
    }
}

- (void) addEvent: (void*)data
             type: (RunLoopEventType)type
          watcher: (id<RunLoopEvents>)watcher
          forMode: (NSString*)mode
{
  GSRunLoopCtxt		*context;
  uint64_t		modeBit;
  GSIArray		watchers = myvars->watchers;
  GSRunLoopWatcher	*existing = nil;
  unsigned		i;

  if (mode == nil)
    {
      mode = [self currentMode];
      if (mode == nil)
	{
	  mode = NSDefaultRunLoopMode;
	}
    }

  context = contextForMode(myvars, mode);
  modeBit = (UINT64_C(1) << context->modeIndex);

  i = GSIArrayCount(watchers);
  while (i-- > 0)
    {
      GSRunLoopWatcher	*info = GSIArrayItemAtIndex(watchers, i).obj;

      if (NO == info->_invalidated && info->type == type && info->data == data)
	{
	  if ((id)info->receiver == (id)watcher)
	    {
	      existing = info;
	      break;
	    }
	  else if ((info->modeMask & modeBit) != 0)
	    {
	      /* Remove any existing handler for another watcher in this mode. */
	      [self _removeWatcher: data type: type forMode: mode];
	    }
	}
    }

  if (existing != nil)
    {
      /* Add mode bit if not already present; ignore duplicate additions. */
      existing->modeMask |= modeBit;
      [context resetWatcher: data type: type];
    }
  else
    {
      GSRunLoopWatcher	*info;

      /* Create new object to hold information. */
      info = [[GSRunLoopWatcher alloc] initWithType: type
					   receiver: watcher
					       data: data];
      /* Add the object to the array for the mode. */
      [self _addWatcher: info forMode: mode];
      RELEASE(info);		/* Now held in array.	*/
    }
  NSDebugMLLog(@"NSRunLoop", @"add event %p type %@ watcher %@ in %@",
    data, [NSRunLoop nameOfEventType: type], watcher, mode);
}

- (NSArray*) allModes
{
  NSString	*modes[64];
  NSUInteger	i;

  modes[0] = NSDefaultRunLoopMode;
  /* Start at 2, skipping the common modes group at 1
   */
  for (i = 2; i < myvars->modeCount; i++)
    {
      modes[i-1] = myvars->contexts[i]->mode;
    }
  return [NSArray arrayWithObjects: modes count: i - 1];
}

- (CFRunLoopRef) getCFRunLoop
{
  return (CFRunLoopRef)self;
}

void      
CFRunLoopAddCommonMode(CFRunLoopRef loop, CFStringRef mode)
{
  [(NSRunLoop*)loop addCommonMode: (NSString*)mode];
}

CFArrayRef
CFRunLoopCopyAllModes(CFRunLoopRef loop)
{
  return (CFArrayRef)[[(NSRunLoop*)loop allModes] copy];
}

CFStringRef
CFRunLoopCopyCurrentMode(CFRunLoopRef loop)
{
  return (CFStringRef)[[(NSRunLoop*)loop currentMode] copy];
}

- (BOOL) isWaiting
{
  return myvars->isWaiting;
}

- (void) removeEvent: (void*)data
                type: (RunLoopEventType)type
             forMode: (NSString*)mode
{
  if (mode == nil)
    {
      mode = [self currentMode];
      if (mode == nil)
	{
	  mode = NSDefaultRunLoopMode;
	}
    }
  [self _removeWatcher: data type: type forMode: mode];
  NSDebugMLLog(@"NSRunLoop", @"remove event %p type %@ in %@",
    data, [NSRunLoop nameOfEventType: type], mode);
}

- (void) removeEvent: (void*)data
                type: (RunLoopEventType)type
             forMode: (NSString*)mode
		 all: (BOOL)removeAll
{
  [self removeEvent: data type: type forMode: mode];
}

- (void) stop
{
  myvars->isStopped = YES;
  if (myvars->isWaiting)
    {
      [self wake];
    }
}

- (void) wake
{
  [self _wakeForThreadPerformer: nil];
}
@end


@implementation NSRunLoop (ThreadPerformers)

- (BOOL) _fireThreadPerformers
{
  unsigned		count;
  NSMutableArray	*pending;

  GS_MUTEX_LOCK(myvars->threadLock);
  pending = myvars->threadPerformers;
  count = [pending count];
  if (count > 0)
    {
      GSRunLoopCtxt	*context = myvars->currentContext;
      uint64_t		bits = (UINT64_C(1) << context->modeIndex);
      unsigned		index = 0;
      GS_BEGINITEMBUF(candidates, count, GSThreadPerform*) 

      if ((bits & myvars->commonModeMask) == bits)
	{
	  bits |= RunLoopCommonModesBit;
	}

      GS_FOR_IN(GSThreadPerform*, p, pending)
	{
	  uint64_t	mask = [p modes];

	  if ((bits & mask) != 0)
	    {
	      candidates[index++] = RETAIN(p);
	    }
	}
      GS_END_FOR(pending)
      count = index;
      while (index-- > 0)
	{
	  [pending removeObjectIdenticalTo: candidates[index]];
	}
      GS_MUTEX_UNLOCK(myvars->threadLock);

      /* NB. Fire performers in the order in which they were scheduled
       * in case applications (quite reasonably) depend on ordering.
       */
      for (index = 0; index < count; index++)
	{
	  [candidates[index] fire];
	  RELEASE(candidates[index]);
	}
      GS_ENDITEMBUF() 
      return YES;
    }
  GS_MUTEX_UNLOCK(myvars->threadLock);
  return NO;
}

- (void) _invalidateThreadPerformers
{
  NSArray	*p;

  GS_MUTEX_LOCK(myvars->threadLock);
  p = AUTORELEASE(myvars->threadPerformers);
  myvars->threadPerformers = nil;
#ifdef _WIN32
  if (myvars->event != INVALID_HANDLE_VALUE)
    {
      CloseHandle(myvars->event);
      myvars->event = INVALID_HANDLE_VALUE;
    }
#else
  if (myvars->inputFd >= 0)
    {
      close(myvars->inputFd);
    }
  if (myvars->outputFd >= 0 && myvars->outputFd != myvars->inputFd)
    {
      close(myvars->outputFd);
    }
  myvars->inputFd = -1;
  myvars->outputFd = -1;
#endif
  GS_MUTEX_UNLOCK(myvars->threadLock);
  [p makeObjectsPerformSelector: @selector(invalidate)];
}

- (void) _resetThreadWakeup
{
  GS_MUTEX_LOCK(myvars->threadLock);
#if defined(_WIN32)
  if (myvars->event != INVALID_HANDLE_VALUE)
    {
      if (ResetEvent(myvars->event) == 0)
	{
	  NSLog(@"Reset event failed - %@", [NSError _last]);
	}
    }
#elif defined(HAVE_SYS_EVENTFD_H)
  if (myvars->inputFd >= 0)
    {
      uint64_t	val;

      read(myvars->inputFd, &val, 8);
    }
#else
  if (myvars->inputFd >= 0)
    {
      char	buf[BUFSIZ];

      while (read(myvars->inputFd, buf, sizeof(buf)) > 0)
	;
    }
#endif
  GS_MUTEX_UNLOCK(myvars->threadLock);
}

- (void) _wakeForThreadPerformer: (id)performer
{
  BOOL	signalled;

  GS_MUTEX_LOCK(myvars->threadLock);
  signalled = ([myvars->threadPerformers count] > 0) ? YES : NO;

#if defined(_WIN32)
  if (NO == signalled && INVALID_HANDLE_VALUE != myvars->event)
    {
      if (SetEvent(myvars->event) == 0)
	{
	  NSLog(@"Set event failed - %@", [NSError _last]);
	}
      else
	{
	  signalled = YES;
	}
    }
#elif defined(HAVE_SYS_EVENTFD_H)
  if (NO == signalled && myvars->outputFd >= 0)
    {
      uint64_t	val = 1;

      signalled = (write(myvars->outputFd, &val, 8) > 0) ? YES : NO;
    }
#else
  if (NO == signalled)
    {
      NSTimeInterval	start = 0.0;

      while (myvars->outputFd >= 0
	&& NO == (signalled = (write(myvars->outputFd, "0", 1) == 1) ? YES : NO))
	{
	  NSTimeInterval	now = [NSDate timeIntervalSinceReferenceDate];

	  if (0.0 == start)
	    {
	      start = now;
	    }
	  else if (now - start >= 1.0)
	    {
	      NSLog(@"Unable to signal %@ within a second; blocked?", self);
	      break;
	    }
	  GS_MUTEX_UNLOCK(myvars->threadLock);
	  GS_MUTEX_LOCK(myvars->threadLock);
	}
    }
#endif

  if (signalled && performer != nil)
    {
      [myvars->threadPerformers addObject: performer];
      NSDebugMLLog(@"NSRunLoop", @"Added %@ thread", performer);
    }
  GS_MUTEX_UNLOCK(myvars->threadLock);

  if (NO == signalled && performer != nil)
    {
      [performer invalidate];
    }
}

@end

/**
 *  <p><code>NSRunLoop</code> instances handle various utility tasks that must
 *  be performed repetitively in an application, such as processing input
 *  events, listening for distributed objects communications, firing
 *  [NSTimer]s, and sending notifications and other messages
 *  asynchronously.</p>
 *
 * <p>There is one run loop per thread in an application, which
 *  may always be obtained through the <code>+currentRunLoop</code> method
 *  (you cannot use -init or +new),
 *  however unless you are using the AppKit and the <code>NSApplication</code>
 *  class, the  run loop will not be started unless you explicitly send it a
 *  <code>-run</code> message.</p>
 *
 * <p>At any given point, a run loop operates in a single <em>mode</em>, usually
 * <code>NSDefaultRunLoopMode</code>.  Other options include
 * <code>NSConnectionReplyMode</code>, and certain modes used by the AppKit.</p>
 */
@implementation NSRunLoop

+ (void) initialize
{
  if (self == [NSRunLoop class])
    {
      unsigned	index;

      /* The common structure contains lock protected information about
       * events which have been triggered. Any run loop watching for
       * an event can handle that event if it is marked as signalled.
       */
      GS_MUTEX_INIT(sharedEvents.lock);
      for (index = 0; index <= ET_TRIGGER; index++)
	{
	  GSIMapInitWithZoneAndCapacity(&sharedEvents.signalled[index],
	    NSDefaultMallocZone(), 100);
	}
      sharedEvents.handled = 0;

      [self currentRunLoop];
      theFuture = RETAIN([NSDate distantFuture]);
      RELEASE([NSObject leakAt: &theFuture]);
    }
}

+ (NSRunLoop*) _runLoopForThread: (NSThread*) aThread
{
  return GSRunLoopForThread(aThread);
}

+ (NSRunLoop*) currentRunLoop
{
  return [self _runLoopForThread: nil];
}

+ (NSRunLoop*) mainRunLoop
{
  return [self _runLoopForThread: [NSThread mainThread]];
}

- (id) init
{
  DESTROY(self);
  return nil;
}

- (void) dealloc
{
  if (myvars)
    {
      [self _invalidateThreadPerformers];
      GS_MUTEX_DESTROY(myvars->threadLock);
      GSIArrayEmpty(myvars->performers);
      NSZoneFree(myvars->performers->zone, (void*)myvars->performers);
      DESTROY(myvars->timersPending);
      GSIArrayEmpty(myvars->timersUnused);
      NSZoneFree(myvars->timersUnused->zone, (void*)myvars->timersUnused);
      GSIArrayEmpty(myvars->watchers);
      NSZoneFree(myvars->watchers->zone, (void*)myvars->watchers);
      GSIMapEmptyMap(myvars->portMap);
      NSZoneFree(myvars->portMap->zone, (void*)myvars->portMap);
      GSIMapEmptyMap(myvars->oldPortMap);
      NSZoneFree(myvars->oldPortMap->zone, (void*)myvars->oldPortMap);
#if	defined(_WIN32)
      if (myvars->handleMap) DESTROY(myvars->handleMap);
      if (myvars->winMsgMap) DESTROY(myvars->winMsgMap);
#else
#if defined(HAVE_SYS_EPOLL_H) && defined(HAVE_EPOLL_CREATE1)
      if (myvars->ss.epfd >= 0) close(myvars->ss.epfd);
      if (myvars->ss.events) NSZoneFree(NSDefaultMallocZone(), myvars->ss.events);
      if (myvars->ss.registered) NSZoneFree(NSDefaultMallocZone(), myvars->ss.registered);
      if (myvars->ss.desired) NSZoneFree(NSDefaultMallocZone(), myvars->ss.desired);
      if (myvars->ss.dirtyFds) NSZoneFree(NSDefaultMallocZone(), myvars->ss.dirtyFds);
      if (myvars->ss.inDirty) NSZoneFree(NSDefaultMallocZone(), myvars->ss.inDirty);
      if (myvars->ss.epermFds) NSZoneFree(NSDefaultMallocZone(), myvars->ss.epermFds);
#elif defined(HAVE_POLL_F)
      if (myvars->ss.pollfds) NSZoneFree(NSDefaultMallocZone(), myvars->ss.pollfds);
      if (myvars->ss.index) NSZoneFree(NSDefaultMallocZone(), myvars->ss.index);
#endif
#endif
      if (myvars->contextMap != 0)
	{
	  NSFreeMapTable(myvars->contextMap);
	}
      NSZoneFree(NSDefaultMallocZone(), myvars);
      _internal = NULL;
    }
  DEALLOC
}

/**
 * Returns the current mode of this runloop.  If the runloop is not running
 * then this method returns nil.
 */
- (NSString*) currentMode
{
  if (myvars->currentContext)
    {
      return myvars->currentContext->mode;
    }
  return nil;
}




/**
 * Adds a timer to the loop in the specified mode.<br />
 * Timers are removed automatically when they are invalid.<br />
 */
- (void) addTimer: (NSTimer*)timer
	  forMode: (NSString*)mode
{
  const void	*loop = (const void*)self;
  GSRunLoopCtxt	*context;
  uint64_t	modeBit;

  if ([timer isKindOfClass: [NSTimer class]] == NO
    || [timer isProxy] == YES)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"[%@-%@] not a valid timer",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd)];
    }
  if (timer->_loop != loop && timer->_loop != nil)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"[%@-%@] timer already scheduled in another runloop",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd)];
    }
  if ([mode isKindOfClass: [NSString class]] == NO)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"[%@-%@] not a valid mode",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd)];
    }
  context = contextForMode(myvars, mode);

  NSDebugMLLog(@"NSRunLoop", @"add timer for %f in %@",
    [[timer fireDate] timeIntervalSinceReferenceDate], mode);

  timer->_loop = loop;	// Not retained.

  modeBit = (UINT64_C(1) << context->modeIndex);

  /* We only add the timer if it is not already present in this mode.
   */
  if (0 == (timer->_modeMask & modeBit))
    {
      unsigned	i;

      GS_MUTEX_LOCK(myvars->timersLock);

      /* If the timer is not yet scheduled, add it to the pending heap.
       * Otherwise it will already be there (or be in the unused array).
       */
      if (0 == timer->_modeMask)
	{
	  [myvars->timersPending push: timer];
	}
      timer->_modeMask |= modeBit;

      /* Having added the timer, see if we have such a large number of
       * timers that we should generate a warning message.
       */
      i = [myvars->timersPending count] + GSIArrayCount(myvars->timersUnused);
      if (i % 1000 == 0 && i > myvars->timersMax)
	{
	  myvars->timersMax = i;
	}
      else
	{
	  i = 0;	// No warning required
	}
      GS_MUTEX_UNLOCK(myvars->timersLock);
      if (i > 0)
	{
	  NSLog(@"WARNING ... there are %u timers scheduled in %@", i, self);
	}
    }
}



/* Ensure that the fire date has been updated either by the timeout handler
 * updating it or by incrementing it ourselves.<br />
 * Return YES if it was updated, NO if it was invalidated.
 */
static BOOL
updateTimer(NSTimer *t, NSDate *d, NSTimeInterval now)
{
  if (timerInvalidated(t))
    {
      return NO;
    }
  if (timerDate(t) == d)
    {
      NSTimeInterval	base = [d timeIntervalSinceReferenceDate];
      NSTimeInterval	increment = [t timeInterval];
      NSTimeInterval	ti;

      if (increment <= 0.0)
	{
	  /* Should never get here ... unless a subclass is returning
	   * a bad interval ... we return NO so that the timer gets
	   * removed from the loop.
	   */
	  NSLog(@"WARNING timer %@ had bad interval ... removed", t);
	  return NO;
	}

      ti = (now - base);
      if (ti <= increment)
	{
	  ti = increment;
	}
      else
	{
	  ti = (floor(ti / increment) + 1) * increment;
	}
      ti += base;
      RELEASE(t->_date);
      t->_date = [[NSDate alloc] initWithTimeIntervalSinceReferenceDate: ti];
    }
  return YES;
}

/* Must only be called inside locked region since another thread may alter
 * the pending timers heap.
 * This scans for a timer in the mode matching the bits argument.
 * Invalidated timers are simply removed from the heap, while timers
 * not matching the mode bits are transferred to the 'unused' array.
 * The returned timer is not removed from the heap.
 */
static NSTimer *
firstMatchingTimer(GSRLInternal *loop, uint64_t bits)
{
  NSTimer	*timer = [loop->timersPending peek];
  GSIArray	u = loop->timersUnused;

  while (timer != nil)
    {
      if (timerInvalidated(timer))
	{
	  timer = [loop->timersPending next];
	  continue;
	}
      if ((timer->_modeMask & bits) == 0)
	{
	  GSIArrayItem	i;

	  i.obj = [loop->timersPending popRetained];
	  GSIArrayInsertSortedNoRetain(u, i, timerCmp);
	  timer = [loop->timersPending peek];
	  continue;
	}
      return timer;
    }
  return nil;
}

- (NSDate*) _limitDateForContext: (GSRunLoopCtxt *)context
{
  CREATE_AUTORELEASE_POOL(arp);
  NSDate		*when = nil;
  uint64_t		bits = (UINT64_C(1) << context->modeIndex);
  NSTimeInterval	now;
  NSDate                *earliest;
  NSDate		*d;
  NSTimer		*timer;
  NSTimeInterval	ti;

  /* Save current time so we don't keep redoing system call to
   * get it and so that we check timer fire dates against a known
   * value at the point when the method was called.
   * If we refetched the date after firing each timer, the time
   * taken in firing the timer could be large enough so we would
   * just keep firing the timer repeatedly and never return from
   * this method.
   */
  now = GSPrivateTimeNow();

  /* Set up bit to match timers we are interested in.
   */
  if ((bits & myvars->commonModeMask) == bits)
    {
      bits |= RunLoopCommonModesBit;
    }

  /* Fire the oldest/first valid timer whose fire date has passed
   * and fire it.
   */
  GS_MUTEX_LOCK(myvars->timersLock);
  timer = firstMatchingTimer(myvars, bits);
  while (timer != nil)
    {
      d = timerDate(timer);
      ti = [d timeIntervalSinceReferenceDate];
      if (ti > now)
	{
	  /* Timer date is in the future: we can't fire it.
	   */
	  break;
	}

      /* Remove timer before firing so we will not fire it in any
       * nested loop iteration during firing.
       */
      timer = [myvars->timersPending popRetained];
      GS_MUTEX_UNLOCK(myvars->timersLock);

      if (myvars->isDebugging)
	{
	  NSLog(@"Fireing timer for %@ (%f secondss ago)",
	    timestamp(d), now - ti);
	}
      [timer fire];
      GSPrivateNotifyASAP(context->mode);
      IF_NO_ARC([arp emptyPool];)

      GS_MUTEX_LOCK(myvars->timersLock);
      if (0 == (bits & RunLoopCommonModesBit))
	{
	  /* It's possible that firing the timer could have changed the 
	   * common modes of the loop so that our current mode has become
	   * one of the common modes.  Recheck to be sure.
	   */
	  if ((bits & myvars->commonModeMask) == bits)
	    {
	      bits |= RunLoopCommonModesBit;
	    }
	}

      now = GSPrivateTimeNow();
      if (updateTimer(timer, d, now))
	{
	  /* Updated ... replace in heap.
	   */
	  [myvars->timersPending push: timer];
	}
      RELEASE(timer);

      /* Find the next timer usable in this mode.
       */
      timer = firstMatchingTimer(myvars, bits);
      break;
    }
  GS_MUTEX_UNLOCK(myvars->timersLock);

  /* Now, find the earliest remaining timer date while removing
   * any invalidated timers.
   */
  earliest = (timer ? timerDate(timer) : nil);

  DESTROY(arp);

  /* The earliest date of a valid timeout is retained in 'when'
   * and used as our limit date.
   */
  if (earliest != nil)
    {
      when = AUTORELEASE(RETAIN(earliest));
    }
  else
    {
      GSIArray		watchers = myvars->watchers;
      unsigned		i = GSIArrayCount(watchers);
      uint64_t		watchBits = (UINT64_C(1) << context->modeIndex);

      if (myvars->commonModeMask & watchBits)
	{
	  watchBits |= RunLoopCommonModesBit;
	}

      while (i-- > 0)
        {
          GSRunLoopWatcher	*w = GSIArrayItemAtIndex(watchers, i).obj;

          if (w->_invalidated == YES || 0 == w->modeMask)
            {
              GSIArrayRemoveItemAtIndex(watchers, i);
            }
          else if ((w->modeMask & watchBits) != 0)
            {
              when = theFuture;
            }
        }
    }

  return when;
}

/**
 * Fires timers whose fire date has passed, and checks timers and limit dates
 * for input sources, determining the earliest time that any future timeout
 * becomes due.  Returns that date/time.<br />
 * Returns distant future if the loop contains no timers, just input sources
 * without timeouts.<br />
 * Returns nil if the loop contains neither timers nor input sources.
 */
- (NSDate*) limitDateForMode: (NSString*)mode
{
  GSRunLoopCtxt		*saved = runStart(myvars, mode);
  NSDate		*when = nil;
  BOOL			debug = myvars->isDebugging || GSDebugSet(@"NSRunLoop");

  NS_DURING
    {
      when = [self _limitDateForContext: myvars->currentContext];
    }
  NS_HANDLER
    {
      runRestore(myvars, saved);
      [localException raise];
    }
  NS_ENDHANDLER

  if (debug)
    {
      NSLog(@"-[%s limitDateForMode: %@] returns %@.",
	class_getName(object_getClass(self)), mode, timestamp(when));
    }
  runRestore(myvars, saved);
  return when;
}

/**
 * Listen for events from input sources.<br />
 * If limit_date is nil or in the past, then don't wait;
 * just fire timers, poll inputs and return, otherwise block
 * (firing timers when they are due) until input is available
 * or until the earliest limit date has passed (whichever comes first).<br />
 * If the supplied mode is nil, uses NSDefaultRunLoopMode.<br />
 * If there are no input sources or timers in the mode, returns immediately.
 */
- (void) acceptInputForMode: (NSString*)mode
		 beforeDate: (NSDate*)limit_date
{
  GSRunLoopCtxt		*saved = runStart(myvars, mode);
  GSRunLoopCtxt		*context = myvars->currentContext;
  CREATE_AUTORELEASE_POOL(arp);
  NSTimeInterval	start = 0;
  NSTimeInterval	ti = 0;
  int64_t		timeout_us;
  BOOL          	debug = myvars->isDebugging || GSDebugSet(@"NSRunLoop");

  if (debug)
    {
      NSLog(@"-[%s acceptInputForMode: %@ beforeDate: %@]",
	class_getName(object_getClass(self)), mode, timestamp(limit_date));
      start = [NSDate timeIntervalSinceReferenceDate];
    }

  [self _fireThreadPerformers];

  NS_DURING
    {
      NSDate    *when;

      when = [self _limitDateForContext: context];
      if (nil == when)
	{
	  if (debug)
	    {
	      NSLog(@"no inputs or timers in mode %@", mode);
	    }
	}
      else
	{
	  if (nil == limit_date)
	    {
	      when = nil;
	    }
	  else
	    {
	      when = [when earlierDate: limit_date];
	    }
	}

      /* Find out how much time we should wait, and set SELECT_TIMEOUT. */
      if (nil == when || (ti = [when timeIntervalSinceNow]) <= 0.0)
	{
	  /* Don't wait at all. */
	  timeout_us = 0;
	}
      else
	{
	  /* Wait until the LIMIT_DATE. */
	  if (ti >= INT64_MAX / 1000000)
	    {
	      timeout_us = INT64_MAX;	// Far future.
	    }
	  else
	    {
	      timeout_us = (int64_t)ceil(ti * 1000000.0);
	    }
	}

      if (debug)
	{
	  NSLog(@"-[%s %s] accept I/P before %"PRId64" microsec from now in %@",
	    class_getName(object_getClass(self)), sel_getName(_cmd),
	    timeout_us, mode);
	}

      if (NO == [context pollUntil: timeout_us])
	{
	  GSPrivateNotifyIdle(context->mode);
	}
      [self _fireThreadPerformers];

      GSPrivateNotifyASAP(context->mode);

      /* See if any timers should have fired while we were accepting input.
       */
      [self _limitDateForContext: context];
    }
  NS_HANDLER
    {
      runRestore(myvars, saved);
      [localException raise];
    }
  NS_ENDHANDLER

  if (debug)
    {
      NSTimeInterval	end = [NSDate timeIntervalSinceReferenceDate];

      NSLog(@"-[%s %s] completed duration %fs.",
	class_getName(object_getClass(self)), sel_getName(_cmd),
	end - start);
    }
  runRestore(myvars, saved);
  RELEASE(arp);
}

- (BOOL) runMode: (NSString*)mode beforeDate: (NSDate*)date
{
  GSRunLoopCtxt		*saved = runStart(myvars, mode);
  GSRunLoopCtxt		*context = myvars->currentContext;
  CREATE_AUTORELEASE_POOL(arp);
  NSDate		*d;
  BOOL			debug = myvars->isDebugging || GSDebugSet(@"NSRunLoop");
  NSTimeInterval	start = 0;
  NSTimeInterval	ti = 0;

  if (debug)
    {
      ti = [date timeIntervalSinceNow];
      NSLog(@"-[%s runMode: %@ beforeDate: %@] entered with delay %f",
	class_getName(object_getClass(self)), mode, timestamp(date), ti);
      start = [NSDate timeIntervalSinceReferenceDate];
    }

  /* Process any pending notifications.
   */
  GSPrivateNotifyASAP(mode);
  [self _fireThreadPerformers];
[self _checkPerformers: context];	// FIXME inter-thread operations only

  /* Find out how long we can wait before first limit date.
   */
  d = [self limitDateForMode: mode];
  if (nil == d)
    {
      /* As there are no input sources or timers, return immediately.
       * We must NOT poll for events in this case: polling would give us
       * system events such as libdispatch or inter-thread messaging,
       * and we are not supposed to be handling them at this point.
       */
      if (debug)
	{
	  NSTimeInterval	end = [NSDate timeIntervalSinceReferenceDate];

	  NSLog(@"-[%s %s] returns NO duration %fs.",
	    class_getName(object_getClass(self)), sel_getName(_cmd),
	    end - start);
	}
      runRestore(myvars, saved);
      RELEASE(arp);
      return NO;
    }

  /* Use the earlier of the two dates we have (nil date is like distant past).
   */
  if (nil == date)
    {
      [self acceptInputForMode: mode beforeDate: nil];
    }
  else
    {
      /* Retain the date in case the firing of a timer (or some other event)
       * releases it.
       */
      d = [[d earlierDate: date] copy];
      [self acceptInputForMode: mode beforeDate: d];
      RELEASE(d);
    }

  if (debug)
    {
      NSTimeInterval	end = [NSDate timeIntervalSinceReferenceDate];

      NSLog(@"-[%s %s] returns YES duration %fs.",
	class_getName(object_getClass(self)), sel_getName(_cmd), end - start);
    }
  runRestore(myvars, saved);
  RELEASE(arp);
  return YES;
}

- (void) run
{
  [self runUntilDate: theFuture];
}

- (void) runUntilDate: (NSDate*)date
{
  /* Positive values are in the future. */
  while (NO == myvars->isStopped)
    {
      BOOL	mayDoMore;

      mayDoMore = [self runMode: NSDefaultRunLoopMode beforeDate: date];
      if (nil == date || [date timeIntervalSinceNow] <= 0.0)
        {
          mayDoMore = NO;
        }
      if (NO == mayDoMore)
	{
	  break;
	}
    }
  myvars->isStopped = NO;
}

@end

/* For internal use by base library.
 */
@implementation	NSRunLoop (Internal)
+ (NSString*) nameOfEventType: (RunLoopEventType)type
{
  NSString	*t;

#if	defined(_WIN32)
  if (type == ET_HANDLE) t = @"winhandle";
  else if (type == ET_WINMSG) t = @"winmessage";
#else
  if (type == ET_RDESC) t = @"rdesc";
  else if (type == ET_WDESC) t = @"wdesc";
  else if (type == ET_EDESC) t = @"edesc";
#endif
  else if (type == ET_RPORT) t = @"rport";
  else if (type == ET_TRIGGER) t = @"trigger";
  else t = @"unknown";

  return t;
}

/* Called when the fire date of a scheduled timer changes, to move the
 * timer to its new position in the heap (if it is present in the heap).
 * Under normal operation this is not needed/used since timers are
 * temporarily removed while firing and replace in the heap afterwards.
 */
+ (void) _repositionTimer: (NSTimer*)timer
{
  if (timer && NO == timerInvalidated(timer) && timer->_loop)
    {
      GSRLInternal	*vars;

      vars = (GSRLInternal*)((NSRunLoop*)timer->_loop)->_internal;
      GS_MUTEX_LOCK(vars->timersLock);
      [vars->timersPending repositionObject: timer];
      GS_MUTEX_UNLOCK(vars->timersLock);
    }
}

- (id) _init
{
  if (nil != (self = [super init]))
    {
      NSZone	*z = NSDefaultMallocZone();

      _internal = (GSRLInternal*)NSZoneCalloc(z, 1, sizeof(GSRLInternal));
      myvars->events = &sharedEvents;
      myvars->contextMap = NSCreateMapTable(
	NSNonRetainedObjectMapKeyCallBacks, NSObjectMapValueCallBacks, 0);
      // The first mode (index 0, bitmask 1) must be NSDefaultRunLoopMode
      contextForMode(myvars, NSDefaultRunLoopMode);
      myvars->commonModeMask |= UINT64_C(1);
      // The second mode (index 1, bitmask 2) must be NSRunLoopCommonModes
      contextForMode(myvars, NSRunLoopCommonModes);

      /* Initialise inter-thread wakeup and performer structures.
       */
    {
#ifdef _WIN32
      if ((myvars->event = CreateEvent(NULL, TRUE, FALSE, NULL))
	== INVALID_HANDLE_VALUE)
	{
	  DESTROY(self);
	  [NSException raise: NSInternalInconsistencyException
	    format: @"Failed to create event to handle perform in thread"];
	}
#elif defined(HAVE_SYS_EVENTFD_H)
      int	desc;

      myvars->inputFd = -1;
      myvars->outputFd = -1;
      if ((desc = eventfd(0, 0)) >= 0)
	{
	  int	e;

	  myvars->inputFd = desc;
	  myvars->outputFd = desc;
	  if ((e = fcntl(desc, F_GETFL, 0)) >= 0)
	    {
	      e |= O_NONBLOCK;
	      if (fcntl(desc, F_SETFL, e) < 0)
		{
		  [NSException raise: NSInternalInconsistencyException
		    format: @"Failed to set non block for perform in thread"];
		}
	    }
	  else
	    {
	      [NSException raise: NSInternalInconsistencyException
		format: @"Failed to get non block for perform in thread"];
	    }
	}
      else
	{
	  DESTROY(self);
	  [NSException raise: NSInternalInconsistencyException
	    format: @"Failed to create eventfd to handle perform in thread"];
	}
#else
      int	fd[2];

      if (pipe(fd) == 0)
	{
	  int	e;

	  myvars->inputFd = fd[0];
	  myvars->outputFd = fd[1];
	  if ((e = fcntl(myvars->inputFd, F_GETFL, 0)) >= 0)
	    {
	      e |= O_NONBLOCK;
	      if (fcntl(myvars->inputFd, F_SETFL, e) < 0)
		{
		  [NSException raise: NSInternalInconsistencyException
		    format: @"Failed to set non block for perform in thread"];
		}
	    }
	  else
	    {
	      [NSException raise: NSInternalInconsistencyException
		format: @"Failed to get non block for perform in thread"];
	    }
	  if ((e = fcntl(myvars->outputFd, F_GETFL, 0)) >= 0)
	    {
	      e |= O_NONBLOCK;
	      if (fcntl(myvars->outputFd, F_SETFL, e) < 0)
		{
		  [NSException raise: NSInternalInconsistencyException
		    format: @"Failed to set non block for perform in thread"];
		}
	    }
	  else
	    {
	      [NSException raise: NSInternalInconsistencyException
		format: @"Failed to get non block for perform in thread"];
	    }
	}
      else
	{
	  DESTROY(self);
	  [NSException raise: NSInternalInconsistencyException
	    format: @"Failed to create pipe to handle perform in thread"];
	}
#endif
    }
      GS_MUTEX_INIT(myvars->threadLock);
      myvars->threadPerformers = [NSMutableArray new];

      /* Initialise the lock and array for holding performers.
       */
      GS_MUTEX_INIT(myvars->performersLock);
      myvars->performers
	= NSZoneMalloc(NSDefaultMallocZone(), sizeof(GSIArray_t));
      GSIArrayInitWithZoneAndCapacity(myvars->performers, z, 8);

      /* Initialise the lock and data structures for holding timers.
       */
      GS_MUTEX_INIT(myvars->timersLock);
      myvars->timersPending = [[GSMinHeap allocWithZone: z]
        initWithCapacity: 100 andComparator: NULL];
      myvars->timersUnused
	= NSZoneMalloc(NSDefaultMallocZone(), sizeof(GSIArray_t));
      GSIArrayInitWithZoneAndCapacity(myvars->timersUnused, z, 8);

      /* Initialise the data structures for holding watchers.
       */
      myvars->watchers = NSZoneMalloc(z, sizeof(GSIArray_t));
      GSIArrayInitWithZoneAndCapacity(myvars->watchers, z, 8);
      myvars->portMap = NSZoneMalloc(z, sizeof(GSIMapTable_t));
      GSIMapInitWithZoneAndCapacity(myvars->portMap, z, 8);
      myvars->oldPortMap = NSZoneMalloc(z, sizeof(GSIMapTable_t));
      GSIMapInitWithZoneAndCapacity(myvars->oldPortMap, z, 8);
#if	defined(_WIN32)
      myvars->handleMap = NSCreateMapTable(NSIntegerMapKeyCallBacks,
	[myvars->contexts[0] watcherCallbacks], 0);
      myvars->winMsgMap = NSCreateMapTable(NSIntegerMapKeyCallBacks,
	[myvars->contexts[0] watcherCallbacks], 0);
#else
#if defined(HAVE_SYS_EPOLL_H) && defined(HAVE_EPOLL_CREATE1)
      myvars->ss.epfd = epoll_create1(EPOLL_CLOEXEC);
      if (myvars->ss.epfd < 0)
	{
	  DESTROY(self);
	  [NSException raise: NSInternalInconsistencyException
	    format: @"Failed to create epoll descriptor - %@", [NSError _last]];
	}
#endif
#endif

    }
  return self;
}

- (GSRLInternal*) _internal
{
  return myvars;
}

- (uint64_t) _mask: (NSArray*)modes
{
  uint64_t	bits = 0;

  if (nil == modes)
    {
      bits = UINT64_MAX;	// Match all modes
    }
  else if ([modes isProxy])
    {
      GSRunLoopCtxt	*context;
      unsigned		count;
      unsigned		i;

      count = [modes count];
      for (i = 0; i < count; i++)
	{
	  context = contextForMode(myvars, [modes objectAtIndex: i]);
	  if (context)
	    {
	      bits |= (UINT64_C(1) << context->modeIndex);
	    }
	}
    }
  else
    {
      GSRunLoopCtxt	*context;

      GS_FOR_IN(NSString*, mode, modes)
      context = contextForMode(myvars, mode);
      if (context)
	{
	  bits |= (UINT64_C(1) << context->modeIndex);
	}
      GS_END_FOR(modes)
    }
  return bits;
}
@end


/**
 * OpenStep-compatibility methods for [NSRunLoop].  These methods are also
 * all in OS X.
 */
@implementation	NSRunLoop (OPENSTEP)

/**
 * Adds port to be monitored in given mode.
 */
- (void) addPort: (NSPort*)port
         forMode: (NSString*)mode
{
  [self addEvent: (void*)port
	    type: ET_RPORT
	 watcher: (id<RunLoopEvents>)port
	 forMode: (NSString*)mode];
}

/**
 * Cancels any perform operations set up for the specified target
 * in the receiver.
 */
- (void) cancelPerformSelectorsWithTarget: (id)target
{
  GSIArray	performers;
  unsigned	count;

  GS_MUTEX_LOCK(myvars->performersLock);
  performers = myvars->performers;
  count = GSIArrayCount(performers);
  while (count--)
    {
      GSRunLoopPerformer	*p;

      p = GSIArrayItemAtIndex(performers, count).obj;
      if (p->target == target)
	{
	  p->invalidated = YES;
	  GSIArrayRemoveItemAtIndex(performers, count);
	}
    }
  GS_MUTEX_UNLOCK(myvars->performersLock);
}

/**
 * Cancels any perform operations set up for the specified target
 * in the receiver, but only if the value of aSelector and argument
 * with which the performs were set up match those supplied.<br />
 * Matching of the argument may be either by pointer equality or by
 * use of the [NSObject-isEqual:] method.
 */
- (void) cancelPerformSelector: (SEL)aSelector
			target: (id)target
		      argument: (id)argument
{
  GSIArray	performers;
  unsigned	count;

  GS_MUTEX_LOCK(myvars->performersLock);
  performers = myvars->performers;
  count = GSIArrayCount(performers);

  while (count--)
    {
      GSRunLoopPerformer	*p;

      p = GSIArrayItemAtIndex(performers, count).obj;
      if (p->target == target && sel_isEqual(p->selector, aSelector)
	&& (p->argument == argument || [p->argument isEqual: argument]))
	{
	  p->invalidated = YES;
	  GSIArrayRemoveItemAtIndex(performers, count);
	}
    }
  GS_MUTEX_UNLOCK(myvars->performersLock);
}

/**
 *  Configure event processing for acting as a server process for distributed
 *  objects.  (In the current implementation this is a no-op.)
 */
- (void) configureAsServer
{
  return;	/* Nothing to do here */
}

/**
 * Sets up sending of aSelector to target with argument.<br />
 * The selector is sent before the next runloop iteration (unless
 * cancelled before then) in any of the specified modes.<br />
 * The target and argument objects are retained.<br />
 * The order value is used to determine the order in which messages
 * are sent if multiple messages have been set up. Messages with a lower
 * order value are sent first.<br />
 * If the modes array is empty, this method has no effect.<br />
 * If it is nil, we match all modes.
 */
- (void) performSelector: (SEL)aSelector
		  target: (id)target
		argument: (id)argument
		   order: (NSUInteger)order
		   modes: (NSArray*)modes
{
  uint64_t	bits = [self _mask: modes];
  unsigned	i;

  if (bits)
    {
      GSRunLoopPerformer	*p;
      GSIArrayItem		item;

      p = [[GSRunLoopPerformer alloc] initWithSelector: aSelector
						target: target
					      argument: argument
						 order: order];
      p->bits = bits;
      item.obj = p;
      GS_MUTEX_LOCK(myvars->performersLock);
      GSIArrayInsertSortedNoRetain(myvars->performers, item, performerCmp);
      i = GSIArrayCount(myvars->performers);
      GS_MUTEX_UNLOCK(myvars->performersLock);
      if (i % 1000 == 0 && i > myvars->performersMax)
	{
	  myvars->performersMax = i;
	  if (sel_isEqual(aSelector, @selector(fire)))
	    {
	      NSLog(@"WARNING ... there are %u performers scheduled"
		@" in %@\n(Latest: fires %@)",
		i, self, target);
	    }
	  else
	    {
	      NSLog(@"WARNING ... there are %u performers scheduled"
		@" in %@\n(Latest: [%@ %@])",
		i, self, NSStringFromClass([target class]),
		NSStringFromSelector(aSelector));
	    }
	}
    }
}

/**
 * Removes port to be monitored from given mode.
 * Ports are also removed if they are detected to be invalid.
 */
- (void) removePort: (NSPort*)port
            forMode: (NSString*)mode
{
  [self removeEvent: (void*)port type: ET_RPORT forMode: mode];
}

@end




@interface      NSTimer (DelayedPerform)
- (void) cancelPerformTarget: (id)object
		    selector: (SEL)selector
			 arg: (id)obj;
- (id) initWithDelay: (NSTimeInterval)delay
              target: (id)object
            selector: (SEL)selector
                 arg: (id)obj;
@end

@implementation NSObject (TimedPerformers)

/*
 * Cancels any perform operations set up for the specified target
 * in the current run loop.
 */
+ (void) cancelPreviousPerformRequestsWithTarget: (id)target
{
  GSRLInternal	*loop = [[NSRunLoop currentRunLoop] _internal];
  GSMinHeap	*heap;

  GS_MUTEX_LOCK(loop->timersLock);
  consolidateTimers(loop);
  heap = loop->timersPending;
  GS_FOR_IN(NSTimer*, t, heap)
  [t cancelPerformTarget: target selector: NULL arg: nil];
  GS_END_FOR(heap)
  GS_MUTEX_UNLOCK(loop->timersLock);
}

/*
 * Cancels any perform operations set up for the specified target
 * in the current loop, but only if the value of aSelector and argument
 * with which the performs were set up match those supplied.<br />
 * Matching of the argument may be either by pointer equality or by
 * use of the [NSObject-isEqual:] method.
 */
+ (void) cancelPreviousPerformRequestsWithTarget: (id)target
					selector: (SEL)aSelector
					  object: (id)arg
{
  GSRLInternal	*loop = [[NSRunLoop currentRunLoop] _internal];
  GSMinHeap	*heap;

  GS_MUTEX_LOCK(loop->timersLock);
  consolidateTimers(loop);
  heap = loop->timersPending;
  GS_FOR_IN(NSTimer*, t, heap)
  [t cancelPerformTarget: target selector: aSelector arg: arg];
  GS_END_FOR(heap)
  GS_MUTEX_UNLOCK(loop->timersLock);
}

- (void) performSelector: (SEL)s
	      withObject: (id _Nullable)arg
	      afterDelay: (NSTimeInterval)seconds
{
  NSRunLoop	*l = [NSRunLoop currentRunLoop];
  NSTimer	*t = [NSTimer alloc];

  t = [t initWithDelay: seconds target: self selector: s arg: arg];
  if (t)
    {
      [l addTimer: t forMode: NSDefaultRunLoopMode];
      t->_modeMask = UINT64_MAX;	// Any/all modes
      RELEASE(t);			// Retained in loop
    }
}

- (void) performSelector: (SEL)s
	      withObject: (id _Nullable)arg
	      afterDelay: (NSTimeInterval)seconds
		 inModes: (NSArray*)modes
{
  if ([modes count] > 0)
    {
      NSRunLoop	*l = [NSRunLoop currentRunLoop];
      NSTimer	*t = [NSTimer alloc];

      t = [t initWithDelay: seconds target: self selector: s arg: arg];
      GS_FOR_IN(NSString*, mode, modes)
      [l addTimer: t forMode: mode];
      GS_END_FOR(modes)
      RELEASE(t);			// Retained in loop
    }
}

@end

