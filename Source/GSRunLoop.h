#ifndef __GSRunLoop_h_GNUSTEP_BASE_INCLUDE
#define __GSRunLoop_h_GNUSTEP_BASE_INCLUDE
/** 
   Copyright (C) 2008-2026 Free Software Foundation, Inc.

   By: Richard Frith-Macdonald <richard@brainstorm.co.uk>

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

*/

#import "common.h"
#import "Foundation/NSException.h"
#import "Foundation/NSMapTable.h"
#import "Foundation/NSRunLoop.h"
#import "GNUstepBase/GSMinHeap.h"
#import "GSPThread.h"
#import "GSPrivate.h"

#ifdef HAVE_SYS_TYPES_H
#include <sys/types.h>
#endif
#ifdef HAVE_SYS_TIME_H
#include <sys/time.h>
#endif
#ifdef HAVE_SYS_EPOLL_H
#include <sys/epoll.h>
#endif

#ifdef HAVE_POLL_F
#include <poll.h>
#endif

static inline uint64_t
myHash(uint64_t x)
{
/* Use SplitMix64 to get a good distribution of bits from a pointer.
 * This should be good for objects/handles, but when we are storing
 * file descriptors we would probably do well with no hashing/mixing.
 */
  x ^= (x >> 30);
  x *= UINT64_C(0xbf58476d1ce4e5b9);
  x ^= (x >> 27);
  x *= UINT64_C(0x94d049bb133111eb);
  x ^= (x >> 31);
  return x;
}

/* Setup for inline operation of maps (we have maps of events with information)
 */
#define GSI_MAP_KTYPES       		GSUNION_PTR|GSUNION_NSINT
#define GSI_MAP_VTYPES       		GSUNION_PTR|GSUNION_NSINT
#define GSI_MAP_RELEASE_KEY(M, X)       
#define GSI_MAP_RETAIN_KEY(M, X)        
#define GSI_MAP_RELEASE_VALUE(M, X)	
#define GSI_MAP_RETAIN_VALUE(M, X)      
#define GSI_MAP_HASH(M, X)              myHash((X).nsu)
#define GSI_MAP_EQUAL(M, X, Y)          ((X).ptr == (Y).ptr)

#include "GNUstepBase/GSIMap.h"

/* Setup for inline operation of arrays (we have ordered sets of watchers)
 */
#define GSI_ARRAY_TYPES       	GSUNION_OBJ|GSUNION_PTR|GSUNION_NSINT
#define GSI_ARRAY_RELEASE(A, X)	[(X).obj release]
#define GSI_ARRAY_RETAIN(A, X)	[(X).obj retain]
#include "GNUstepBase/GSIArray.h"

@class NSMapTable;
@class NSString;
@class NSThread;
@class GSRunLoopCtxt;
@class GSRunLoopWatcher;

typedef	struct {
  gs_mutex_t	lock;				// Protect this struct
  GSIMapTable_t	signalled[ET_TRIGGER + 1];	// Current signalled events
  NSUInteger	handled;			// Counter of handled events
} GSRLEvents;


/* This structure defines internal layout of an NSRunLoop instance which is
 * available to all contexts which implement functionality for that loop.
 */
typedef struct {
  GSRLEvents		*events;		/* Info common to all loops */
  void                  *sharedContextInfo;
  uint8_t               modeCount;              /* Number of known modes */
  BOOL			isMainThread;		/* Loop is in main thread */
  BOOL			isWaiting;		/* Set while blocking */
  BOOL			isStopped;		/* Set when -stop is used */
  BOOL			isDebugging;		/* Debug turned on by method */
  void			*dispatchHandle;	/* NULL or libdispatch info */
  uint64_t              commonModeMask;         /* Common modes as mask */
  NSMapTable            *contextMap;            /* Hash lookup by mode */
  GSRunLoopCtxt         *contexts[64];          /* Context for each mode */
  NSThread              *currentThread;         /* Our thread, not retained */
  GSRunLoopCtxt         *currentContext;        /* Not retained */

  gs_mutex_t		threadLock;		/* Protect threadPerformers & wakeup */
  NSMutableArray	*threadPerformers;	/* Performers from other threads */
#ifdef _WIN32
  HANDLE		event;			/* Win32 wakeup event handle */
#else
  int			inputFd;		/* Pipe/eventfd read descriptor */
  int			outputFd;		/* Pipe/eventfd write descriptor */
#endif

  gs_mutex_t		performersLock;		/* Protect performers loop */
  GSIArray              performers;     	/* Actions to be performed */
  unsigned		performersMax;		/* Number scheduled */

  gs_mutex_t		timersLock;		/* Protect timers in loop */
  GSMinHeap		*timersPending;		/* Heap of timers to check */
  GSIArray		timersUnused;		/* Timers already checked */
  unsigned		timersMax;		/* Number of timers scheduled */

  GSIArray		watchers;		/* Watchers across all modes */
  GSIMapTable		portMap;		/* Handle to port in watchers */
  GSIMapTable		oldPortMap;		/* Handle to port in watchers */
  unsigned		maxWatchers;		/* Number of watchers */
#if	defined(_WIN32)
  NSMapTable            *handleMap;		/* Maps handles to events */
  NSMapTable            *winMsgMap;		/* Maps messages to events */
#else
  struct {
#if defined(HAVE_SYS_EPOLL_H) && defined(HAVE_EPOLL_CREATE1)
    int			epfd;			/* epoll file descriptor */
    struct epoll_event	*events;		/* epoll_wait output buffer */
    unsigned		eventsCap;		/* capacity of events buffer */
    int			*registered;		/* active epoll mask per fd */
    int			*desired;		/* target epoll mask per fd */
    int			*dirtyFds;		/* fds modified this cycle */
    uint8_t		*inDirty;		/* 1 if fd is in dirtyFds */
    int			*epermFds;		/* non-epollable fds (files) */
    unsigned		epermCount;		/* count of EPERM fds */
    unsigned		dirtyCount;		/* number of dirty fds */
    unsigned		dirtyCap;		/* capacity of dirtyFds */
    unsigned		fdLimit;		/* size of registered/desired */
#elif defined(HAVE_POLL_F)
    struct pollfd 	*pollfds;
    unsigned		capacity;		/* Size of pollfds array */
    unsigned		count;			/* Number of used entries */
    int			*index;			/* Map fd to pollfds index */
    unsigned		limit;			/* Highest file descriptor */
#endif
  } ss;						/* System Specific information */
#endif

} GSRLInternal;


