/** Implementation of host class
   Copyright (C) 1996, 1997,1999 Free Software Foundation, Inc.

   Written by: Luke Howard <lukeh@xedoc.com.au>
   Date: 1996
   Rewrite by: Richard Frith-Macdonald <richard@brainstorm.co.uk>
   Date: 1999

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

   <title>NSHost class reference</title>
   $Date$ $Revision$
  */

/* WARNING - README!
 * 
 * The unix code here is messy!
 *
 * The original code using gethostbyname() has problems because the
 * underlying system library function is not thread-safe.  This is
 * mitigated by using locks so that all NSHost usage of the function
 * is thread-safe, but that does not ensure safety if a thread uses
 * gethostbyname() via some other route, and we have no realistic
 * way of knowing what third party libraries do.
 * For that reason, the original code is only used as a last resort
 * where more recent system PIs are not available.
 *
 * The approved modern API (thread-safe) on unix is getaddrinfo(),
 * but that API provides no way to get all the names of a host
 * (only the address corresponding to a name, or the canonical
 * name corresponding to an address), so it can’t, on its own be
 * used to generate NSHost objects that provide all the names of
 * a host.
 *
 * The glibc extension gethostbyname_r() is thread-safe, but doesn’t
 * properly support IPV6.
 *
 * So, the new code prefers gethostbyname_r() if it is available,
 * but uses getaddrinfo() to look up IPV6 addresses.
 *
 * If gethostbyname_r() is not available, it uses getaddrinfo() and
 * supplements that by using:
 * a. res_query() to try to get host aliases from DNS
 * b. reading /etc/hosts directly to get local host aliases
 * This may give different results from other software depending on
 * how the system is configured to give precedence to /etc/hosts and
 * to DNS, but should generally be doing the right thing.
 */
#import "common.h"
#define	EXPOSE_NSHost_IVARS	1
#import "Foundation/Foundation.h"

#import	"GNUstepBase/GNUstep.h"

#if defined(_WIN32)
#ifdef HAVE_WS2TCPIP_H
#include <ws2tcpip.h>
#endif // HAVE_WS2TCPIP_H
#if !defined(HAVE_INET_NTOP)
extern const char* WSAAPI inet_ntop(int, const void *, char *, size_t);
#define	HAVE_INET_NTOP	1
#endif
#if !defined(HAVE_INET_PTON)
extern int WSAAPI inet_pton(int , const char *, void *);
#define	HAVE_INET_PTON	1
#endif
#else /* !_WIN32 */
#include <netdb.h>
#include <sys/param.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#endif /* !_WIN32 */

#if defined(_WIN32) && !defined(HAVE_STRTOK_R)
/* The Windows C runtime has no strtok_r, but its strtok_s is equivalent.
 */
#define	strtok_r	strtok_s
#endif

//#undef	HAVE_RESOLV_H
//#undef	HAVE_NS_INITPARSE
//#undef	HAVE_GETHOSTBYNAME_R
//#undef	HAVE_GETADDRINFO

#if	defined(HAVE_RESOLV_H) && defined(HAVE_NS_INITPARSE)
#define	DNSALIASES	1
#include <resolv.h>
#else
#define	DNSALIASES	0
#endif

#ifndef	INADDR_NONE
#define	INADDR_NONE	-1
#endif

/* Use posix definition if not already defined
 */
#ifndef	INET6_ADDRSTRLEN
#define	INET6_ADDRSTRLEN	46
#endif

static NSString			*localHostName = @"GNUstep local host";
static Class			hostClass;
#if     !defined(HAVE_GETADDRINFO) || !DNSALIASES
static NSRecursiveLock		*_deprecateLock = nil;
#endif
static NSRecursiveLock		*_hostCacheLock = nil;
static NSLock			*_nameCacheLock = nil;
static BOOL			_hostCacheEnabled = YES;
static NSMutableDictionary	*_hostCache = nil;
static id			null = nil;

/* Check the string to see if it is an internet address and
 * place a normalised version in dst (which must be a buffer
 * of at least INET6_ADDRSTRLEN bytes).
 * Returns the family of the address or AF_UNSPEC if the
 * string is not a valid address.
 */
static int
normaliseAddress(const char *src, char *dst)
{
  struct in_addr	hostaddr;

  if (NULL == src)
    {
      return AF_UNSPEC;
    }
  if (inet_pton(AF_INET, src, (void*)&hostaddr) == 1)
    {
      inet_ntop(AF_INET, &hostaddr, dst, INET6_ADDRSTRLEN);
      return AF_INET;
    }
#if     defined(AF_INET6)
  else
    {
      struct in6_addr	hostaddr6;

      if (inet_pton(AF_INET6, src, (void*)&hostaddr6) == 1)
	{
	  inet_ntop(AF_INET6, &hostaddr6, dst, INET6_ADDRSTRLEN);
	  return AF_INET6;
	}
    }
#endif
  return AF_UNSPEC;
}

/*
 *	Max hostname length in line with RFC  1123
 */
