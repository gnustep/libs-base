/**
 * The GSRunLoopCtxt stores context information to handle polling for
 * events.  This information is associated with a particular runloop
 * mode, and persists throughout the life of the runloop instance.
 *
 *	NB.  This class is private to NSRunLoop and must not be subclassed.
 */

#import "common.h"

#import "Foundation/NSError.h"
#import "Foundation/NSNotification.h"
#import "Foundation/NSNotificationQueue.h"
#import "Foundation/NSPort.h"
#import "Foundation/NSStream.h"
#define	GENERICCTXT	1
#import "GSRunLoop.h"
#import "GSRunLoopWatcher.h"
#import "GSPrivate.h"

#define FDCOUNT 1024

static SEL	wRelSel;
static SEL	wRetSel;
static IMP	wRelImp;
static IMP	wRetImp;

static void
wRelease(NSMapTable* t, void* w)
{
  (*wRelImp)((id)w, wRelSel);
}

static void
wRetain(NSMapTable* t, const void* w)
{
  (*wRetImp)((id)w, wRetSel);
}

static const NSMapTableValueCallBacks WatcherMapValueCallBacks = 
{
  wRetain,
  wRelease,
  0
};


/* Comparison function for handles (pointers or unsigned pointer length
 * integers) when used as items in a GSIArray.
 */
static NSComparisonResult
handleSorter(GSIArrayItem v0, GSIArrayItem v1)
{
  if (v1.nsu > v0.nsu)
    {
      return NSOrderedAscending;
    }
  if (v1.nsu < v0.nsu)
    {
      return NSOrderedDescending;
    }
  return NSOrderedSame;
}


/* Function to be used only when the current thread holds the lock on
 * the event structure.  Signals an event internally.
 */
BOOL
GSPrivateEventSignal(GSRLEvents *events,
  RunLoopEventType type, void *handle, void *extra, BOOL debug)
{
  GSIMapTable	map = &events->signalled[type];
  GSIMapKey	key;
  GSIMapBucket	bucket;
  GSIMapNode	node;
  BOOL		added = NO;

  key.ptr = handle;
  bucket = GSIMapBucketForKey(map, key);
  node = GSIMapNodeForKeyInBucket(map, bucket, key);
  if (NULL == node)
    {
      node = GSIMapGetNode(map);
      node->key = key;
      GSIMapRightSizeMap(map, map->nodeCount);
      GSIMapAddNodeToBucket(bucket, node);
      map->nodeCount++;
      added = YES;
    }

  if (ET_RPORT == type)
    {
      GSIArray		a = (GSIArray)node->value.ptr;
      GSIArrayItem	item;

      /* Multiple sockets may signal the same port and we keep the
       * socket handles in a sorted array (one item for each socket
       * which has signalled).
       */
      item.ptr = extra;
      if (NULL == a)
	{
	  a = NSZoneMalloc(NSDefaultMallocZone(), sizeof(GSIArray_t));
	  GSIArrayInitWithZoneAndCapacity(a, NSDefaultMallocZone(), 8);
	  node->value.ptr = a;
	  GSIArrayAddItemNoRetain(a, item);
	}
      else
	{
	  unsigned	index;

	  /* Insert item into the sorted array only if not already present.
	   */
	  index = GSIArrayInsertionPosition(a, item, handleSorter);
	  if (0 == index || GSIArrayItemAtIndex(a, index - 1).ptr != item.ptr)
	    {
	      GSIArrayInsertItemNoRetain(a, item, index);
	    }
	  else
	    {
	      added = NO;
	    }
	}
    }
  else
    {
      node->value.ptr = extra;
    }
  if (debug)
    {
      NSLog(@"signal %@ with %"PRIdPTR"%@",
	[NSRunLoop nameOfEventType: type], (NSInteger)handle,
	(added ? @"" : @" (repeat)"));
    }
  return added;
}

#ifdef  HAVE_POLL_F
static void clrPollfd(int fd, int event, struct pollInfo *poll)
{
  int		index;
  struct pollfd *pollfds = poll->pollfds;

  if (fd < 0 || event <= 0)
    {
      return;
    }
  if (fd >= poll->limit)
    {
      return;	// No index for descriptor, so no clear necessary.
    }
  index = poll->index[fd];
  if (index < 0)
    {
      return;	// No value set for descriptor, so no clear necessary.
    }
  pollfds[index].events &= ~event;
  if (0 == pollfds[index].events)
    {
      poll->index[fd] = -1;
      poll->count--;
      /* Move pollfds entries to fill the empty slot and adjust
       * the corresponding index.
       */
      while (index < poll->count)
	{
	  pollfds[index] = pollfds[index + 1];
	  poll->index[pollfds[index].fd]--;
	  index++;
	}
    }
}