/* These constants are the indexes (within the contexts field above) at which
 * information for the default run loop mode and the common run loop modes are
 * stored.  These contexts are guaranteed to exist for any running loop.
 */
#define	DefaultModeIndex	0	// The defualt mode (GSRunLoopCtxt)
#define	CommonModesIndex	1	// The common modes (GSRunLoopCtxtBase)


@interface	GSRunLoopCtxtBase : NSObject
{
@public
  GSRLInternal		*loop;		/** Pointer into owning loop.	*/
  NSString		*mode;		/** The mode for this context.	*/
  unsigned		modeIndex;	/** Index of mode within loop.	*/
  unsigned		maxPerformers;
}
- (id) initWithMode: (NSString*)theMode for: (GSRLInternal*)l;
- (BOOL) runnable;	// Whether the loop can run in this mode
@end

@interface	GSRunLoopCtxt : GSRunLoopCtxtBase
{
}

- (void) clearWatcher: (void*)data type: (RunLoopEventType)type;
- (void) resetWatcher: (void*)data type: (RunLoopEventType)type;
- (id) initWithMode: (NSString*)theMode for: (GSRLInternal*)l;
- (BOOL) pollUntil: (int64_t)microseconds;

/* Callbacks for a map table whose values are watchers.
 */
- (const NSMapTableValueCallBacks) watcherCallbacks;

@end

@interface	NSRunLoop (Internal)
#if	!defined(__APPLE__)
+ (NSString*) nameOfEventType: (RunLoopEventType)type;
#endif
+ (void) _repositionTimer: (NSTimer*)timer;
- (id) _init;
- (GSRLInternal*) _internal;
- (uint64_t) _mask: (NSArray*)modes;
@end

@interface NSRunLoop (ThreadPerformers)
- (BOOL) _fireThreadPerformers;
- (void) _invalidateThreadPerformers;
- (void) _resetThreadWakeup;
- (void) _wakeForThreadPerformer: (id)performer;
@end

BOOL
GSPrivateEventSignal(GSRLEvents *events, RunLoopEventType type,
  void *handle, void *extra, BOOL debug) GS_ATTRIB_PRIVATE;

#if GS_USE_LIBDISPATCH_RUNLOOP
/* Function to drain/run libdispatch queue when an event is signalled for it.
 */
void GSPrivateDispatchDrain(void *handle) GS_ATTRIB_PRIVATE;
/* Function to return libdispatch main queue handle.
 */
void * GSPrivateDispatchHandle() GS_ATTRIB_PRIVATE;
#endif

@interface GSThreadPerform : NSObject
{
  id			receiver;
  id			argument;
  SEL			selector;
  NSConditionLock	*lock;		// Not retained.
  uint64_t		modes;
  BOOL                  invalidated;
@public
  NSException           *exception;
}
+ (NSArray*) commonModes;
+ (GSThreadPerform*) newForReceiver: (id)r
			   argument: (id)a
			   selector: (SEL)s
			     inLoop: (NSRunLoop*)p
			      modes: (NSArray*)m
			       lock: (NSConditionLock*)l;
- (void) fire;
- (void) invalidate;
- (BOOL) isInvalidated;
- (uint64_t) modes;
@end


#endif /* __GSRunLoop_h_GNUSTEP_BASE_INCLUDE */