#define	GSMAXHOSTNAMELEN	255

static BOOL
isName(const char *n)
{
  if (NULL == n)
    {
      return NO;
    }
  else if (strchr(n, ':') != 0)
    {
      return NO;	// IPV6
    }
  else
    {
      struct in_addr	hostaddr;

      if (inet_pton(AF_INET, n, (void*)&hostaddr) == 1)
	{
	  return NO;
	}
      return YES;	// IPV4
    }
}

static const char *
getName(NSString *str)
{
  const char	*n = [str UTF8String];

  if (isName(n))
    {
      return n;
    }
  return NULL;
}

/**
 * Return the current host name ... may change if we are using dhcp etc
 */
static NSString*
myHostName()
{
  static NSString	*name = nil;
  static char		old[GSMAXHOSTNAMELEN+1];
  char			buf[GSMAXHOSTNAMELEN+1];
  int			res;

  [_nameCacheLock lock];
  res = gethostname(buf, GSMAXHOSTNAMELEN);
  if (res < 0 || *buf == '\0')
    {
      NSLog(@"Unable to get name of current host - using 'localhost'");
      ASSIGN(name, @"localhost");
    }
  else if (name == nil || strcmp(old, buf) != 0)
    {
      strncpy(old, buf, sizeof(old) - 1);
      old[sizeof(old) - 1] = '\0';
      RELEASE(name);
      name = [[NSString alloc] initWithCString: buf];
    }
  [_nameCacheLock unlock];
  return name;
}

#if   defined(HAVE_GETADDRINFO) && !defined(HAVE_GETHOSTBYNAME_R)

/* If /etc/hosts exists and is readable, assume it is in standard hosts file
 * format and read it.  Populates a dictionary with addresses as keys
 * and sets of names as values. On subsequent calls returns the cached info.
 * With the flush argument set, this destroys any cached information and
 * return nil.
 */
static NSDictionary *
etcHosts(BOOL flush)
{
  static NSDictionary	*etcHosts = nil;
  NSDictionary 		*result;
  BOOL			loaded = NO;

  if (flush)
    {
      [_hostCacheLock lock];
      DESTROY(etcHosts);
      [_hostCacheLock unlock];
      return nil;
    }
  [_hostCacheLock lock];
  if (nil == etcHosts)
    {
      NSMutableDictionary	*hosts = [NSMutableDictionary dictionary];
      char			buf[BUFSIZ];
      FILE			*fp;

      if ((fp = fopen("/etc/hosts", "r")) != NULL)
	{
	  while (fgets(buf, sizeof(buf), fp))
	    {
	      NSMutableSet	*names = nil;
	      NSString		*key;
	      size_t 		len;
	      char		*line = buf;
	      char		*save = 0;
	      char		*addr;
	      char		*name;

	      /* Detect truncated lines: if the buffer is full and doesn't end
	       * with a newline, the line was too long. Drain the rest of it
	       * and skip processing entirely.
	       */
	      len = strlen(buf);
	      if (len == sizeof(buf) - 1 && buf[len - 1] != '\n')
		{
		  int c;
		  while ((c = fgetc(fp)) != EOF && c != '\n')
		    {
		      ;   /* drain remainder of overlong line */
		    }
		  continue;
		}

	      // Skip comments
	      while (isspace(*(uint8_t*)line))
		{
		  line++;
		}
	      if ('#' == *line || '\0' == *line)
		{
		  continue;
		}

	      if (0 == (addr = strtok_r(line, " \t", &save))
		|| '#' == *addr)
		{
		  continue;
		}
	      key = [NSString stringWithUTF8String: addr];
	      names = [hosts objectForKey: key];
	      if (nil == names)
		{
		  names = [NSMutableSet set];
		  [hosts setObject: names forKey: key];
		}

	      name = strtok_r(NULL, " \t\n", &save);
	      while (name && *name != '#')
		{
		  [names addObject: [NSString stringWithUTF8String: name]];
		  name = strtok_r(NULL, " \t\n", &save);
		}
	    }
	  fclose(fp);
	}
      ASSIGNCOPY(etcHosts, hosts);
      loaded = YES;
    }
  result = RETAIN(etcHosts);
  [_hostCacheLock unlock];
  if (loaded)
    {
      NSDebugFLLog(@"NSHost", @"etcHosts content %@", result);
    }
  return AUTORELEASE(result);
}
#endif

@interface NSHost (Private)
+ (void) _cacheHost: (NSHost*)host forKey: (NSString*)key;
#if   defined(HAVE_GETHOSTBYNAME_R)
- (void) _addEntry: (struct hostent*)entry
	 withNames: (NSMutableSet*)names
	 addresses: (NSMutableSet*)addresses;
#endif
#if   defined(HAVE_GETHOSTBYNAME_R) || defined(HAVE_GETADDRINFO)
- (void) _addHostAddress: (NSString*)address
	       withNames: (NSMutableSet*)names
	       addresses: (NSMutableSet*)addresses;