static void setPollfd(int fd, int event, struct pollInfo *poll)
{
  int		index;
  struct pollfd *pollfds = poll->pollfds;

  if (fd < 0 || event <= 0)
    {
      return;
    }
  if (fd >= poll->limit)
    {
      int oldfd_limit = poll->limit;

      poll->limit = fd + 1;
      if (0 == poll->index)
	{
	  poll->index = NSZoneMalloc(NSDefaultMallocZone(),
	    poll->limit * sizeof(*(poll->index)));
	}
      else
	{
	  poll->index = NSZoneRealloc(NSDefaultMallocZone(),
	    poll->index, poll->limit * sizeof(*(poll->index)));
	}
      do
	{
	  poll->index[oldfd_limit++] = -1;
	}
      while (oldfd_limit < poll->limit);
    }
  index = poll->index[fd];
  if (index < 0)
    {
      if (poll->count >= poll->capacity)
	{
	  poll->capacity += 8;
	  if (0 == pollfds)
	    {
	      pollfds = NSZoneRealloc(NSDefaultMallocZone(),
		pollfds, poll->capacity * sizeof (*pollfds));
	    }
	  else
	    {
	      pollfds = NSZoneRealloc(NSDefaultMallocZone(),
		pollfds, poll->capacity * sizeof (*pollfds));
	    }
	  poll->pollfds = pollfds;
	}
      index = poll->count++;
      poll->index[fd] = index;
      pollfds[index].fd = fd;
      pollfds[index].events = 0;
      pollfds[index].revents = 0;
    }
  pollfds[index].events |= event;
}
#endif


@implementation	GSRunLoopCtxtBase
- (void) dealloc
{
  RELEASE(mode);
  GSIArrayEmpty(watchers);
  NSZoneFree(watchers->zone, (void*)watchers);
  DEALLOC
}
- (id) initWithMode: (NSString*)theMode for: (GSRLInternal*)l
{
  if (nil != (self = [super init]))
    {
      NSZone	*z = [self zone];

      mode = [theMode copy];
      loop = l;
      watchers = NSZoneMalloc(z, sizeof(GSIArray_t));
      GSIArrayInitWithZoneAndCapacity(watchers, z, 8);
    }
  return self;
}
- (BOOL) runnable
{
  return NO;
}
@end

@implementation	GSRunLoopCtxt

+ (void) initialize
{
  wRelSel = @selector(release);
  wRetSel = @selector(retain);
  wRelImp = [[GSRunLoopWatcher class] instanceMethodForSelector: wRelSel];
  wRetImp = [[GSRunLoopWatcher class] instanceMethodForSelector: wRetSel];
}

- (void) clearWatcher: (void*)data type: (RunLoopEventType)type
{
#if	defined(_WIN32)
  HANDLE handle;

  switch (type)
    {
      case ET_HANDLE:
        handle = (HANDLE)(size_t)data;
        NSMapRemove(handleMap, (void*)handle);
        break;

      case ET_RPORT:
        /*
         * A port can have multiple socket handles.
         * Remove each handle associated with this port.
         */
        {
          GSRunLoopWatcher *watcher;
          NSMapEnumerator enumerator;
          void *key;

          enumerator = NSEnumerateMapTable(handleMap);

          while (NSNextMapEnumeratorPair(&enumerator,
	    &key, (void**)&watcher))
            {
              if (watcher->type == ET_RPORT
                && watcher->data == data)
                {
                  NSMapRemove(handleMap, key);
                }
            }
          NSEndMapTableEnumeration(&enumerator);
        }
        break;

      case ET_WINMSG:
        handle = (HANDLE)(size_t)data;
        NSMapRemove(winMsgMap, (void*)handle);
        break;

      case ET_TRIGGER:
        break;

      default:
        break;
    }

#else
  int	fd = (int)(intptr_t)data;

  switch (type)
    {
      case ET_EDESC: 
	clrPollfd(fd, POLLPRI, &ss);
	break;

      case ET_RDESC: 
	clrPollfd(fd, POLLIN, &ss);
	break;

      case ET_WDESC: 
	clrPollfd(fd, POLLOUT, &ss);
	break;

      case ET_TRIGGER:
	break;

      case ET_RPORT: 
	break;
    }
#endif
}

- (void) dealloc
{
#if	defined(_WIN32)
  if (handleMap) DESTROY(handleMap);
  if (winMsgMap) DESTROY(winMsgMap);
#else
#ifdef  HAVE_POLL_F
  if (ss.pollfds) NSZoneFree(NSDefaultMallocZone(), ss.pollfds);
  if (ss.index) NSZoneFree(NSDefaultMallocZone(), ss.index);
#endif
#endif
  GSIMapEmptyMap(portMap);
  NSZoneFree(portMap->zone, (void*)portMap);
  GSIMapEmptyMap(oldPortMap);
  NSZoneFree(oldPortMap->zone, (void*)oldPortMap);
  DEALLOC
}

