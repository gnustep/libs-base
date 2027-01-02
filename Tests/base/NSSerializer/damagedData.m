/**
 *  NSDeserializer raises an exception for damaged data, rather than crashing
 *  or using freed memory.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ObjectTesting.h"

/* The type codes used in serialized data */
#define	XREF	'\x00'
#define	CSTRING	'\x01'
#define	STRING	'\x02'
#define	ARRAY	'\x03'
#define	DICT	'\x05'

static id
deserialize(const char *bytes, NSUInteger length)
{
  return [NSDeserializer
    deserializePropertyListFromData: [NSData dataWithBytes: bytes
						    length: length]
		  mutableContainers: NO];
}

int
main()
{
  START_SET("NSDeserializer damaged data")
    /* Each starts with a byte saying whether strings are cross referenced */
    char	array[] = { 0, ARRAY, -1, -1, -1, -1,
      CSTRING, 0, 0, 0, 2, 'a', 0 };
    char	dict[] = { 0, DICT, -1, -1, -1, -1,
      CSTRING, 0, 0, 0, 2, 'k', 0, CSTRING, 0, 0, 0, 2, 'v', 0 };
    /* Twice this length overflows 32 bits to give two */
    char	string[] = { 0, STRING, -128, 0, 0, 1, 0, 'a' };
    /* A dictionary which replaces the value of its only key, followed by
     * a cross reference to the replaced value (the second string).
     */
    char	replaced[] = { 1, ARRAY, 0, 0, 0, 2,
      DICT, 0, 0, 0, 2,
      CSTRING, 0, 0, 0, 2, 'k', 0,
      CSTRING, 0, 0, 0, 16,
      'r','e','p','l','a','c','e','d',' ','s','t','r','i','n','g', 0,
      XREF, 0, 0, 0, 0,
      CSTRING, 0, 0, 0, 2, 'w', 0,
      XREF, 0, 0, 0, 1 };
    NSMutableArray	*large = [NSMutableArray array];
    id			result;
    unsigned		i;

    PASS_EXCEPTION(deserialize(string, sizeof(string)), NSRangeException,
      "a string longer than the data is rejected");

    result = deserialize(replaced, sizeof(replaced));
    PASS_EQUAL([result lastObject], @"replaced string",
      "a cross reference to a replaced value is safe");

    PASS_EXCEPTION(deserialize(dict, sizeof(dict)), NSRangeException,
      "a dictionary with more entries than the data is rejected");

    PASS_EXCEPTION(deserialize(array, sizeof(array)), NSRangeException,
      "an array with more items than the data is rejected");

    for (i = 0; i < 3000; i++)
      {
	[large addObject: [NSNumber numberWithInt: i]];
      }
    result = [NSDeserializer
      deserializePropertyListFromData:
	[NSSerializer serializePropertyList: large]
		    mutableContainers: NO];
    PASS_EQUAL(result, large, "a large array is deserialized");
  END_SET("NSDeserializer damaged data")
  return 0;
}