#endif
#if   defined(HAVE_GETADDRINFO)
- (void) _addHostInfo: (NSString*)name
	    withNames: (NSMutableSet*)names
	    addresses: (NSMutableSet*)addresses;
#endif
#if   defined(HAVE_GETHOSTBYNAME_R) || defined(HAVE_GETADDRINFO)
- (void) _addHostName: (NSString*)address
	    withNames: (NSMutableSet*)names
	    addresses: (NSMutableSet*)addresses;
#endif
- (void) _addName: (NSString*)name;
#if   defined(HAVE_GETHOSTBYNAME_R) || defined(HAVE_GETADDRINFO)
- (id) _initWithKey: (NSString*)key;
#else
- (id) _initWithHostEntry: (struct hostent*)entry key: (NSString*)name;
#endif
+ (NSMutableSet*) _localAddresses;
@end

@implementation NSHost (Private)

+ (void) _cacheHost: (NSHost*)host forKey: (NSString*)key
{
  NSAssert(nil == host || [host isKindOfClass: [NSHost class]],
    NSInvalidArgumentException);
  NSAssert([key isKindOfClass: [NSString class]], NSInvalidArgumentException);

  [_hostCacheLock lock];
  if (host)
    {
      /* The local host is a special case which tries to have all local
       * addresses.  To avoid confustion with other hosts we do not cache
       * it using those addresses/names which migth conflict.
       */
      if (NO == [key isEqualToString: localHostName])
	{
	  NSSet	*names = host->_names;
	  NSSet *addresses = host->_addresses;

	  GS_FOR_IN (id, name, names)
	    [_hostCache setObject: host forKey: name];
	  GS_END_FOR (names)

	  GS_FOR_IN (id, address, addresses)
	    [_hostCache setObject: host forKey: address];
	  GS_END_FOR (addresses)
	}
      [_hostCache setObject: host forKey: key];
    }
  else
    {
      [_hostCache setObject: null forKey: key];
      NSLog(@"Host '%@' not found - "
	@"perhaps the hostname is wrong or networking is not "
	@"set up on your machine", key);
    }
  [_hostCacheLock unlock];
}

#if     defined(HAVE_GETADDRINFO)
- (void) _addHostInfo: (NSString*)name
	    withNames: (NSMutableSet*)names
	    addresses: (NSMutableSet*)addresses
{
  if ([name length] > 0)
    {
      ENTER_POOL
      const char	*ptr = [name UTF8String];
      struct addrinfo	*entry;
      struct addrinfo   hints;
      struct addrinfo	*tmp;
      int		err;

      memset(&hints, '\0', sizeof(hints));
      hints.ai_flags = AI_CANONNAME;
      hints.ai_family = AF_UNSPEC; 

      err = getaddrinfo(ptr, 0, &hints, &entry);
      if (err)
	{
	  fprintf(stderr, "getaddrinfo '%s' failed: %s\n",
	    ptr, gai_strerror(err));
	  entry = NULL;
	}
      for (tmp = entry; tmp != NULL; tmp = tmp->ai_next)
	{
	  char		ipstr[INET6_ADDRSTRLEN];
	  void		*addr;
	  NSString	*a;

#ifdef  __clang__
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wcast-align"
#endif
	  if (AF_INET == tmp->ai_family)
	    {
	      struct sockaddr_in *ipv4 = (struct sockaddr_in *)(tmp->ai_addr);
	      addr = &(ipv4->sin_addr);
	    }
	  else if (AF_INET6 == tmp->ai_family)
	    {
	      struct sockaddr_in6 *ipv6 = (struct sockaddr_in6 *)tmp->ai_addr;
	      addr = &(ipv6->sin6_addr);
	    }
	  else
	    {
	      continue;	// Unsupported family
	    }
#ifdef  __clang__
#pragma clang diagnostic pop
#endif
	  inet_ntop(tmp->ai_family, addr, ipstr, sizeof(ipstr));
	  a = [NSString stringWithUTF8String: ipstr];
	  [self _addHostAddress: a withNames: names addresses: addresses];

	  /* If we have a canonical name for the host (initial entry), use it.
	   */
	  if (tmp == entry && tmp->ai_canonname && *tmp->ai_canonname
	    && strcmp(tmp->ai_canonname, ptr) != 0)
	    {
	      char	buf[INET6_ADDRSTRLEN];
	      NSString	*s;

	      if (AF_UNSPEC == normaliseAddress(tmp->ai_canonname, buf))
		{
		  s = [NSString stringWithUTF8String: tmp->ai_canonname];
		  [self _addHostName: s
			   withNames: names
			   addresses: addresses];
		}
	      else
		{
		  s = [NSString stringWithUTF8String: buf];
		  [self _addHostAddress: s
			      withNames: names
			      addresses: addresses];
		}
	    }
	}
      if (entry)
	{
	  freeaddrinfo(entry);
	}
      LEAVE_POOL
    }
}
#endif