- (BOOL) firedReady
{
  GSRLEvents	*events = loop->events;
  GSRunLoopCtxt	*ctxts[2];
  NSUInteger	contextCount;
  BOOL		debug = loop->isDebugging || GSDebugSet(@"NSRunLoop");

  ctxts[0] = self;
  if (loop->commonModeMask & (UINT64_C(1) << modeIndex))
    {
      ctxts[1] = loop->contexts[1];
    }
  else
    {
      ctxts[1] = 0;
    }
  GS_MUTEX_LOCK(events->lock);
  for (contextCount = 0; contextCount < 2; contextCount++)
    {
      GSRunLoopCtxt	*ctxt;
      GSIArray		table;
      GSRunLoopWatcher	*watcher;
      GSIMapTable	map;
      GSIMapKey		key;
      GSIMapBucket  	bucket;
      GSIMapNode	node;
      NSUInteger	count;
      NSUInteger	index;

      if (nil == (ctxt = ctxts[contextCount]))
	{
	  break;
	}
      table = ctxt->watchers;
      count = GSIArrayCount(table);
      if (debug)
	{
	  NSLog(@"Checking %u watchers in %@", (unsigned)count, ctxt->mode);
	}

      for (index = 0; index < count; index++)
	{
	  watcher = GSIArrayItemAtIndex(table, index).obj;
	  if (watcher->_invalidated)
	    {
	      while (watcher->_invalidated)
		{
		  if (debug)
		    {
		      NSLog(@"Remove invalidated watchers in %@", ctxt->mode);
		    }
		  GSIArrayRemoveItemAtIndex(table, index);
		  if (index < --count)
		    {
		      watcher = GSIArrayItemAtIndex(table, index).obj;
		    }
		  else
		    {
		      break;
		    }
		}
	      if (index >= count)
		{
		  break;	// No more watchers.
		}
	    }
	  map = &events->signalled[watcher->type];
	  key.ptr = watcher->data;
	  bucket = GSIMapBucketForKey(map, key);
	  node = GSIMapNodeForKeyInBucket(map, bucket, key);

	  if (node)
	    {
	      void	*signalledValue = node->value.ptr;

	      if (debug)
		{
		  NSLog(@"firing %@ with %"PRIdPTR" and %"PRIdPTR" in %@ to %@",
		    [NSRunLoop nameOfEventType: watcher->type],
		    (NSInteger)watcher->data, (NSInteger)signalledValue,
		    ctxt->mode, watcher->receiver);
		}
	      if (ET_RPORT == watcher->type)
		{
		  GSIArray	a = (GSIArray)node->value.ptr;

		  /* A port can be signalled from multiple sockets, and we
		   * track them in an array.
		   * When firing, we take one and remove it.
		   */
		  signalledValue = GSIArrayItemAtIndex(a, 0).ptr;
		  GSIArrayRemoveItemAtIndexNoRelease(a, 0);
		  if (GSIArrayCount(a) == 0)
		    {
		      /* Nothing left to fire for this port.
		       */
		      GSIArrayEmpty(a);
		      NSZoneFree(NSDefaultMallocZone(), a);
		      GSIMapRemoveNodeFromMap(map, bucket, node);
		      GSIMapFreeNode(map, node);
		    }
		}
	      else
		{
		  signalledValue = node->value.ptr;
		  GSIMapRemoveNodeFromMap(map, bucket, node);
		  GSIMapFreeNode(map, node);
		}
	      GS_MUTEX_UNLOCK(events->lock);
	      [watcher->receiver receivedEvent: watcher->data
					  type: watcher->type
					 extra: signalledValue
				       forMode: mode];
              GSPrivateNotifyASAP(mode);
	      return YES;
	    }
	}
    }
  GS_MUTEX_UNLOCK(events->lock);

  return NO;
}

- (id) initWithMode: (NSString*)theMode for: (GSRLInternal*)l
{
  if (nil != (self = [super initWithMode: theMode for: l]))
    {
      NSZone	*z = [self zone];

      portMap = NSZoneMalloc(z, sizeof(GSIMapTable_t));
      GSIMapInitWithZoneAndCapacity(portMap, z, 8);
      oldPortMap = NSZoneMalloc(z, sizeof(GSIMapTable_t));
      GSIMapInitWithZoneAndCapacity(oldPortMap, z, 8);
#if	defined(_WIN32)
      handleMap = NSCreateMapTable(NSIntegerMapKeyCallBacks,
	[self watcherCallbacks], 0);
      winMsgMap = NSCreateMapTable(NSIntegerMapKeyCallBacks,
	[self watcherCallbacks], 0);
#endif
    }
  return self;
}

#if	defined(HAVE_POLL_F)
static void
addPort(NSPort *port, GSIMapTable map, GSIMapTable old,
  struct pollInfo *poll, BOOL debug)
{
  NSInteger	port_fd_size = FDCOUNT;
  NSInteger	port_fd_count = FDCOUNT;
  NSInteger	port_fd_buffer[FDCOUNT];
  NSInteger	*port_fd_array = port_fd_buffer;
  GSIMapVal	value;

