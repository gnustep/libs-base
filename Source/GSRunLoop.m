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

#if !defined(_WIN32)

/* Abstract event mask bits shared between epoll and poll setup/dispatch */
#define GS_EV_READ	0x01
#define GS_EV_WRITE	0x02
#define GS_EV_EXCEPT	0x04

#if defined(HAVE_SYS_EPOLL_H) && defined(HAVE_EPOLL_CREATE1)

static void
epollEnsureFdCapacity(GSRLInternal *loop, int fd)
{
  if (fd >= (int)loop->ss.fdLimit)
    {
      unsigned	oldLimit = loop->ss.fdLimit;
      unsigned	newLimit = (fd + 64) & ~63U;
      size_t	bytes = newLimit * sizeof(int);

      if (0 == oldLimit)
	{
	  loop->ss.registered = NSZoneMalloc(NSDefaultMallocZone(), bytes);
	  loop->ss.desired = NSZoneMalloc(NSDefaultMallocZone(), bytes);
	  loop->ss.inDirty = NSZoneMalloc(NSDefaultMallocZone(), newLimit);
	}
      else
	{
	  loop->ss.registered = NSZoneRealloc(NSDefaultMallocZone(),
	    loop->ss.registered, bytes);
	  loop->ss.desired = NSZoneRealloc(NSDefaultMallocZone(),
	    loop->ss.desired, bytes);
	  loop->ss.inDirty = NSZoneRealloc(NSDefaultMallocZone(),
	    loop->ss.inDirty, newLimit);
	}
      memset(loop->ss.registered + oldLimit, 0,
	(newLimit - oldLimit) * sizeof(int));
      memset(loop->ss.desired + oldLimit, 0,
	(newLimit - oldLimit) * sizeof(int));
      memset(loop->ss.inDirty + oldLimit, 0, newLimit - oldLimit);
      loop->ss.fdLimit = newLimit;
    }
}

static void
epollTrackDirtyFd(GSRLInternal *loop, int fd)
{
  if (0 == loop->ss.inDirty[fd])
    {
      if (loop->ss.dirtyCount >= loop->ss.dirtyCap)
	{
	  loop->ss.dirtyCap += 64;
	  if (NULL == loop->ss.dirtyFds)
	    {
	      loop->ss.dirtyFds = NSZoneMalloc(NSDefaultMallocZone(),
		loop->ss.dirtyCap * sizeof(int));
	    }
	  else
	    {
	      loop->ss.dirtyFds = NSZoneRealloc(NSDefaultMallocZone(),
		loop->ss.dirtyFds, loop->ss.dirtyCap * sizeof(int));
	    }
	}
      loop->ss.inDirty[fd] = 1;
      loop->ss.dirtyFds[loop->ss.dirtyCount++] = fd;
    }
}

static void
backendSetFd(GSRLInternal *loop, int fd, int evMask)
{
  if (fd < 0 || evMask <= 0)
    {
      return;
    }
  epollEnsureFdCapacity(loop, fd);
  epollTrackDirtyFd(loop, fd);
  loop->ss.desired[fd] |= evMask;
}

static void
backendClrFd(GSRLInternal *loop, int fd, int evMask)
{
  if (fd < 0 || evMask <= 0 || fd >= (int)loop->ss.fdLimit)
    {
      return;
    }
  loop->ss.desired[fd] &= ~evMask;
}

static void
backendInvalidateFd(GSRLInternal *loop, int fd)
{
  if (fd >= 0 && fd < (int)loop->ss.fdLimit)
    {
      /* Force epollSync() to re-verify this fd with the kernel. */
      loop->ss.registered[fd] = -1;
      epollTrackDirtyFd(loop, fd);
    }
}

static void
backendResetCycle(GSRLInternal *loop)
{
  unsigned	i;

  /* Clear desired masks for all previously registered fds so inactive
   * modes are automatically removed during epollSync().
   */
  for (i = 0; i < loop->ss.dirtyCount; i++)
    {
      int	fd = loop->ss.dirtyFds[i];
      loop->ss.desired[fd] = 0;
    }
  loop->ss.epermCount = 0;
}

