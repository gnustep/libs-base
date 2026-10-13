/** arc4random() and its companions where the C library has none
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

   AutogsdocSource:	Additions/GSArc4Random.c
   */

#ifndef __GSArc4Random_h_GNUSTEP_BASE_INCLUDE
#define __GSArc4Random_h_GNUSTEP_BASE_INCLUDE

#include <stdint.h>
#include <stdlib.h>
#include <GNUstepBase/GSVersionMacros.h>

/* glibc has had arc4random(), arc4random_uniform() and arc4random_buf()
 * only since 2.36, and Windows' C runtime has none of them; code written
 * for Apple's or a BSD's C library calls them freely.  Where they are
 * missing, the base library provides them.
 */
#if (defined(__GLIBC__) \
  && (__GLIBC__ < 2 || (__GLIBC__ == 2 && __GLIBC_MINOR__ < 36))) \
  || defined(_WIN32)
#define GS_PROVIDES_ARC4RANDOM 1

#if defined(__cplusplus)
extern "C" {
#endif

GS_EXPORT uint32_t arc4random(void);
GS_EXPORT uint32_t arc4random_uniform(uint32_t upper_bound);
GS_EXPORT void arc4random_buf(void *buf, size_t nbytes);

#if defined(__cplusplus)
}
#endif

#endif /* glibc before 2.36, or Windows */

#endif /* __GSArc4Random_h_GNUSTEP_BASE_INCLUDE */