  [(NSSocketPort*)port getFds: port_fd_array count: &port_fd_count];
  while (port_fd_count > port_fd_size)
    {
      if (port_fd_array != port_fd_buffer) free(port_fd_array);
      port_fd_size = port_fd_count;
      port_fd_count = port_fd_size;
      port_fd_array = malloc(sizeof(NSInteger)*port_fd_size);
      [(NSSocketPort*)port getFds: port_fd_array count: &port_fd_count];
    }
  if (debug) NSLog(
    @"listening to %"PRIdPTR" port handles\n", port_fd_count);
  value.ptr = port;
  while (port_fd_count--)
    {
      int	fd = (int)port_fd_array[port_fd_count];
      GSIMapKey	key;

      key.nsi = fd;
      GSIMapAddPairNoRetain(map, key, value);
      GSIMapRemoveKey(old, key);
      if (debug) NSLog(@"socket %d maps to %@.", fd, port);
      setPollfd(fd, POLLIN, poll);
    }
  if (port_fd_array != port_fd_buffer) free(port_fd_array);
}
#endif

- (BOOL) pollUntil: (int64_t)microseconds
{
  GSRLEvents            *events = loop->events;
  BOOL                  immediate = NO;
  BOOL			fired = NO;
  BOOL			debug = loop->isDebugging || GSDebugSet(@"NSRunLoop");

#if	defined(_WIN32)
  GSRunLoopCtxt         *common = nil;
  NSMapEnumerator       hEnum;
  GSRunLoopWatcher      *watcher;
  HANDLE                handleArray[MAXIMUM_WAIT_OBJECTS];
  HANDLE                handle;
  unsigned              modeCount;
  unsigned              commonCount;
  unsigned              count;
  unsigned              i;
  unsigned              special = 0;
  unsigned              numHandles;
  unsigned              numWinMsgs;
  unsigned              waitTimeout;
  DWORD                 waitReturn;
  MSG                   msg;
#if GS_USE_LIBDISPATCH_RUNLOOP
  void                  *dispatch = NULL;
#endif

  if (debug)
    {
      NSLog(@"-pollUntil: %"PRId64"us entered for %@",
        microseconds, mode);
    }

  /*
   * Calculate the Windows wait timeout.
   */
  if (microseconds < 0)
    {
      waitTimeout = INFINITE;
    }
  else if (microseconds / 1000 >= INT_MAX)
    {
      waitTimeout = INT_MAX;
    }
  else
    {
      waitTimeout = (DWORD)(microseconds / 1000);
      if (microseconds % 1000 != 0)
        {
          waitTimeout++;
        }
    }

  /*
   * Common-mode watchers must be included when appropriate.
   */
  if (loop->commonModeMask & (UINT64_C(1) << modeIndex))
    {
      common = loop->contexts[1];
      commonCount = GSIArrayCount(common->watchers);
    }
  else
    {
      commonCount = 0;
    }

  modeCount = GSIArrayCount(watchers);

#if GS_USE_LIBDISPATCH_RUNLOOP
  if (loop->isMainThread && loop->dispatchHandle != NULL
    && (loop->commonModeMask & (UINT64_C(1) << modeIndex)))
    {
      dispatch = loop->dispatchHandle;
    }
#endif

  /*
   * The thread event is always included.
   * The dispatch handle is included when applicable.
   */
  if (loop->event != INVALID_HANDLE_VALUE)
    {
      handleArray[special++] = loop->event;
    }
#if GS_USE_LIBDISPATCH_RUNLOOP
  if (dispatch != NULL)
    {
      handleArray[special++] = dispatch;
    }
#endif

  numHandles = special;
  numWinMsgs = 0;

  /*
   * Build the Windows handle and message maps.
   */
  NSResetMapTable(handleMap);
  NSResetMapTable(winMsgMap);
  GS_MUTEX_LOCK(events->lock);
  i = modeCount + commonCount;

  while (i-- > 0)
    {
      GSIArray		table;
      unsigned		pos;
      GSRunLoopWatcher	*info;
      GSIMapTable	map;
      GSIMapKey		key;

      if (i >= modeCount)
        {
          table = common->watchers;
          pos = i - modeCount;
        }
      else
        {
          table = watchers;
          pos = i;
        }

      info = GSIArrayItemAtIndex(table, pos).obj;

      if (info->_invalidated)
        {
          GSIArrayRemoveItemAtIndex(table, pos);
          continue;
        }

      map = &events->signalled[info->type];
      key.ptr = info->data;
      if (GSIMapNodeForKey(map, key) != NULL)
        {
          immediate = YES;
        }

      switch (info->type)
        {
          case ET_TRIGGER:
            break;

          case ET_HANDLE:
            handle = (HANDLE)(size_t)info->data;
            NSMapInsert(handleMap, handle, info);
            numHandles++;
            break;

          case ET_RPORT:
            {
              id port = info->receiver;
              NSInteger portSize = FDCOUNT;
              NSInteger portCount = FDCOUNT;
              NSInteger portBuffer[FDCOUNT];
              NSInteger *portArray = portBuffer;

              [port getFds: portArray count: &portCount];

              while (portCount > portSize)
                {
                  if (portArray != portBuffer)
                    {
                      free(portArray);
                    }

                  portSize = portCount;
                  portCount = portSize;
                  portArray = malloc(sizeof(NSInteger) * portSize);

                  [port getFds: portArray count: &portCount];
                }

              while (portCount-- > 0)
                {
                  handle = (HANDLE)(size_t)portArray[portCount];

                  NSMapInsert(handleMap, handle, info);
                  numHandles++;
                }

              if (portArray != portBuffer)
                {
                  free(portArray);
                }
            }
            break;

          case ET_WINMSG:
            handle = (HANDLE)(size_t)info->data;
            NSMapInsert(winMsgMap, handle, info);
            numWinMsgs++;
            break;

          default:
            break;
        }
    }
  GS_MUTEX_UNLOCK(events->lock);

  /*
   * Tasks and notifications may require an immediate return.
   */
  if (GSPrivateCheckTasks()
    || GSPrivateNotifyMore(mode)
    || immediate)
    {
      waitTimeout = 0;
    }

  /*
   * Windows has a maximum number of handles which can be
   * waited upon simultaneously.
   */
  if (numHandles > MAXIMUM_WAIT_OBJECTS)
    {
      NSLog(@"Too many handles to wait for: %u", numHandles);
      numHandles = MAXIMUM_WAIT_OBJECTS;
    }

  count = numHandles - special;

  /*
   * Populate the handle array.
   */
  if (count > 0)
    {
      i = special;
      hEnum = NSEnumerateMapTable(handleMap);

      while (i < numHandles
          && NSNextMapEnumeratorPair(&hEnum,
            (void **)&handle, (void **)&watcher))
        {
          handleArray[i++] = handle;
        }

      NSEndMapTableEnumeration(&hEnum);
    }

  /*
   * Clear existing Windows messages before waiting.
   * MsgWaitForMultipleObjects only wakes for new messages.
   */
  if (numWinMsgs > 0)
    {
      while (PeekMessage(&msg, 0, 0, 0, PM_REMOVE))
        {
          handle = msg.hwnd;
          watcher = NSMapGet(winMsgMap, handle);

          if (watcher == nil || watcher->_invalidated)
            {
              watcher = NSMapGet(winMsgMap, 0);
            }

          if (watcher != nil && watcher->_invalidated == NO)
            {
              GS_MUTEX_LOCK(events->lock);
              GSPrivateEventSignal(events,
                ET_WINMSG, watcher->data, &msg, debug);
              GS_MUTEX_UNLOCK(events->lock);

              fired |= [self firedReady];
	      waitTimeout = 0;
            }
          else
            {
              TranslateMessage(&msg);
              DispatchMessage(&msg);
            }
        }
    }

  /*
   * Wait for Windows handles and/or messages.
   */
  if (waitTimeout != 0)
    {
      loop->isWaiting = YES;
    }

  if (numWinMsgs > 0)
    {
      waitReturn = MsgWaitForMultipleObjects(
        numHandles, handleArray, NO, waitTimeout, QS_ALLINPUT);
    }
  else
    {
      waitReturn = WaitForMultipleObjects(
        numHandles, handleArray, NO, waitTimeout);
    }

  loop->isWaiting = NO;

  /*
   * Handle wait errors.
   */
  if (WAIT_FAILED == waitReturn
    || (waitReturn >= WAIT_ABANDONED_0 
      && waitReturn < WAIT_ABANDONED_0 + numHandles))
    {
      int	i;
      BOOL	found = NO;

      if (debug)
	{
	  NSLog(@"WaitForMultipleObjects() error in "
	    @"-pollUntil:within: %@", [NSError _last]);
	}
      /*
       * Check each handle in turn until either we find one which has an
       * event signalled, or we find the one which caused the original
       * wait to fail ... so the callback routine for that handle can
       * deal with the problem.
       */
      for (i = 0; i < numHandles; i++)
	{
	  handleArray[0] = handleArray[i];
	  waitReturn = WaitForMultipleObjects(1, handleArray, NO, 0);
	  if (waitReturn != WAIT_TIMEOUT)
	    {
	      waitReturn = WAIT_OBJECT_0;
	      found = YES;
	      break;
	    }
	}
      if (found == NO)
	{
	  NSLog(@"WaitForMultipleObjects() error in "
	    @"-pollUntil:within: %@", [NSError _last]);
	  abort ();        
	}
    }

  if (numWinMsgs > 0 && waitReturn == WAIT_OBJECT_0 + numHandles)
    {
      /*
       * Process Windows messages.
       */
      while (PeekMessage(&msg, 0, 0, 0, PM_REMOVE))
        {
          handle = msg.hwnd;
          watcher = NSMapGet(winMsgMap, handle);

          if (watcher == nil || watcher->_invalidated)
            {
              watcher = NSMapGet(winMsgMap, 0);
            }

          if (watcher != nil && watcher->_invalidated == NO)
            {
              GS_MUTEX_LOCK(events->lock);
              GSPrivateEventSignal(events,
                ET_WINMSG, watcher->data, &msg, debug);
              GS_MUTEX_UNLOCK(events->lock);

              fired |= [self firedReady];
            }
          else
            {
              TranslateMessage(&msg);
              DispatchMessage(&msg);
            }
        }
    }
  else if (waitReturn >= WAIT_OBJECT_0
    && waitReturn < WAIT_OBJECT_0 + numHandles)
    {
      /*
       * Process a signalled handle.
       */
      i = waitReturn - WAIT_OBJECT_0;
      handle = handleArray[i];

      if (handle == loop->event)
        {
          NSRunLoop *rl = [NSRunLoop currentRunLoop];

          if (debug)
            {
              NSLog(@"Run loop thread awakened");
            }

          [rl _resetThreadWakeup];
          [rl _fireThreadPerformers];
        }
#if GS_USE_LIBDISPATCH_RUNLOOP
      else if (dispatch != NULL && handle == dispatch)
        {
          GSPrivateDispatchDrain(dispatch);
        }
#endif
      else
        {
          watcher = NSMapGet(handleMap, handle);

          if (watcher != nil && watcher->_invalidated == NO)
            {
              RunLoopEventType type = watcher->type;

              GS_MUTEX_LOCK(events->lock);

              GSPrivateEventSignal(events,
                type, watcher->data, handle, debug);

              GS_MUTEX_UNLOCK(events->lock);
            }
        }
    }

#else	/* _WIN32 */
#ifdef  HAVE_POLL_F
  GSRunLoopCtxt	*ctxts[2];
  GSIMapTable	map;
  int		milliseconds;
  int		poll_return;
  unsigned	contextIndex;
  unsigned	i;

  if (debug)
    {
      NSLog(@"-pollUntil: %"PRId64"us within: %@ entered.\n",
	microseconds, mode);
    }

  ctxts[0] = self;
  if (loop->commonModeMask & (UINT64_C(1) << modeIndex))
    {
      ctxts[1] = loop->contexts[1];
    }
  else
    {
      ctxts[1] = 0;
    }

  /* Watch for signals from other threads or libdispatch.
   */
  if (loop->inputFd >= 0)
    {
      setPollfd(loop->inputFd, POLLIN, &ss);
    }
#if GS_USE_LIBDISPATCH_RUNLOOP
  if (loop->isMainThread && loop->dispatchHandle != NULL
    && (loop->commonModeMask & (UINT64_C(1) << modeIndex)))
    {
      setPollfd((int)(intptr_t)loop->dispatchHandle, POLLIN, &ss);
    }
#endif

  /* Set up an empty portMap for new socket to port mapping information.
   */
  map = oldPortMap;
  oldPortMap = portMap;
  portMap = map;
  GSIMapCleanMap(portMap);	// Clean without freeing memory

  /* Grab the lock here in case we need to signal events for ET_TRIGGER
   */
  GS_MUTEX_LOCK(events->lock);
  for (contextIndex = 0; contextIndex < 2; contextIndex++)
    {
      GSRunLoopCtxt	*ctxt = ctxts[contextIndex];
      GSIArray		table;

      if (nil == ctxt)
	{
	  break;
	}

      table = ctxt->watchers;
      i = GSIArrayCount(table);
      while (i-- > 0)
	{
	  GSRunLoopWatcher	*info;

	  info = GSIArrayItemAtIndex(table, i).obj;
	  if (info->_invalidated)
	    {
	      GSIArrayRemoveItemAtIndex(table, i);
	    }
	  else
	    {
	      BOOL		signalled;
	      GSIMapTable	map;
	      GSIMapKey		key;
	      int		fd;

	      map = &events->signalled[info->type];
	      key.ptr = info->data;
	
	      /* If this event has already been signalled we can poll
	       * with no timeout and do not need to signal it again.
	       */
	      signalled = (GSIMapNodeForKey(map, key) ? YES : NO);
	      if (signalled)
		{
		  immediate = YES;
		}

	      fd = (int)key.nsi;

	      switch (info->type)
		{
		  case ET_EDESC: 
		    setPollfd(fd, POLLPRI, &ss);
		    if (debug) NSLog(@"listening for EDESC %d", fd);
		    break;

		  case ET_RDESC: 
		    setPollfd(fd, POLLIN, &ss);
		    /* Remove this descriptor from the old port map in case
		     * it used to be used for one of the sockets of a port.
		     */
		    GSIMapRemoveKey(oldPortMap, key);
		    if (debug) NSLog(@"listening for RDESC %d", fd);
		    break;

		  case ET_WDESC: 
		    setPollfd(fd, POLLOUT, &ss);
		    if (debug) NSLog(@"listening for WDESC %d", fd);
		    break;

		  case ET_TRIGGER:
		    break;

		  case ET_RPORT: 
		    addPort(info->receiver, portMap, oldPortMap, &ss, debug);
		    break;
		}
	    }
	}
    }
  GS_MUTEX_UNLOCK(events->lock);

  /* If there are socket->port mappings which used to exist but do not
   * any more, we must stop watching for those sockets being readable.
   */
  while (oldPortMap->nodeCount > 0)
    {
      GSIMapNode	node = GSIMapFirstNode(oldPortMap);
      int		fd = (int)node->key.nsi;
      void		*p = node->value.ptr;

      GSIMapRemoveKey(oldPortMap, node->key);
      clrPollfd(fd, POLLIN, &ss);
      if (debug) NSLog(@"socket %d cleared to %p.", fd, p);
    }

  /*
   * If there are notifications in the 'idle' queue, we try an
   * instantaneous select so that, if there is no input pending,
   * we can service the queue.  Similarly, if a task has completed,
   * we need to deliver its notifications.
   */
  if (GSPrivateCheckTasks())
    {
      microseconds = 0;
    }
  if (GSPrivateNotifyMore(mode) || immediate)
    {
      microseconds = 0;
    }

  if (debug)
    {
      NSMutableString	*m = [NSMutableString new];
      unsigned		i;

      for (i = 0; i < ss.count; i++)
	{
	  if (i > 0)
	    {
	      [m appendString: @","];
	    }
	  [m appendFormat: @"%d:%x",
	    ss.pollfds[i].fd, (unsigned)ss.pollfds[i].events];
	}
      NSLog(@"-pollUntil: listens for %@.", m);
      RELEASE(m);
    }

  if (microseconds > 0)
    {
      if (microseconds / 1000 >= INT_MAX)
	{
	  milliseconds = INT_MAX;
	}
      else
	{
	  /* Round up to a millisecond boundary.
	   */
	  if (0 == (microseconds % 1000))
	    {
	      milliseconds = (int)(microseconds / 1000);
	    }
	  else
	    {
	      milliseconds = (int)(microseconds / 1000 + 1);
	    }
	}
    }
  else
    {
      milliseconds = 0;
    }
  if (milliseconds > 0)
    {
      loop->isWaiting = YES;
    }
if (debug)
{
NSLog(@"poll timeout: %" PRId64, microseconds);
NSLog(@"current mode: %@", mode);
NSLog(@"tasks pending: %d", GSPrivateCheckTasks());
NSLog(@"notifications pending: %d", GSPrivateNotifyMore(mode));
}

  poll_return = poll(ss.pollfds, ss.count, milliseconds);
  loop->isWaiting = NO;
#if 0
{
  unsigned int i;
  fprintf(stderr, "ret %d %d:", poll_return, ss.count);
  for (i = 0; i < ss.count; i++)
    fprintf(stderr, " %d,%x", ss.pollfds[i].fd, ss.pollfds[i].revents);
  fprintf(stderr, "\n");
}
#endif

  if (debug) NSLog(@"poll returned %d\n", poll_return);

  if (poll_return < 0)
    {
      if (errno == EINTR)
	{
	  GSPrivateCheckTasks();
	  poll_return = 0;
	}
      else if (errno == 0)
	{
	  /* Some systems returns an errno == 0. Not sure why */
	  poll_return = 0;
	}
      else
	{
	  /* Some exceptional condition happened. */
	  /* xxx We can do something with exception_fds, instead of
	     aborting here. */
	  NSLog (@"poll() error in -acceptInputForMode:beforeDate: '%@'",
	    [NSError _last]);
	  abort ();
	}
    }

  GSPrivateNotifyASAP(mode);

  /*
   * If the poll returned no descriptors with events, we have no more to do.
   */
  if (poll_return > 0)
    {
      GS_MUTEX_LOCK(events->lock);
      for (i = 0; i < ss.count; i++)
	{
	  short	want = ss.pollfds[i].events;
	  short	found = ss.pollfds[i].revents;
	  int	fd = ss.pollfds[i].fd;
	  void	*handle = (void*)(intptr_t)fd;

	  if (found != 0)
	    {
	      /*
	       * The poll() call supports various error conditions - all
	       * errors should be handled by any available handler.
	       * The ET_EDSEC handler is the primary handler for exceptions
	       * though it is more generally used to deal with out-of-band data.
	       */
	      if ((want & POLLPRI)
	        && (found & (POLLPRI|POLLERR|POLLHUP|POLLNVAL)))
		{
		  GSPrivateEventSignal(events, ET_EDESC, handle, handle, debug);
		}
	      if ((want & POLLOUT)
		&& (found & (POLLOUT|POLLERR|POLLHUP|POLLNVAL)))
		{
		  GSPrivateEventSignal(events, ET_WDESC, handle, handle, debug);
		}
	      if ((want & POLLIN)
		&& (found & (POLLIN|POLLERR|POLLHUP|POLLNVAL)))
		{
		  if (fd == loop->inputFd)
		    {
		      NSRunLoop	*rl = [NSRunLoop currentRunLoop];

		      NSDebugMLLog(@"NSRunLoop", @"thread was woken");
		      [rl _resetThreadWakeup];	// consume event
		      [rl _fireThreadPerformers];
		    }
#if GS_USE_LIBDISPATCH_RUNLOOP
		  else if (loop->isMainThread && loop->dispatchHandle != NULL
		    && (fd == (int)(intptr_t)loop->dispatchHandle))
		    {
		      NSDebugMLLog(@"NSRunLoop", @"thread dispatch drain");
		      GSPrivateDispatchDrain(loop->dispatchHandle);
		    }
#endif
		  else
		    {
		      GSIMapNode	node;
		      GSIMapKey		key;

		      key.nsi = fd;
		      node = GSIMapNodeForKey(portMap, key);
		      if (node)
			{
			  /* A socket descriptor was mapped to be a port event
			   */
			  GSPrivateEventSignal(events,
			    ET_RPORT, node->value.ptr, handle, debug);
			}
		      else
			{
			  GSPrivateEventSignal(events,
			    ET_RDESC, handle, handle, debug);
			}
		    }
		}
	    }
	}
      GS_MUTEX_UNLOCK(events->lock);
    }
#endif
#endif	/* _WIN32 */

  /* FOR ASAP notification we notify after the poll, and the -firedReady
   * method will also notify after each signalled event fires.
   */
  GSPrivateNotifyASAP(mode);
  fired = [self firedReady];
  if (fired)
    {
      while ([self firedReady])
        {
          // Drain all immediately available events.
        }
    }

  if (debug)
    {
      NSLog(@"-pollUntil: %"PRId64"us returns %@",
        microseconds, fired ? @"YES" : @"NO");
    }

  return fired;
}

