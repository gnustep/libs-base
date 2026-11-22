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
#import "GSRunLoopCtxt.h"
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
static void
GSRLSignal(GSRLEvents *events, RunLoopEventType type, void *handle, void *extra)
{
  GSIMapTable	map = &events->signalled[type];
  GSIMapKey	key;
  GSIMapBucket	bucket;
  GSIMapNode	node;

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
	  GSIArrayAddItem(a, item);
	}
      else
	{
	  unsigned	index;

	  /* Insert item into the sorted array only if not already present.
	   */
	  index = GSIArrayInsertionPosition(a, item, handleSorter);
	  if (0 == index || GSIArrayItemAtIndex(a, index - 1).ptr != item.ptr)
	    {
	      GSIArrayInsertItem(a, item, index);
	    }
	}
    }
  else
    {
      node->value.ptr = extra;
    }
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
      poll->count--;
      if (poll->count > index)
	{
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
  RELEASE(timerHeap);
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
      timerHeap = [[GSMinHeap allocWithZone: z]
	initWithCapacity: 100 andComparator: NULL];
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
  int	fd = (int)(intptr_t)data;

  switch (type)
    {
      case ET_EDESC: 
	clrPollfd(fd, POLLPRI, &pi);
	break;

      case ET_RDESC: 
	clrPollfd(fd, POLLIN, &pi);
	break;

      case ET_WDESC: 
	clrPollfd(fd, POLLOUT, &pi);
	break;

      case ET_TRIGGER:
	break;

      case ET_RPORT: 
	break;
    }
}

- (void) dealloc
{
  GSIArrayEmpty(performers);
  NSZoneFree(performers->zone, (void*)performers);
  GSIMapEmptyMap(portMap);
  NSZoneFree(portMap->zone, (void*)portMap);
  GSIMapEmptyMap(oldPortMap);
  NSZoneFree(oldPortMap->zone, (void*)oldPortMap);
  DEALLOC
}