#if     defined(HAVE_GETHOSTBYNAME_R)
- (void) _addHostAddress: (NSString*)address
	       withNames: (NSMutableSet*)names
	       addresses: (NSMutableSet*)addresses
{
  if ([address length] > 0 && nil == [addresses member: address])
    {
      const char	*addr = [address UTF8String];
      struct in_addr 	ip_addr;
      struct hostent	entry_buf;
      struct hostent	*entry;
      char		buf[BUFSIZ];
      int		err;

      [addresses addObject: address];
      if (inet_pton(AF_INET, addr, &ip_addr) != 1)
	{
	  /* This is not IPV4 so it must be IPV6 and gethostbyname_r()
	   * does not reliably support that.
	   */
#if	defined(HAVE_GETADDRINFO)
	  [self _addHostInfo: address withNames: names addresses: addresses];
#endif
	  return;
	}

#if	GS_GETHOSTBYNAME_R_ARGS == 5
      entry = gethostbyaddr_r((const char *)&ip_addr, sizeof(ip_addr), AF_INET,
	&entry_buf, buf, sizeof(buf), &err);
      if (entry != NULL)
#else
      if (0 == gethostbyaddr_r(&ip_addr, sizeof(ip_addr), AF_INET,
	&entry_buf, buf, sizeof(buf), &entry, &err) && entry != NULL)
#endif
	{
	  [self _addEntry: entry withNames: names addresses: addresses];
	}
    }
}
#elif	defined(HAVE_GETADDRINFO)
- (void) _addHostAddress: (NSString*)address
	       withNames: (NSMutableSet*)names
	       addresses: (NSMutableSet*)addresses
{
  if ([address length] > 0 && nil == [addresses member: address])
    {
      NSSet	*loc;

      [addresses addObject: address];
      [self _addHostInfo: address withNames: names addresses: addresses];

      /* On a system with HAVE_GETADDRINFO but no HAVE_GETADDRBYNAME_R
       * there is no library call to look up all the addresses in the
       * local /etc/hosts file so we try to add them here.
       */
      loc = [etcHosts(NO) objectForKey: address];
      GS_FOR_IN(NSString*, name, loc)
	[self _addHostName: name withNames: names addresses: addresses];
      GS_END_FOR(loc)
    }
}
#endif

#if	defined(HAVE_GETHOSTBYNAME_R)
- (void) _addHostName: (NSString*)name
	    withNames: (NSMutableSet*)names
	    addresses: (NSMutableSet*)addresses
{
  if ([name length] > 0 && nil == [names member: name])
    {
      const char	*n = [name UTF8String];
      struct hostent	entry_buf;
      struct hostent	*entry;
      char		buf[BUFSIZ];
      int		err;

      [names addObject: name];
#if	GS_GETHOSTBYNAME_R_ARGS == 5
      entry = gethostbyname_r(n, &entry_buf, buf, sizeof(buf), &err);
      if (entry != NULL)
#else
      if (0 == gethostbyname_r(n, &entry_buf, buf, sizeof(buf), &entry, &err)
	&& entry != NULL)
#endif
	{
	  [self _addEntry: entry withNames: names addresses: addresses];
	}
    }
}
#elif	defined(HAVE_GETADDRINFO)

#if	DNSALIASES

#if	defined(HAVE_RES_NQUERY)
/* res_nquery() is thread safe because it explicitly uses a locally controlled
 * area of memory to store state information.
 */
#define	RES_START(X) \
struct __res_state X; \
if (res_ninit(&X) < 0) \
{ \
  NSLog(@"Unable to initialise libresolv"); \
  return; \
}
#define	RES_END(X) \
res_nclose(&X)
#define	RES_NQUERY(X,A1,A2,A3,A4,A5)	res_nquery(&X, A1, A2, A3, A4, A5)
#else
/* res_query() is thread safe on platforms where state information is stored in
 * thread-local memory, but not all systems do that so this is sometimes not
 * thread safe.  The res_nquery code is therefore preferred.
 */
#define	RES_START(X)	res_init()
#define	RES_END(X)	
#define	RES_NQUERY(X,A1,A2,A3,A4,A5)	res_query(A1, A2, A3, A4, A5)
#endif