- (BOOL) runnable
{
  return YES;
}

- (const NSMapTableValueCallBacks) watcherCallbacks
{
  return WatcherMapValueCallBacks;
}

@end

@implementation GSThreadPerform

static NSArray	*cma = nil;

+ (NSArray*) commonModes
{
  return cma;
}

+ (void) initialize
{
  if (self == [GSThreadPerform class])
    {
      cma = [[NSArray alloc] initWithObjects: &NSRunLoopCommonModes count: 1];
    }
}

+ (GSThreadPerform*) newForReceiver: (id)r
			   argument: (id)a
			   selector: (SEL)s
			     inLoop: (NSRunLoop*)p
			      modes: (NSArray*)m
			       lock: (NSConditionLock*)l
{
  GSThreadPerform	*h;

  h = (GSThreadPerform*)NSAllocateObject(self, 0, NSDefaultMallocZone());
  h->receiver = RETAIN(r);
  h->argument = RETAIN(a);
  h->selector = s;
  h->modes = [p _mask: m];
  h->lock = l;

  return h;
}

- (void) dealloc
{
  DESTROY(exception);
  DESTROY(receiver);
  DESTROY(argument);
  if (lock != nil)
    {
      [lock lock];
      [lock unlockWithCondition: 1];
      lock = nil;
    }
  NSDeallocateObject(self);
  GSNOSUPERDEALLOC;
}

