/* arc4random() and its companions where the C library has none
   Copyright (C) 2026 Free Software Foundation, Inc.

   This file is part of the GNUstep Base Library.

   This library is free software; you can redistribute it and/or
   modify it under the terms of the GNU Lesser General Public
   License as published by the Free Software Foundation; either
   version 2 of the License, or (at your option) any later version.

   This library is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
   Library General Public License for more details.

   You should have received a copy of the GNU Lesser General Public
   License along with this library; if not, write to the Free
   Software Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
   */

/* Before stdlib.h, for rand_s() on Windows. */
#define _CRT_RAND_S

#include "GNUstepBase/GSArc4Random.h"

#if defined(GS_PROVIDES_ARC4RANDOM)

#if defined(_WIN32)

#include <string.h>

/* Bytes from the system's generator through the C runtime's rand_s(), four
 * at a time.  Like the BSDs' arc4random, this cannot fail.
 */
void
arc4random_buf(void *buf, size_t nbytes)
{
  unsigned char	*p = buf;

  while (nbytes > 0)
    {
      unsigned int	value;
      size_t		n = nbytes < sizeof(value) ? nbytes : sizeof(value);

      if (rand_s(&value) != 0)
	{
	  abort();
	}
      memcpy(p, &value, n);
      p += n;
      nbytes -= n;
    }
}

#else

#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/random.h>

/* Bytes from the kernel's generator: getrandom(), which blocks only until
 * the generator is first seeded, or /dev/urandom where the kernel has no
 * getrandom (before Linux 3.17).  Like the BSDs' arc4random, these cannot
 * fail: nothing would make sense of a missing random number.
 */
void
arc4random_buf(void *buf, size_t nbytes)
{
  unsigned char	*p = buf;

  while (nbytes > 0)
    {
      ssize_t	got = getrandom(p, nbytes, 0);

      if (got < 0)
	{
	  if (errno == EINTR)
	    {
	      continue;
	    }
	  if (errno == ENOSYS)
	    {
	      int	fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);

	      while (fd >= 0 && nbytes > 0)
		{
		  got = read(fd, p, nbytes);
		  if (got > 0)
		    {
		      p += got;
		      nbytes -= (size_t)got;
		    }
		  else if (got < 0 && errno != EINTR)
		    {
		      break;
		    }
		}
	      if (fd >= 0)
		{
		  close(fd);
		}
	      if (nbytes == 0)
		{
		  return;
		}
	    }
	  abort();
	}
      p += got;
      nbytes -= (size_t)got;
    }
}

#endif

uint32_t
arc4random(void)
{
  uint32_t	value;

  arc4random_buf(&value, sizeof(value));
  return value;
}

/* A value below upper_bound, every one equally likely: values from the top
 * of the range that would favour the small ones are drawn again.
 */
uint32_t
arc4random_uniform(uint32_t upper_bound)
{
  uint32_t	minimum;
  uint32_t	value;

  if (upper_bound < 2)
    {
      return 0;
    }
  minimum = (uint32_t)(-upper_bound) % upper_bound;
  do
    {
      value = arc4random();
    }
  while (value < minimum);
  return value % upper_bound;
}

#endif /* GS_PROVIDES_ARC4RANDOM */
