/** NSUUID - Representation of universally unique identifiers.
   Copyright (C) 2013 Free Software Foundation, Inc.

   Written by:  Graham Lee <graham@iamleeg.com>
   Created: November 2013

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
#import "Foundation/NSCoder.h"
#import "Foundation/NSUUID.h"
#import "GNUstepBase/NSData+GNUstepBase.h"


static int uuid_from_string(const char *string, unsigned char *uuid);
static void string_from_uuid(const unsigned char *uuid, char *string);
static int random_uuid(unsigned char *uuid);

static const int UUIDStringLength = 36;
static const int UnformattedUUIDStringLength = 32;
static const int UUIDByteCount = 16;


/**
 * A representation of universally unique identifiers (UUIDs).
 */
@implementation NSUUID

+ (instancetype) UUID
{
  id    u;

  u = [[self alloc] init];
  return AUTORELEASE(u);
}

- (instancetype) init
{
  gsuuid_t      localUUID;
  int           result;

  result = random_uuid(localUUID);
  if (result != 0)
    {
      DESTROY(self);
      return nil;
    }
  return [self initWithUUIDBytes: localUUID];
}

- (instancetype) initWithUUIDString: (NSString *)string
{
  gsuuid_t      localUUID;
  const char    *cString;
  int           parseResult;

  cString = [string cStringUsingEncoding: NSASCIIStringEncoding];
  parseResult = uuid_from_string(cString, localUUID);
  if (parseResult != 0)
    {
      DESTROY(self);
      return nil;
    }
  return [self initWithUUIDBytes: localUUID];
}

- (instancetype) initWithUUIDBytes: (gsuuid_t)bytes
{
  if (nil != (self = [super init]))
    {
      memcpy(self->uuid, bytes, UUIDByteCount);
    }
  return self;
}

- (NSString *) UUIDString
{
  char           uuidChars[UUIDStringLength + 1];
  NSString      *string;

  string_from_uuid(uuid, uuidChars);
  string = [[NSString alloc] initWithCString: uuidChars
                                    encoding: NSASCIIStringEncoding];
  return AUTORELEASE(string);
}

- (void) getUUIDBytes: (gsuuid_t)bytes
{
  memcpy(bytes, uuid, UUIDByteCount);
}

- (BOOL) isEqual: (NSUUID *)other
{
  int comparison;

  if (![other isKindOfClass: [NSUUID class]])
    {
      return NO;
    }
  comparison = memcmp(self->uuid, other->uuid, UUIDByteCount);
  return (comparison == 0) ? YES : NO;
}

- (NSComparisonResult) compare: (NSUUID *)other
{
  int comparison = memcmp(self->uuid, other->uuid, UUIDByteCount);

  if (comparison < 0)
    {
      return NSOrderedAscending;
    }
  return (comparison > 0) ? NSOrderedDescending : NSOrderedSame;
}

- (NSUInteger) hash
{
  // more expensive than casting but that's not alignment-safe
  NSUInteger    uintegerArray[UUIDByteCount/sizeof(NSUInteger)];
  NSUInteger    hash = 0;
  int		i;

  memcpy(uintegerArray, uuid, UUIDByteCount);
  for (i = 0; i < UUIDByteCount/sizeof(NSUInteger); i++)
    {
      hash ^= uintegerArray[i];
    }
  return hash;
}

- (id) copyWithZone: (NSZone *)zone
{
  return RETAIN(self);
}

static NSString *uuidKey = @"uuid";

+ (BOOL) supportsSecureCoding
{
  return YES;
}

- (void) encodeWithCoder: (NSCoder *)aCoder
{
  if ([aCoder allowsKeyedCoding])
    {
      [aCoder encodeBytes: uuid length: UUIDByteCount forKey: uuidKey];
    }
  else
    {
      [aCoder encodeBytes: uuid length: UUIDByteCount];
    }
}

- (id) initWithCoder: (NSCoder *)aDecoder
{
  if (nil != (self = [super init]))
    {
      NSUInteger        decodedLength = 0;
      const uint8_t     *decodedUUID;

      if ([aDecoder allowsKeyedCoding])
	{
	  decodedUUID = [aDecoder decodeBytesForKey: uuidKey
                                     returnedLength: &decodedLength];
	}
      else
	{
	  decodedUUID
            = [aDecoder decodeBytesWithReturnedLength: &decodedLength];
	}
      if (decodedLength == UUIDByteCount)
	{
	  memcpy(uuid, decodedUUID, UUIDByteCount);
	}
      else
	{
	  DESTROY(self);
	  return nil;
	}
    }
  return self;
}
@end

static int uuid_from_string(const char *string, unsigned char *uuid)
{
  char	unformatted[UnformattedUUIDStringLength];
  int	i;

  if (NULL == string || strlen(string) != UUIDStringLength)
    {
      return -1;
    }
  for (i = 0; i < UUIDStringLength; i++)
    {
      char c = string[i];

      if ((i == 8) || (i == 13) || (i == 18) || (i == 23))
	{
	  if (c != '-') 
	    {
	      return -1;
	    }
	}
      else
	{
	  if (!isxdigit((uint8_t)c))
	    {
	      return -1;
	    }
	}
    }
  memcpy(unformatted, string, 8);
  memcpy(unformatted+8, string+9, 4);
  memcpy(unformatted+12, string+14, 4);
  memcpy(unformatted+16, string+19, 4);
  memcpy(unformatted+20, string+24, 12);

  for (i = 0; i < UUIDByteCount; i++)
    {
      int	hi = unformatted[2*i];
      int	lo = unformatted[2*i+1];

      if (isdigit(hi))
	{
	  hi -= '0';
	}
      else if (isupper(hi))
	{
	  hi = hi - 'A' + 10;
	}
      else
	{
	  hi = hi - 'a' + 10;
	}
      if (isdigit(lo))
	{
	  lo -= '0';
	}
      else if (isupper(lo))
	{
	  lo = lo - 'A' + 10;
	}
      else
	{
	  lo = lo - 'a' + 10;
	}
      uuid[i] = (hi << 4) | lo;
    }
  return 0;
}

static void string_from_uuid(const unsigned char *uuid, char *string)
{
  char	unformatted[UnformattedUUIDStringLength];
  int	i;

  for (i = 0; i < UUIDByteCount; i++)
    {
      unsigned char byte = uuid[i];
      char thisPair[3];
      snprintf(thisPair, 3, "%02X", byte);
      memcpy(unformatted + 2*i, thisPair, 2);
    }
  memcpy(string, unformatted, 8);
  string[8] = '-';
  memcpy(string + 9, unformatted + 8, 4);
  string[13] = '-';
  memcpy(string + 14, unformatted + 12, 4);
  string[18] = '-';
  memcpy(string + 19, unformatted + 16, 4);
  string[23] = '-';
  memcpy(string + 24, unformatted + 20, 12);
  string[UUIDStringLength] = '\0';
}

static int random_uuid(unsigned char *uuid)
{
  /* Only supporting Version 4 UUIDs (see RFC4122, section 4.4),
   * consistent with Apple.  Other variants suffer from privacy
   * problems (and are more work...)
   */
  if (NO == [NSData randomBytes: uuid ofLength: UUIDByteCount])
    {
      return -1;
    }

  // Set version to 4 (bits 4-7 of byte 6)
  uuid[6] = (uuid[6] & 0x0F) | 0x40;

  // Set variant to RFC 4122 (bits 6-7 of byte 8)
  uuid[8] = (uuid[8] & 0x3F) | 0x80;

  return 0;
}

