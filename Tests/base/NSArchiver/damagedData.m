/**
 *  NSUnarchiver raises an exception for a damaged archive, rather than
 *  crashing.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ObjectTesting.h"

/* The archive of the object, with the first occurrence of some bytes
 * replaced by others of the same length.
 */
static NSData *
damaged(id object, const char *from, const char *to, NSUInteger length)
{
  NSMutableData	*data;
  unsigned char	*bytes;
  NSUInteger	i;

  data = [NSMutableData dataWithData:
    [NSArchiver archivedDataWithRootObject: object]];
  bytes = [data mutableBytes];
  for (i = 0; i + length <= [data length]; i++)
    {
      if (memcmp(bytes + i, from, length) == 0)
	{
	  memcpy(bytes + i, to, length);
	  return data;
	}
    }
  [NSException raise: NSGenericException
	      format: @"the archive does not contain the bytes"];
  return nil;
}

/* The archive of a collection with everything from the definition of its
 * first member (the second object of the archive) replaced by nil objects.
 */
static NSData *
nilMembers(id collection, NSUInteger count)
{
  NSData	*archive;
  NSMutableData	*data;
  const unsigned char	*bytes;
  NSUInteger	i;

  archive = [NSArchiver archivedDataWithRootObject: collection];
  bytes = [archive bytes];
  for (i = 0; i + 2 < [archive length]; i++)
    {
      if (bytes[i] == 0x30 && bytes[i + 1] == 0x02 && bytes[i + 2] == 0x31)
	{
	  data = [NSMutableData dataWithBytes: bytes length: i];
	  while (count-- > 0)
	    {
	      [data appendBytes: "\x10" length: 1];
	    }
	  return data;
	}
    }
  [NSException raise: NSGenericException
	      format: @"the archive does not contain a member"];
  return nil;
}

int
main()
{
  START_SET("NSUnarchiver damaged data")
    NSArray		*array = [NSArray arrayWithObject: @"a"];
    NSDictionary	*dict = [NSDictionary dictionaryWithObject: @"v"
							forKey: @"k"];
    NSSet		*set = [NSSet setWithObject: @"a"];
    NSData		*d;

    d = nilMembers(set, 1);
    PASS_EXCEPTION([NSUnarchiver unarchiveObjectWithData: d], nil,
      "a set with a nil member is rejected");

    d = nilMembers(dict, 2);
    PASS_EXCEPTION([NSUnarchiver unarchiveObjectWithData: d], nil,
      "a dictionary with a nil key is rejected");

    /* The tag of the array of members gains a crossreference.
     */
    d = damaged(array, "\x15\x00\x00\x00\x01", "\x35\x00\x00\x00\x01", 5);
    PASS_EXCEPTION([NSUnarchiver unarchiveObjectWithData: d], nil,
      "an unexpected crossreference is rejected");

    /* The class of the root object becomes a reference to class zero.
     */
    d = damaged(array, "\x31\x01", "\xb1\x00", 2);
    PASS_EXCEPTION([NSUnarchiver unarchiveObjectWithData: d], nil,
      "a reference to class zero is rejected");

    d = damaged(array, "\x26\x00\x00\x00\x01", "\x26\xff\xff\xff\xff", 5);
    PASS_EXCEPTION([NSUnarchiver unarchiveObjectWithData: d], nil,
      "a huge array count is rejected");

    d = damaged(dict, "\x26\x00\x00\x00\x01", "\x26\xff\xff\xff\xff", 5);
    PASS_EXCEPTION([NSUnarchiver unarchiveObjectWithData: d], nil,
      "a huge dictionary count is rejected");

    d = damaged(set, "\x26\x00\x00\x00\x01", "\x26\xff\xff\xff\xff", 5);
    PASS_EXCEPTION([NSUnarchiver unarchiveObjectWithData: d], nil,
      "a huge set count is rejected");

    /* The size of the table of objects, in the header of the archive.
     */
    d = damaged(array, ":00000002:", ":ffffffff:", 10);
    PASS_EQUAL([NSUnarchiver unarchiveObjectWithData: d], array,
      "a huge table size in the header is only a hint");
  END_SET("NSUnarchiver damaged data")
  return 0;
}