static uint32_t
toEpollEvents(int mask)
{
  uint32_t	ev = 0;

  if (mask & GS_EV_READ)	ev |= EPOLLIN;
  if (mask & GS_EV_WRITE)	ev |= EPOLLOUT;
  if (mask & GS_EV_EXCEPT)	ev |= EPOLLPRI;
  return ev;
}

static void
epollSync(GSRLInternal *loop)
{
  unsigned	i = 0;

  while (i < loop->ss.dirtyCount)
    {
      int	fd = loop->ss.dirtyFds[i];
      int	want = loop->ss.desired[fd];
      int	have = loop->ss.registered[fd];

      if (want != have)
	{
	  struct epoll_event	ee;

	  memset(&ee, 0, sizeof(ee));
	  ee.data.fd = fd;
	  ee.events = toEpollEvents(want);

	  if (0 == want)
	    {
	      if (epoll_ctl(loop->ss.epfd, EPOLL_CTL_DEL, fd, NULL) < 0
		&& errno != EBADF && errno != ENOENT)
		{
		  NSLog(@"epoll_ctl(DEL, %d) failed: %@", fd, [NSError _last]);
		}
	    }
	  else if (have <= 0)
	    {
	      if (have < 0)
		{
		  epoll_ctl(loop->ss.epfd, EPOLL_CTL_DEL, fd, NULL);
		}
	      if (epoll_ctl(loop->ss.epfd, EPOLL_CTL_ADD, fd, &ee) < 0)
		{
		  if (EPERM == errno)
		    {
		      /* Regular files / /dev/null cannot be added to epoll;
		       * record them so they are signalled immediately as ready.
		       */
		      loop->ss.epermFds[loop->ss.epermCount++] = fd;
		    }
		  else if (EEXIST == errno)
		    {
		      /* Already in epfd from an earlier registration; update mask. */
		      epoll_ctl(loop->ss.epfd, EPOLL_CTL_MOD, fd, &ee);
		      goto done_sync;
		    }
		  else
		    {
		      NSLog(@"epoll_ctl(ADD, %d) failed: %@", fd, [NSError _last]);
		    }
		  want = 0;
		}
	    }
	  else
	    {
	      if (epoll_ctl(loop->ss.epfd, EPOLL_CTL_MOD, fd, &ee) < 0)
		{
		  if (ENOENT == errno)
		    {
		      epoll_ctl(loop->ss.epfd, EPOLL_CTL_ADD, fd, &ee);
		    }
		  else
		    {
		      NSLog(@"epoll_ctl(MOD, %d) failed: %@", fd, [NSError _last]);
		    }
		}
	    }
done_sync:
	  loop->ss.registered[fd] = want;
	}

      if (0 == want)
	{
	  loop->ss.inDirty[fd] = 0;
	  loop->ss.dirtyFds[i] = loop->ss.dirtyFds[--loop->ss.dirtyCount];
	}
      else
	{
	  i++;
	}
    }
}

static int
epollPoll(GSRLInternal *loop, int milliseconds, BOOL debug)
{
  int	ret;

  if (loop->ss.dirtyCount > loop->ss.eventsCap)
    {
      loop->ss.eventsCap = (loop->ss.dirtyCount + 63) & ~63U;
      loop->ss.events = NSZoneRealloc(NSDefaultMallocZone(),
	loop->ss.events, loop->ss.eventsCap * sizeof(struct epoll_event));
      loop->ss.epermFds = NSZoneRealloc(NSDefaultMallocZone(),
	loop->ss.epermFds, loop->ss.eventsCap * sizeof(int));
    }

  epollSync(loop);
  if (0 == loop->ss.eventsCap)
    {
      loop->ss.eventsCap = 64;
      loop->ss.events = NSZoneMalloc(NSDefaultMallocZone(),
	loop->ss.eventsCap * sizeof(struct epoll_event));
      loop->ss.epermFds = NSZoneMalloc(NSDefaultMallocZone(),
	loop->ss.eventsCap * sizeof(int));
    }

  if (loop->ss.epermCount > 0)
    {
      /* Non-epollable descriptors (e.g. regular files) are always ready;
       * poll with zero timeout to collect any epoll events too.
       */
      milliseconds = 0;
    }

  ret = epoll_wait(loop->ss.epfd, loop->ss.events,
    (int)loop->ss.eventsCap, milliseconds);
  if (debug)
    {
      NSLog(@"epoll_wait returned %d", ret);
    }
  if (ret >= 0 && loop->ss.epermCount > 0)
    {
      ret += (int)loop->ss.epermCount;
    }
  return ret;
}