- (BOOL) firedReady
{
  GSRLEvents	*events = loop->events;
  GSIArray	table = watchers;
  NSUInteger	contextCount;

  GS_MUTEX_LOCK(events->lock);
  for (contextCount = 0; contextCount < 2; contextCount++)
    {
      GSRunLoopWatcher	*watcher;
      GSIMapTable	map;
      GSIMapKey		key;
      GSIMapBucket  	bucket;
      GSIMapNode	node;
      NSUInteger	count;
      NSUInteger	index;

      if (contextCount > 0)
	{
	  if (loop->commonModeMask & (UINT64_C(1) << modeIndex))
	    {
	      table = (loop->contexts[1])->watchers;
	    }
	  else
	    {
	      break;	// This is not one of the common modes.
	    }
	}

      count = GSIArrayCount(table);
      for (index = 0; index < count; index++)
	{
	  watcher = GSIArrayItemAtIndex(table, index).obj;
	  if (watcher->_invalidated)
	    {
	      while (watcher->_invalidated)
		{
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

	      if (ET_RPORT == watcher->type)
		{
		  GSIArray	a = (GSIArray)node->value.ptr;

		  /* A port can be signalled from multiple sockets, and we
		   * track them in an array.
		   * When firing, we take one and remove it.
		   */
		  signalledValue = GSIArrayItemAtIndex(a, 0).ptr;
		  GSIArrayRemoveItemAtIndex(a, 0);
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

      performers = NSZoneMalloc(z, sizeof(GSIArray_t));
      GSIArrayInitWithZoneAndCapacity(performers, z, 8);
      portMap = NSZoneMalloc(z, sizeof(GSIMapTable_t));
      GSIMapInitWithZoneAndCapacity(portMap, z, 8);
      oldPortMap = NSZoneMalloc(z, sizeof(GSIMapTable_t));
      GSIMapInitWithZoneAndCapacity(oldPortMap, z, 8);
    }
  return self;
}

static void
addPort(NSPort *port, GSIMapTable map, GSIMapTable old,
  struct pollInfo *poll, BOOL debug)
{
  NSInteger	port_fd_size = FDCOUNT;
  NSInteger	port_fd_count = FDCOUNT;
  NSInteger	port_fd_buffer[FDCOUNT];
  NSInteger	*port_fd_array = port_fd_buffer;
  GSIMapVal	value;

  [port getFds: port_fd_array count: &port_fd_count];
  while (port_fd_count > port_fd_size)
    {
      if (port_fd_array != port_fd_buffer) free(port_fd_array);
      port_fd_size = port_fd_count;
      port_fd_count = port_fd_size;
      port_fd_array = malloc(sizeof(NSInteger)*port_fd_size);
      [port getFds: port_fd_array count: &port_fd_count];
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
      setPollfd(fd, POLLIN, poll);
    }
  if (port_fd_array != port_fd_buffer) free(port_fd_array);
}

- (BOOL) pollUntil: (int64_t)microseconds
{
#ifdef  HAVE_POLL_F
  GSRunLoopThreadInfo   *threadInfo = loop->threadInfo;
  GSRLEvents	*events = loop->events;
  GSRunLoopCtxt	*ctxts[2];
  GSIMapTable	map;
  int		milliseconds;
  int		poll_return;
  unsigned	contextIndex;
  unsigned	i;
  BOOL		immediate = NO;
  BOOL		fired;
  BOOL		debug = GSDebugSet(@"NSRunLoop");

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
  setPollfd(threadInfo->inputFd, POLLIN, &pi);
#if GS_USE_LIBDISPATCH_RUNLOOP
  if (loop->isMainThread && loop->dispatchHandle != NULL
    && (loop->commonModeMask & (UINT64_C(1) << modeIndex)))
    {
      setPollfd((int)(intptr_t)loop->dispatchHandle, POLLIN, &pi);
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
	  BOOL			trigger;
	  GSIMapKey		key;
	  int			fd;

	  info = GSIArrayItemAtIndex(table, i).obj;
	  if (info->_invalidated)
	    {
	      GSIArrayRemoveItemAtIndex(table, i);
	    }
	  else
	    {
	      switch (info->type)
		{
		  case ET_EDESC: 
		    fd = (int)(intptr_t)info->data;
		    setPollfd(fd, POLLPRI, &pi);
		    if (debug) NSLog(@"listening for EDESC %d", fd);
		    break;

		  case ET_RDESC: 
		    fd = (int)(intptr_t)info->data;
		    setPollfd(fd, POLLIN, &pi);
		    /* Remove this descriptor from the old port map in case
		     * it used to be used for one of the sockets of a port.
		     */
		    GSIMapRemoveKey(oldPortMap, key);
		    if (debug) NSLog(@"listening for RDESC %d", fd);
		    break;

		  case ET_WDESC: 
		    fd = (int)(intptr_t)info->data;
		    setPollfd(fd, POLLOUT, &pi);
		    if (debug) NSLog(@"listening for WDESC %d", fd);
		    break;

		  case ET_TRIGGER:
		    if ([info runLoopShouldBlock: &trigger] == NO)
		      {
			immediate = YES;
		      }
		    if (trigger)
		      {
			GSRLSignal(events, info->type, info->data, NULL);
		      }
		    break;

		  case ET_RPORT: 
		    addPort(info->receiver, portMap, oldPortMap, &pi, debug);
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
      int		fd = (int)node->value.nsi;

      GSIMapRemoveKey(oldPortMap, node->key);
      clrPollfd(fd, POLLIN, &pi);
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
  if (GSPrivateNotifyMore(mode))
    {
      microseconds = 0;
    }
  if (immediate)
    {
      microseconds = 0;
    }

#if 0
{
  unsigned int i;
  fprintf(stderr, "poll %"PRId64" %d:", microseconds, pi.count);
  for (i = 0; i < pi.count; i++)
    fprintf(stderr, " %d,%x", pi.pollfds[i].fd, pi.pollfds[i].events);
  fprintf(stderr, "\n");
}
#endif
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
  poll_return = poll(pi.pollfds, pi.count, milliseconds);
  loop->isWaiting = NO;
#if 0
{
  unsigned int i;
  fprintf(stderr, "ret %d %d:", poll_return, pi.count);
  for (i = 0; i < pi.count; i++)
    fprintf(stderr, " %d,%x", pi.pollfds[i].fd, pi.pollfds[i].revents);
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
      for (i = 0; i < pi.count; i++)
	{
	  short	want = pi.pollfds[i].events;
	  short	found = pi.pollfds[i].revents;
	  int	fd = pi.pollfds[i].fd;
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
		  GSRLSignal(events, ET_EDESC, handle, handle);
		}
	      if ((want & POLLOUT)
		&& (found & (POLLOUT|POLLERR|POLLHUP|POLLNVAL)))
		{
		  GSRLSignal(events, ET_WDESC, handle, handle);
		}
	      if ((want & POLLIN)
		&& (found & (POLLIN|POLLERR|POLLHUP|POLLNVAL)))
		{
		  if (fd == threadInfo->inputFd)
		    {
		      NSDebugMLLog(@"NSRunLoop", @"thread was woken");
		      [threadInfo reset];	// consume event
		      [threadInfo fire];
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
			  GSRLSignal(events, ET_RPORT, node->value.ptr, handle);
			}
		      else
			{
			  GSRLSignal(events, ET_RDESC, handle, handle);
			}
		    }
		}
	    }
	}
      GS_MUTEX_UNLOCK(events->lock);
    }
  fired = [self firedReady];
  if (fired)
    {
      if (debug)
	{
	  NSLog(@"-pollUntil: %"PRId64"us within: %@ returns YES.\n",
	    microseconds, mode);
	}
      return YES;
    }
  else
    {
      if (debug)
	{
	  NSLog(@"-pollUntil: %"PRId64"us within: %@ returns NO.\n",
	    microseconds, mode);
	}
      return NO;
    }

#endif
  return NO;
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