static void
dnsaliases(NSString *host, NSMutableSet *names)
{
  ENTER_POOL
  const char	*name;

  if ((name = getName(host)) != NULL)
    {
      NSMutableSet	*found = nil;
      unsigned char 	response[NS_PACKETSZ];
      extern int	h_errno;
      int 		len;
      RES_START(state);

      /* Add the host to the set of all aliases for the host.
       */
      [names addObject: host];

      /* Perform DNS query for CNAME records so that we can get
       * any name pointed to by this one.
       */
      len = RES_NQUERY(state, name, ns_c_in, ns_t_cname,
	response, sizeof(response));
      if (len < 0)
	{
	  if (h_errno != NO_DATA)
	    {
	      herror(name);
	    }
	}
      else
	{
	  ns_msg 	msg;
	  int	count;
	  int	i;

	  if (ns_initparse(response, len, &msg) < 0)
	    {
	      perror("ns_initparse");
	    }
	  count = ns_msg_count(msg, ns_s_an);
	  for (i = 0; i < count; i++)
	    {
	      ns_rr	rr;

	      if (ns_parserr(&msg, ns_s_an, i, &rr) != 0)
		{
		  perror("ns_parserr");
		  continue;
		}

	      // Check if the record is a CNAME
	      if (ns_rr_type(rr) == ns_t_cname)
		{
		  char 	cname[NS_MAXDNAME];
		  NSString	*alias;

		  if (dn_expand(ns_msg_base(msg), ns_msg_end(msg),
		    ns_rr_rdata(rr), cname, sizeof(cname)) < 0)
		    {
		      fprintf(stderr, "Failed to uncompress CNAME\n");
		      continue;
		    }
		  NSDebugFLLog(@"NSHost", @"res_query for '%@' found '%s'",
		    host, cname);
		  alias = [NSString stringWithUTF8String: cname];
		  if (nil == found)
		    {
		      found = [NSMutableSet set];
		    }
		  [found addObject: alias];
		}
	      else
		{
		  NSDebugFLLog(@"NSHost",
		    @"res_query for '%@' unused type '%d'",
		    host, ns_rr_type(rr));
		}
	    }
	}
      RES_END(state);
      if (nil == found)
	{
	  NSDebugFLLog(@"NSHost", @"res_query for '%@' found no CNAMEs", host);
	}
      else
	{
	  /* Re-check any alias we haven't already got recorded.
	   * This gets the aliases of the aliases so the recursion
	   * should quickly get all the names.
	   */
	  GS_FOR_IN(NSString*, alias, found)
	    if ([names member: alias] == nil)
	      {
		dnsaliases(alias, names);
	      }
	  GS_END_FOR(found)
	}
    }
  LEAVE_POOL
}
#endif	/* DNSALIASES */

- (void) _addHostName: (NSString*)name
	    withNames: (NSMutableSet*)names
	    addresses: (NSMutableSet*)addresses
{
  if ([name length] > 0 && nil == [names member: name])
    {
      [names addObject: name];
#if	DNSALIASES
      dnsaliases(name, names);
#endif
      [self _addHostInfo: name withNames: names addresses: addresses];
    }
}
#endif

- (void) _addName: (NSString*)name
{
  NSMutableSet	*s = [_names mutableCopy];

  name = [name copy];
  [s addObject: name];
  ASSIGNCOPY(_names, s);
  RELEASE(s);
  if (YES == _hostCacheEnabled)
    {
      [_hostCacheLock lock];
      [_hostCache setObject: self forKey: name];
      [_hostCacheLock unlock];
    }
  RELEASE(name);
}

/* This must only be called with a normalised address as its parameter.
 */
- (id) _initWithAddress: (NSString*)address
{
  if ((self = [super init]) == nil)
    {
      return nil;
    }
  _names = [[NSSet alloc] initWithObjects: &address count: 1];
  _addresses = RETAIN(_names);
  if (_hostCacheEnabled)
    {
      [_hostCacheLock lock];
      [_hostCache setObject: self forKey: address];
      [_hostCacheLock unlock];
    }
  return self;
}

#if	defined(HAVE_GETHOSTBYNAME_R)
- (void) _addEntry: (struct hostent*)entry
	 withNames: (NSMutableSet*)names
	 addresses: (NSMutableSet*)addresses
{
  ENTER_POOL
  NSString	*name = [NSString stringWithUTF8String: entry->h_name];

  [self _addHostName: name withNames: names addresses: addresses];

  if (entry->h_aliases)
    {
      char	**aliases;

      for (aliases = entry->h_aliases; *aliases != NULL; aliases++)
	{
	  [self _addHostName: [NSString stringWithUTF8String: *aliases]
		   withNames: names
		   addresses: addresses];
	}
    }
  if (entry->h_addr_list != 0)
    {
      char	**addrs;

      for (addrs = entry->h_addr_list; *addrs != NULL; addrs++)
	{
	  NSString		*addr;
	  struct in_addr	in;

	  memset((void*)&in, '\0', sizeof(in));
	  memcpy((void*)&in.s_addr, (const void*)*addrs, entry->h_length);
	  addr = [NSString stringWithUTF8String: (char*)inet_ntoa(in)];
	  [self _addHostAddress: addr withNames: names addresses: addresses];
	}
    }
  LEAVE_POOL
}
#endif