- (NSString*) description
{
  NSString	*s = [super description];

  return [s stringByAppendingFormat: @" [%s %s]",
    class_getName(object_getClass(receiver)), sel_getName(selector)];
}

- (void) fire
{
  if (receiver == nil)
    {
      return;	// Already fired!
    }
  NS_DURING
    {
      [receiver performSelector: selector withObject: argument];
    }
  NS_HANDLER
    {
      ASSIGN(exception, localException);
      if (nil == lock)
        {
          NSLog(@"*** NSRunLoop ignoring exception '%@' (reason '%@') "
            @"raised during perform in other thread... with receiver %p (%s) "
            @"and selector '%s'",
            [localException name], [localException reason], receiver,
            class_getName(object_getClass(receiver)),
            sel_getName(selector));
        }
    }
  NS_ENDHANDLER
  DESTROY(receiver);
  DESTROY(argument);
  if (lock != nil)
    {
      NSConditionLock	*l = lock;

      [lock lock];
      lock = nil;
      [l unlockWithCondition: 1];
    }
}

- (void) invalidate
{
  if (invalidated == NO)
    {
      invalidated = YES;
      DESTROY(receiver);
      if (lock != nil)
        {
          NSConditionLock	*l = lock;

          [lock lock];
          lock = nil;
          [l unlockWithCondition: 1];
        }
    }
}

- (BOOL) isInvalidated
{
  return invalidated;
}

- (uint64_t) modes
{
  return modes;
}
@end
