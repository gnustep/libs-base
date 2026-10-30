/* A binary property list of many small dictionaries, as a keyed archive of
   a large object graph is, is written in time proportional to them: each
   was compared with nearly every other (an NSDictionary's -hash is its
   count), so 20000 took minutes.  What is written reads back the same. */
#import "Testing.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSPropertyList.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSMutableArray	*objects = [NSMutableArray array];
  NSDictionary		*shared = [NSDictionary dictionaryWithObject: @"x"
							      forKey: @"y"];
  NSDictionary		*plist;
  NSData		*data;
  id			read;
  NSDate		*start;
  NSTimeInterval	took;
  int			i;

  for (i = 0; i < 20000; i++)
    {
      [objects addObject: [NSDictionary dictionaryWithObjectsAndKeys:
	[NSNumber numberWithInt: i % 7], @"$class",
	[NSString stringWithFormat: @"name %d", i], @"name",
	nil]];
    }
  /* The same dictionary twice, and equal strings, still written once. */
  [objects addObject: shared];
  [objects addObject: shared];
  plist = [NSDictionary dictionaryWithObject: objects forKey: @"$objects"];

  start = [NSDate date];
  data = [NSPropertyListSerialization dataWithPropertyList: plist
    format: NSPropertyListBinaryFormat_v1_0 options: 0 error: NULL];
  took = -[start timeIntervalSinceNow];
  PASS(data != nil, "20000 small dictionaries written")
  PASS(took < 10.0, "in under ten seconds (%g)", took)

  read = [NSPropertyListSerialization propertyListWithData: data
    options: NSPropertyListImmutable format: NULL error: NULL];
  PASS([read isEqual: plist], "read back the same")

  [arp release];
  return 0;
}