#if	defined(HAVE_GETHOSTBYNAME_R) || defined(HAVE_GETADDRINFO)
- (id) _initWithKey: (NSString*)name
{
  NSMutableSet	*names;
  NSMutableSet	*addresses;

  if ((self = [super init]) == nil)
    {
      return nil;
    }
  if (nil == name)
    {
      DESTROY(self);
      return nil;
    }

  names = [NSMutableSet set];
  addresses = [NSMutableSet set];

  if (isName([name UTF8String]))
    {
      [self _addHostName: name withNames: names addresses: addresses];
    }
  else
    {
      [self _addHostAddress: name withNames: names addresses: addresses];
    }

  if ([name isEqualToString: localHostName] == YES)
    {
      NSSet	*extra = [hostClass _localAddresses];

      GS_FOR_IN(NSString*, address, extra)
        [self _addHostAddress: address withNames: names addresses: addresses];
      GS_END_FOR(extra)
    }

  if ([addresses count] == 0 && [name isEqualToString: myHostName()])
    {
      /* As a special case, if we have no networking matching the
       * current host name, return a host with the loopback address.
       */
      DESTROY(self);
      self = RETAIN([NSHost hostWithAddress: @"127.0.0.1"]);
      [self _addName: name];
      return self;
    }
  _names = [names copy];
  _addresses = [addresses copy];

  if (YES == _hostCacheEnabled)
    {
      [_hostCacheLock lock];
      [_hostCache setObject: self forKey: name];
      [_hostCacheLock unlock];
    }

  return self;
}

#elif     !defined(HAVE_GETADDRINFO)

/* The gethostbyname() function is deprecated because it is not thread-safe
 * so we must lock-protect the region where it is used.  Since the unsafe
 * output from the function is passed to this method, this method must only
 * be called with a NULL entry or inside a lock protected region. 
 */
- (id) _initWithHostEntry: (struct hostent*)entry key: (NSString*)name
{
  int			i;
  char			*ptr;
  struct in_addr	in;
  NSString		*h_name;
  NSMutableSet		*names;
  NSMutableSet		*addresses;
  NSMutableSet		*extra;

  if ((self = [super init]) == nil)
    {
      return nil;
    }
  if ([name isEqualToString: localHostName] == NO
    && entry == (struct hostent*)NULL)
    {
      NSLog(@"Host '%@' init failed - perhaps the name/address is wrong or "
	@"networking is not set up on your machine", name);
      DESTROY(self);
      return nil;
    }
  else if (name == nil && entry != (struct hostent*)NULL)
    {
      NSLog(@"Nil hostname supplied but network database entry is not empty");
      DESTROY(self);
      return nil;
    }

  names = [NSMutableSet new];
  addresses = [NSMutableSet new];

  if ([name isEqualToString: localHostName] == YES)
    {
      extra = [hostClass _localAddresses];
    }
  else
    {
      // A real host name ... ensure it is listed
      [names addObject: name];
      extra = nil;
    }

  [_deprecateLock lock];
  for (;;)
    {
      /*
       * We remove all the IP addresses that we have added to the host so
       * far from the set of extra addresses available on the current host.
       * Then we try to find a new network database entry for one of the
       * remaining extra addresses, and loop round to add all the names
       * and addresses for that entry.
       */
      [extra minusSet: addresses];
      while (entry == 0 && [extra count] > 0)
	{
	  NSString	*a = [extra anyObject];

	  entry = gethostbyname([a UTF8String]);
	  if (entry == 0)
	    {
	      /*
	       * Can't find a database entry for this IP address, but since
	       * we know the address is valid, we add it to the list of
	       * addresses for this host anyway.
	       */
	      [addresses addObject: a];
	      [extra removeObject: a];
	    }
	}
      if (entry == 0)
	{
	  break;
	}

      h_name = [NSString stringWithUTF8String: entry->h_name];
      [names addObject: h_name];

      if (entry->h_aliases != 0)
	{
	  i = 0;
	  while ((ptr = entry->h_aliases[i++]) != 0)
	    {
	      [names addObject: [NSString stringWithUTF8String: ptr]];
	    }
	}
      if (entry->h_addr_list != 0)
	{
	  i = 0;
	  while ((ptr = entry->h_addr_list[i++]) != 0)
	    {
	      NSString	*addr;

	      memset((void*)&in, '\0', sizeof(in));
	      memcpy((void*)&in.s_addr, (const void*)ptr, entry->h_length);
	      addr = [NSString stringWithUTF8String: (char*)inet_ntoa(in)];
	      [addresses addObject: addr];
	    }
	}
      entry = 0;
    }
  [_deprecateLock unlock];

  _names = [names copy];
  RELEASE(names);
  _addresses = [addresses copy];
  RELEASE(addresses);

  if (YES == _hostCacheEnabled)
    {
      [_hostCacheLock lock];
      [_hostCache setObject: self forKey: name];
      [_hostCacheLock unlock];
    }

  return self;
}

#endif

+ (NSMutableSet*) _localAddresses
{
  NSMutableSet	*set;

  set = [[self currentHost]->_addresses mutableCopy];
  [set addObject: @"127.0.0.1"];
  return AUTORELEASE(set);
}
@end

@implementation NSHost