#elif defined(HAVE_POLL_F)

static void
backendClrFd(GSRLInternal *loop, int fd, int evMask)
{
  int		index;
  struct pollfd *pollfds = loop->ss.pollfds;
  int		event = 0;

  if (evMask & GS_EV_READ)	event |= POLLIN;
  if (evMask & GS_EV_WRITE)	event |= POLLOUT;
  if (evMask & GS_EV_EXCEPT)	event |= POLLPRI;

  if (fd < 0 || event <= 0 || fd >= (int)loop->ss.limit)
    {
      return;
    }
  index = loop->ss.index[fd];
  if (index < 0)
    {
      return;
    }
  pollfds[index].events &= ~event;
  if (0 == pollfds[index].events)
    {
      loop->ss.index[fd] = -1;
      loop->ss.count--;
      while (index < (int)loop->ss.count)
	{
	  pollfds[index] = pollfds[index + 1];
	  loop->ss.index[pollfds[index].fd]--;
	  index++;
	}
    }
}

static void
backendSetFd(GSRLInternal *loop, int fd, int evMask)
{
  int		index;
  struct pollfd *pollfds = loop->ss.pollfds;
  int		event = 0;

  if (evMask & GS_EV_READ)	event |= POLLIN;
  if (evMask & GS_EV_WRITE)	event |= POLLOUT;
  if (evMask & GS_EV_EXCEPT)	event |= POLLPRI;

  if (fd < 0 || event <= 0)
    {
      return;
    }
  if (fd >= (int)loop->ss.limit)
    {
      int oldfd_limit = loop->ss.limit;

      loop->ss.limit = fd + 1;
      if (0 == loop->ss.index)
	{
	  loop->ss.index = NSZoneMalloc(NSDefaultMallocZone(),
	    loop->ss.limit * sizeof(*(loop->ss.index)));
	}
      else
	{
	  loop->ss.index = NSZoneRealloc(NSDefaultMallocZone(),
	    loop->ss.index, loop->ss.limit * sizeof(*(loop->ss.index)));
	}
      do
	{
	  loop->ss.index[oldfd_limit++] = -1;
	}
      while (oldfd_limit < (int)loop->ss.limit);
    }
  index = loop->ss.index[fd];
  if (index < 0)
    {
      if (loop->ss.count >= loop->ss.capacity)
	{
	  loop->ss.capacity += 8;
	  pollfds = NSZoneRealloc(NSDefaultMallocZone(),
	    pollfds, loop->ss.capacity * sizeof(*pollfds));
	  loop->ss.pollfds = pollfds;
	}
      index = loop->ss.count++;
      loop->ss.index[fd] = index;
      pollfds[index].fd = fd;
      pollfds[index].events = 0;
      pollfds[index].revents = 0;
    }
  pollfds[index].events |= event;
}

static void
backendInvalidateFd(GSRLInternal *loop, int fd)
{
}

static void
backendResetCycle(GSRLInternal *loop)
{
  unsigned	i;

  for (i = 0; i < loop->ss.count; i++)
    {
      loop->ss.index[loop->ss.pollfds[i].fd] = -1;
    }
  loop->ss.count = 0;
}

static int
pollPoll(GSRLInternal *loop, int milliseconds, BOOL debug)
{
  int	ret = poll(loop->ss.pollfds, loop->ss.count, milliseconds);

  if (debug)
    {
      NSLog(@"poll returned %d", ret);
    }
  return ret;
}