+ (void) initialize
{
  if (self == [NSHost class])
    {
      hostClass = self;
      null = [[NSNull null] retain];
      [[NSObject leakAt: &null] release];
      _hostCacheLock = [[NSRecursiveLock alloc] init];
      [[NSObject leakAt: &_hostCacheLock] release];
      _nameCacheLock = [[NSLock alloc] init];
      [[NSObject leakAt: &_nameCacheLock] release];
      _hostCache = [NSMutableDictionary new];
      [[NSObject leakAt: &_hostCache] release];
#if     defined(HAVE_GETADDRINFO) && DNSALIASES
      if (res_init() < 0)
	{
	  NSLog(@"+[NSHost initialize] error in res_init()");
	}
#else
      _deprecateLock = [[NSRecursiveLock alloc] init];
      [[NSObject leakAt: &_deprecateLock] release];
#endif
    }
}

+ (NSHost*) currentHost
{
  return [self hostWithName: myHostName()];
}

+ (NSHost*) hostWithName: (NSString*)name
{
  NSHost	*host = nil;

  if (name == nil)
    {
      NSLog(@"Nil host name sent to [NSHost +hostWithName:]");
      return nil;
    }
  if (NO == [name isKindOfClass: [NSString class]])
    {
      NSLog(@"Non-string host name sent to [NSHost +hostWithName:]");
      return nil;
    }
  if ([name isEqual: @""] == YES)
    {
      NSLog(@"Empty host name sent to [NSHost +hostWithName:]");
      return nil;
    }

  /* If this looks like an address rather than a host name ...
   * call the correct method instead of this one.
   */
  if (NULL == getName(name))
    {
      return [self hostWithAddress: name];
    }

  if (YES == _hostCacheEnabled)
    {
      [_hostCacheLock lock];
      host = RETAIN([_hostCache objectForKey: name]);
      [_hostCacheLock unlock];
    }
  if (nil == host)
    {
#if	defined(HAVE_GETHOSTBYNAME_R) || defined(HAVE_GETADDRINFO)
      host = [[self alloc] _initWithKey: name];
#else
      if ([name isEqualToString: localHostName] == YES)
	{
	  /* Special GNUstep extension host - we try to have a host entry
	   * with ALL the IP addresses of any interfaces on the local machine
	   */
	  host = [[self alloc] _initWithHostEntry: 0 key: localHostName];
	}
      else
	{
	  struct hostent	*h;

	  /* The gethostbyname() function is deprecated because it is not
	   * thread-safe, so we lock-protect the region where it is used.
	   */
	  [_deprecateLock lock];
	  h = gethostbyname((char*)[name UTF8String]);
	  if (0 == h)
	    {
	      if ([name isEqualToString: myHostName()] == YES)
		{
		  host = RETAIN([self hostWithAddress: @"127.0.0.1"]);
		  [host _addName: name];
		}
	    }
	  else
	    {
	      host = [[self alloc] _initWithHostEntry: h key: name];
	    }
	  [_deprecateLock unlock];
	}
#endif
      if (_hostCacheEnabled)
	{
	  [self _cacheHost: host forKey: name];
	}
    }
  if (AUTORELEASE(host) != null)
    {
      return host;
    }
  return nil;
}

+ (NSHost*) hostWithAddress: (NSString*)address
{
  NSHost		*host = nil;
  char			buf[INET6_ADDRSTRLEN];
  const char		*a;

  if (address == nil)
    {
      NSLog(@"Nil host address sent to [NSHost +hostWithAddress:]");
      return nil;
    }
  a = [address UTF8String];
  if (0 == a || '\0' == *a)
    {
      NSLog(@"Empty host address sent to [NSHost +hostWithAddress:]");
      return nil;
    }

  /* Now check that the address is of valid format, and standardise it
   * by converting from characters to binary and back.
   */
  if (AF_UNSPEC == normaliseAddress(a, buf))
    {
      NSLog(@"Unsupported host address sent to [NSHost +hostWithAddress:]");
      return nil;
    }
  address = [NSString stringWithUTF8String: buf];

  if (YES == _hostCacheEnabled)
    {
      [_hostCacheLock lock];
      host = RETAIN([_hostCache objectForKey: address]);
      [_hostCacheLock unlock];
    }
  if (nil == host)
    {
#if     defined(HAVE_GETHOSTBYNAME_R) || defined(HAVE_GETADDRINFO)
      host = [[self alloc] _initWithKey: address];
#else
      struct hostent	*h;

      /* The gethostbyname() function should handle names, ipv4 addresses,
       * and ipv6 addresses ... so we can use it whatever we have.
       * However gethostbyname() is deprecated because it is not thread-safe
       * so we lock-protect the region where it is used.
       */
      [_deprecateLock lock];
      h = gethostbyname(a);
      if (0 == h)
	{
	  host = [[self alloc] _initWithAddress: address];
	}
      else
	{
	  host = [[self alloc] _initWithHostEntry: h key: address];
	}
      [_deprecateLock unlock];
#endif
      if (_hostCacheEnabled)
	{
	  [self _cacheHost: host forKey: address];
	}
    }
  if (AUTORELEASE(host) != null)
    {
      return host;
    }
  return nil;
}

+ (void) setHostCacheEnabled: (BOOL)flag
{
  [_hostCacheLock lock];
  _hostCacheEnabled = flag;
  [_hostCacheLock unlock];
}

+ (BOOL) isHostCacheEnabled
{
  return _hostCacheEnabled;
}

+ (void) flushHostCache
{
  [_hostCacheLock lock];
  [_hostCache removeAllObjects];
  [_hostCacheLock unlock];
#if   defined(HAVE_GETADDRINFO) && !defined(HAVE_GETHOSTBYNAME_R)
  etcHosts(YES);
#endif
}

/* Methods for encoding/decoding */

- (id) replacementObjectForPortCoder: (NSPortCoder*)aCoder
{
  return self;
}

- (void) encodeWithCoder: (NSCoder*)aCoder
{
  NSString	*address = [self address];

  if ([address isEqual: @"127.0.0.1"] == YES)
    {
      NSEnumerator	*e = [_addresses objectEnumerator];

      while ((address = [e nextObject]) != nil)
	{
	  if ([address isEqual: @"127.0.0.1"] == NO)
	    {
	      break;
	    }
	}
    }
  [aCoder encodeObject: address];
}

- (id) initWithCoder: (NSCoder*)aCoder
{
  NSString	*address;
  NSHost	*host;

  address = [aCoder decodeObject];
  if (address != nil)
    {
      host = [NSHost hostWithAddress: address];
    }
  else
    {
      host = [NSHost currentHost];
    }
  IF_NO_ARC([host retain];)
  DESTROY(self);
  return host;
}

- (void) dealloc
{
  RELEASE(_names);
  RELEASE(_addresses);
  [super dealloc];
}

- (id) init
{
  [self dealloc];
  return nil;
}

/*
 *	The OpenStep spec says that [-hash] must be the same for any two
 *	objects that [-isEqual: ] returns YES for.  We have a problem in
 *	that [-isEqualToHost: ] is specified to return YES if any name or
 *	address part of two hosts is the same.  That means we can't
 *	reasonably calculate a hash since two hosts with radically
 *	different ivar contents may be 'equal'.  The best I can think of
 *	is for all hosts to hash to the same value - which makes it very
 *	inefficient to store them in a set, dictionary, map or hash table.
 */
- (NSUInteger) hash
{
  return 1;
}

- (BOOL) isEqual: (id)other
{
  if (other == self)
    {
      return YES;
    }
  if ([other isKindOfClass: [NSHost class]])
    {
      return [self isEqualToHost: (NSHost*)other];
    }
  return NO;
}

- (BOOL) isEqualToHost: (NSHost*)aHost
{
  NSArray	*addresses;

  if (aHost == self)
    {
      return YES;
    }
  addresses = [aHost addresses];
  GS_FOR_IN(NSString *, address, addresses)
    {
      if ([_addresses member: address] != nil)
	{
	  return YES;
	}
    }
  GS_END_FOR(addresses)
  return NO;
}

- (NSString*) localizedName
{
  NSString      *n = myHostName();

  if (self != [NSHost hostWithName: n])
    {
      n = nil;
    }
  return n;
}

- (NSString*) name
{
  return [_names anyObject];
}

- (NSArray*) names
{
  return [_names allObjects];
}

- (NSString*) address
{
  NSString	*a = [_addresses anyObject];

  /* Prefer IPV4 addresses to IPV6 for backward compatibility with code
   * which does not yet support IPV6
   */
  if (a)
    {
      if ([a rangeOfString: @":"].length > 0)
	{
	  GS_FOR_IN (NSString*, tmp, _addresses)
	    if ([tmp rangeOfString: @":"].length == 0)
	      {
		a = tmp;
		break;
	      }
	  GS_END_FOR (_addresses)
	}
    }
  return a;
}

- (NSArray*) addresses
{
  return [_addresses allObjects];
}

- (NSString*) description
{
  return [NSString stringWithFormat: @"Host %@ (%@ %@)",
    [self name], _names, _addresses];
}

@end

@implementation	NSHost (GNUstep)
+ (NSHost*) cachedHostWithName: (NSString*)name
{
  NSHost	*host = nil;

  if (name == nil)
    {
      NSLog(@"Nil host name sent to [NSHost +cachedHostWithName:]");
      return nil;
    }
  if (NO == [name isKindOfClass: [NSString class]])
    {
      NSLog(@"Non-string host name sent to [NSHost +cachedHostWithName:]");
      return nil;
    }
  if ([name isEqual: @""] == YES)
    {
      NSLog(@"Empty host name sent to [NSHost +cachedHostWithName:]");
      return nil;
    }

  /* If this looks like an address rather than a host name ...
   * call the correct method instead of this one.
   */
  if (NULL == getName(name))
    {
      return [self hostWithAddress: name];
    }

  if (YES == _hostCacheEnabled)
    {
      [_hostCacheLock lock];
      host = RETAIN([_hostCache objectForKey: name]);
      [_hostCacheLock unlock];
    }

  return host;
}

+ (NSHost*) localHost
{
  return [self hostWithName: localHostName];
}
@end

@implementation	NSHost (NSProcessInfo)
+ (NSString*) _myHostName
{
  return myHostName();
}
@end