#endif /* HAVE_SYS_EPOLL_H / HAVE_POLL_F */

/* Shared Unix watcher/port setup and event-signalling helpers */
static void
addPort(GSRLInternal *loop, NSPort *port, BOOL debug)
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
      port_fd_array = malloc(sizeof(NSInteger) * port_fd_size);
      [(NSSocketPort*)port getFds: port_fd_array count: &port_fd_count];
    }
  if (debug)
    {
      NSLog(@"listening to %"PRIdPTR" port handles", port_fd_count);
    }
  value.ptr = port;
  while (port_fd_count--)
    {
      int	fd = (int)port_fd_array[port_fd_count];
      GSIMapKey	key;

      key.nsi = fd;
      GSIMapAddPairNoRetain(loop->portMap, key, value);
      GSIMapRemoveKey(loop->oldPortMap, key);
      if (debug) NSLog(@"socket %d maps to %@.", fd, port);
      backendSetFd(loop, fd, GS_EV_READ);
    }
  if (port_fd_array != port_fd_buffer) free(port_fd_array);
}

static BOOL
unixSetupWatchers(GSRLInternal *loop, unsigned modeIndex, uint64_t bits, BOOL debug)
{
  GSRLEvents	*events = loop->events;
  GSIArray	table = loop->watchers;
  GSIMapTable	map;
  unsigned	i;
  BOOL		immediate = NO;

  backendResetCycle(loop);

  if (loop->inputFd >= 0)
    {
      backendSetFd(loop, loop->inputFd, GS_EV_READ);
    }
#if GS_USE_LIBDISPATCH_RUNLOOP
  if (loop->isMainThread && loop->dispatchHandle != NULL
    && (loop->commonModeMask & (UINT64_C(1) << modeIndex)))
    {
      backendSetFd(loop, (int)(intptr_t)loop->dispatchHandle, GS_EV_READ);
    }
#endif

  map = loop->oldPortMap;
  loop->oldPortMap = loop->portMap;
  loop->portMap = map;
  GSIMapCleanMap(loop->portMap);

  GS_MUTEX_LOCK(events->lock);
  i = GSIArrayCount(table);
  while (i-- > 0)
    {
      GSRunLoopWatcher	*info = GSIArrayItemAtIndex(table, i).obj;

      if (info->_invalidated || 0 == info->modeMask)
	{
	  GSIArrayRemoveItemAtIndex(table, i);
	}
      else if ((info->modeMask & bits) != 0)
	{
	  GSIMapTable	sigMap = &events->signalled[info->type];
	  GSIMapKey	key;
	  int		fd;

	  key.ptr = info->data;
	  if (GSIMapNodeForKey(sigMap, key) != NULL)
	    {
	      immediate = YES;
	    }

	  fd = (int)key.nsi;
	  switch (info->type)
	    {
	      case ET_EDESC:
		backendSetFd(loop, fd, GS_EV_EXCEPT);
		if (debug) NSLog(@"listening for EDESC %d", fd);
		break;

	      case ET_RDESC:
		backendSetFd(loop, fd, GS_EV_READ);
		GSIMapRemoveKey(loop->oldPortMap, key);
		if (debug) NSLog(@"listening for RDESC %d", fd);
		break;

	      case ET_WDESC:
		backendSetFd(loop, fd, GS_EV_WRITE);
		if (debug) NSLog(@"listening for WDESC %d", fd);
		break;

	      case ET_TRIGGER:
		break;

	      case ET_RPORT:
		addPort(loop, info->receiver, debug);
		break;
	    }
	}
    }
  GS_MUTEX_UNLOCK(events->lock);

  while (loop->oldPortMap->nodeCount > 0)
    {
      GSIMapNode	node = GSIMapFirstNode(loop->oldPortMap);
      int		fd = (int)node->key.nsi;
      void		*p = node->value.ptr;

      GSIMapRemoveKey(loop->oldPortMap, node->key);
      backendClrFd(loop, fd, GS_EV_READ);
      if (debug) NSLog(@"socket %d cleared to %p.", fd, p);
    }

  return immediate;
}

static void
unixSignalReadyFd(GSRLInternal *loop, int fd, int readyMask, BOOL debug)
{
  GSRLEvents	*events = loop->events;
  void		*handle = (void*)(intptr_t)fd;

  if (readyMask & GS_EV_EXCEPT)
    {
      GSPrivateEventSignal(events, ET_EDESC, handle, handle, debug);
    }
  if (readyMask & GS_EV_WRITE)
    {
      GSPrivateEventSignal(events, ET_WDESC, handle, handle, debug);
    }
  if (readyMask & GS_EV_READ)
    {
      if (fd == loop->inputFd)
	{
	  NSRunLoop	*rl = [NSRunLoop currentRunLoop];

	  if (debug) NSLog(@"thread was woken");
	  [rl _resetThreadWakeup];
	  [rl _fireThreadPerformers];
	}
#if GS_USE_LIBDISPATCH_RUNLOOP
      else if (loop->isMainThread && loop->dispatchHandle != NULL
	&& (fd == (int)(intptr_t)loop->dispatchHandle))
	{
	  if (debug) NSLog(@"thread dispatch drain");
	  GSPrivateDispatchDrain(loop->dispatchHandle);
	}
#endif
      else
	{
	  GSIMapNode	node;
	  GSIMapKey	key;

	  key.nsi = fd;
	  node = GSIMapNodeForKey(loop->portMap, key);
	  if (node)
	    {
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

#if defined(HAVE_SYS_EPOLL_H) && defined(HAVE_EPOLL_CREATE1)
static void
epollDispatchReady(GSRLInternal *loop, int readyCount, BOOL debug)
{
  GSRLEvents	*events = loop->events;
  int		i;
  int		epollCount = readyCount - (int)loop->ss.epermCount;

  GS_MUTEX_LOCK(events->lock);
  for (i = 0; i < (int)loop->ss.epermCount; i++)
    {
      int	fd = loop->ss.epermFds[i];
      int	readyMask = (fd >= 0 && fd < (int)loop->ss.fdLimit)
			  ? loop->ss.desired[fd] : 0;
      if (readyMask != 0)
	{
	  unixSignalReadyFd(loop, fd, readyMask, debug);
	}
    }
  for (i = 0; i < epollCount; i++)
    {
      int	fd = loop->ss.events[i].data.fd;
      uint32_t	ev = loop->ss.events[i].events;
      int	want = (fd >= 0 && fd < (int)loop->ss.fdLimit)
		  ? loop->ss.registered[fd] : 0;
      int	readyMask = 0;

      if ((want & GS_EV_EXCEPT) && (ev & (EPOLLPRI | EPOLLERR | EPOLLHUP)))
	{
	  readyMask |= GS_EV_EXCEPT;
	}
      if ((want & GS_EV_WRITE) && (ev & (EPOLLOUT | EPOLLERR | EPOLLHUP)))
	{
	  readyMask |= GS_EV_WRITE;
	}
      if ((want & GS_EV_READ) && (ev & (EPOLLIN | EPOLLERR | EPOLLHUP)))
	{
	  readyMask |= GS_EV_READ;
	}
      if (readyMask != 0)
	{
	  unixSignalReadyFd(loop, fd, readyMask, debug);
	}
    }
  GS_MUTEX_UNLOCK(events->lock);
}
#elif defined(HAVE_POLL_F)
static void
pollDispatchReady(GSRLInternal *loop, BOOL debug)
{
  GSRLEvents	*events = loop->events;
  unsigned	i;

  GS_MUTEX_LOCK(events->lock);
  for (i = 0; i < loop->ss.count; i++)
    {
      short	want = loop->ss.pollfds[i].events;
      short	found = loop->ss.pollfds[i].revents;
      int	fd = loop->ss.pollfds[i].fd;
      int	readyMask = 0;

      if (found != 0)
	{
	  if ((want & POLLPRI)
	    && (found & (POLLPRI | POLLERR | POLLHUP | POLLNVAL)))
	    {
	      readyMask |= GS_EV_EXCEPT;
	    }
	  if ((want & POLLOUT)
	    && (found & (POLLOUT | POLLERR | POLLHUP | POLLNVAL)))
	    {
	      readyMask |= GS_EV_WRITE;
	    }
	  if ((want & POLLIN)
	    && (found & (POLLIN | POLLERR | POLLHUP | POLLNVAL)))
	    {
	      readyMask |= GS_EV_READ;
	    }
	  if (readyMask != 0)
	    {
	      unixSignalReadyFd(loop, fd, readyMask, debug);
	    }
	}
    }
  GS_MUTEX_UNLOCK(events->lock);
}
#endif

#endif /* !_WIN32 */


@implementation	GSRunLoopCtxtBase
- (void) dealloc
{
  RELEASE(mode);
  DEALLOC
}
- (id) initWithMode: (NSString*)theMode for: (GSRLInternal*)l
{
  if (nil != (self = [super init]))
    {
      mode = [theMode copy];
      loop = l;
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

- (void) resetWatcher: (void*)data type: (RunLoopEventType)type
{
#if !defined(_WIN32)
  int	fd = (int)(intptr_t)data;

  switch (type)
    {
      case ET_EDESC:
      case ET_RDESC:
      case ET_WDESC:
	backendInvalidateFd(loop, fd);
	break;
      default:
	break;
    }
#endif
}

- (void) clearWatcher: (void*)data type: (RunLoopEventType)type
{
#if	defined(_WIN32)
  HANDLE handle;

  switch (type)
    {
      case ET_HANDLE:
        handle = (HANDLE)(size_t)data;
        NSMapRemove(loop->handleMap, (void*)handle);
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

          enumerator = NSEnumerateMapTable(loop->handleMap);

          while (NSNextMapEnumeratorPair(&enumerator,
	    &key, (void**)&watcher))
            {
              if (watcher->type == ET_RPORT
                && watcher->data == data)
                {
                  NSMapRemove(loop->handleMap, key);
                }
            }
          NSEndMapTableEnumeration(&enumerator);
        }
        break;

      case ET_WINMSG:
        handle = (HANDLE)(size_t)data;
        NSMapRemove(loop->winMsgMap, (void*)handle);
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
	backendClrFd(loop, fd, GS_EV_EXCEPT);
	break;

      case ET_RDESC: 
	backendClrFd(loop, fd, GS_EV_READ);
	break;

      case ET_WDESC: 
	backendClrFd(loop, fd, GS_EV_WRITE);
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
  DEALLOC
}

- (BOOL) firedReady
{
  GSRLEvents	*events = loop->events;
  GSIArray	table = loop->watchers;
  uint64_t	bits = (UINT64_C(1) << modeIndex);
  NSUInteger	count;
  NSUInteger	index;
  BOOL		debug = loop->isDebugging || GSDebugSet(@"NSRunLoop");

  if (loop->commonModeMask & bits)
    {
      bits |= (UINT64_C(1) << CommonModesIndex);
    }

  GS_MUTEX_LOCK(events->lock);
  count = GSIArrayCount(table);
  if (debug)
    {
      NSLog(@"Checking %u watchers in %@", (unsigned)count, mode);
    }

  for (index = 0; index < count; index++)
    {
      GSRunLoopWatcher	*watcher = GSIArrayItemAtIndex(table, index).obj;
      GSIMapTable	map;
      GSIMapKey		key;
      GSIMapBucket  	bucket;
      GSIMapNode	node;

      if (watcher->_invalidated || 0 == watcher->modeMask)
	{
	  while (watcher->_invalidated || 0 == watcher->modeMask)
	    {
	      if (debug)
		{
		  NSLog(@"Remove invalidated watchers in %@", mode);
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

      if ((watcher->modeMask & bits) == 0)
	{
	  continue;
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
		mode, watcher->receiver);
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
  GS_MUTEX_UNLOCK(events->lock);

  return NO;
}

- (id) initWithMode: (NSString*)theMode for: (GSRLInternal*)l
{
  if (nil != (self = [super initWithMode: theMode for: l]))
    {
    }
  return self;
}

- (BOOL) pollUntil: (int64_t)microseconds
{
  uint64_t              bits = (UINT64_C(1) << modeIndex);
  BOOL                  immediate = NO;
  BOOL			fired = NO;
  BOOL			debug = loop->isDebugging || GSDebugSet(@"NSRunLoop");

  if (loop->commonModeMask & bits)
    {
      bits |= (UINT64_C(1) << CommonModesIndex);
    }
{
#if	defined(_WIN32)
  GSRLEvents            *events = loop->events;
  GSIArray              table = loop->watchers;
  NSMapEnumerator       hEnum;
  GSRunLoopWatcher      *watcher;
  HANDLE                handleArray[MAXIMUM_WAIT_OBJECTS];
  HANDLE                handle;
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
  NSResetMapTable(loop->handleMap);
  NSResetMapTable(loop->winMsgMap);
  GS_MUTEX_LOCK(events->lock);
  i = GSIArrayCount(table);

  while (i-- > 0)
    {
      GSRunLoopWatcher	*info;
      GSIMapTable	map;
      GSIMapKey		key;

      info = GSIArrayItemAtIndex(table, i).obj;

      if (info->_invalidated || 0 == info->modeMask)
        {
          GSIArrayRemoveItemAtIndex(table, i);
          continue;
        }
      if ((info->modeMask & bits) == 0)
        {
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
            NSMapInsert(loop->handleMap, handle, info);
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

                  NSMapInsert(loop->handleMap, handle, info);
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
            NSMapInsert(loop->winMsgMap, handle, info);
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
      hEnum = NSEnumerateMapTable(loop->handleMap);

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
          watcher = NSMapGet(loop->winMsgMap, handle);

          if (watcher == nil || watcher->_invalidated)
            {
              watcher = NSMapGet(loop->winMsgMap, 0);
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
          watcher = NSMapGet(loop->winMsgMap, handle);

          if (watcher == nil || watcher->_invalidated)
            {
              watcher = NSMapGet(loop->winMsgMap, 0);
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
          watcher = NSMapGet(loop->handleMap, handle);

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
#if (defined(HAVE_SYS_EPOLL_H) && defined(HAVE_EPOLL_CREATE1)) || defined(HAVE_POLL_F)
  int		milliseconds;
  int		poll_return;

  if (debug)
    {
      NSLog(@"-pollUntil: %"PRId64"us within: %@ entered.\n",
	microseconds, mode);
    }

  if (unixSetupWatchers(loop, modeIndex, bits, debug))
    {
      immediate = YES;
    }

  if (GSPrivateCheckTasks() || GSPrivateNotifyMore(mode) || immediate)
    {
      microseconds = 0;
    }

  if (microseconds > 0)
    {
      if (microseconds / 1000 >= INT_MAX)
	{
	  milliseconds = INT_MAX;
	}
      else
	{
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

#if defined(HAVE_SYS_EPOLL_H) && defined(HAVE_EPOLL_CREATE1)
  poll_return = epollPoll(loop, milliseconds, debug);
#else
  poll_return = pollPoll(loop, milliseconds, debug);
#endif
  loop->isWaiting = NO;

  if (poll_return < 0)
    {
      if (errno == EINTR)
	{
	  GSPrivateCheckTasks();
	  poll_return = 0;
	}
      else if (errno == 0)
	{
	  poll_return = 0;
	}
      else
	{
	  NSLog (@"poll() error in -acceptInputForMode:beforeDate: '%@'",
	    [NSError _last]);
	  abort ();
	}
    }

  GSPrivateNotifyASAP(mode);

  if (poll_return > 0)
    {
#if defined(HAVE_SYS_EPOLL_H) && defined(HAVE_EPOLL_CREATE1)
      epollDispatchReady(loop, poll_return, debug);
#else
      pollDispatchReady(loop, debug);
#endif
    }
#endif
#endif	/* _WIN32 */
}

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
