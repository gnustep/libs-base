#include <Foundation/NSArray.h>
#include <Foundation/NSAutoreleasePool.h>
#include <Foundation/NSPredicate.h>
#include <Foundation/NSString.h>
#include <Foundation/NSUUID.h>
#include <string.h>
#include "Testing.h"

static BOOL
inByteOrder(NSArray *uuids)
{
  NSUInteger i;

  for (i = 1; i < [uuids count]; i++)
    {
      gsuuid_t a;
      gsuuid_t b;

      [[uuids objectAtIndex: i - 1] getUUIDBytes: a];
      [[uuids objectAtIndex: i] getUUIDBytes: b];
      if (memcmp(a, b, sizeof(gsuuid_t)) > 0)
        {
          return NO;
        }
    }
  return YES;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  gsuuid_t topBytes = {
    0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00,
    0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
  gsuuid_t highBytes = {
    0x7f, 0xff, 0xff, 0xff, 0xff, 0xff, 0x4f, 0xff,
    0xbf, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff };
  gsuuid_t lastBytes = {
    0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00,
    0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02 };
  gsuuid_t lowBytes = {
    0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00,
    0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01 };
  NSUUID *top = AUTORELEASE([[NSUUID alloc] initWithUUIDBytes: topBytes]);
  NSUUID *high = AUTORELEASE([[NSUUID alloc] initWithUUIDBytes: highBytes]);
  NSUUID *last = AUTORELEASE([[NSUUID alloc] initWithUUIDBytes: lastBytes]);
  NSUUID *low = AUTORELEASE([[NSUUID alloc] initWithUUIDBytes: lowBytes]);
  NSUUID *same = AUTORELEASE([[NSUUID alloc] initWithUUIDString: [low UUIDString]]);
  NSMutableArray *random = [NSMutableArray array];
  NSArray *sorted;
  NSPredicate *after;
  int i;

  PASS([low compare: same] == NSOrderedSame,
    "-compare: of equal UUIDs is NSOrderedSame");
  PASS([low compare: last] == NSOrderedAscending,
    "-compare: orders by the last byte when the rest are equal");
  PASS([last compare: low] == NSOrderedDescending,
    "-compare: is antisymmetric");
  PASS([high compare: top] == NSOrderedAscending,
    "-compare: compares bytes as unsigned");

  sorted = [[NSArray arrayWithObjects: top, last, high, low, nil]
    sortedArrayUsingSelector: @selector(compare:)];
  PASS_EQUAL(sorted, ([NSArray arrayWithObjects: low, last, high, top, nil]),
    "UUIDs sort by their bytes");

  after = [NSPredicate predicateWithFormat: @"SELF > %@", last];
  PASS_EQUAL([sorted filteredArrayUsingPredicate: after],
    ([NSArray arrayWithObjects: high, top, nil]),
    "a predicate compares UUIDs by their bytes");

  for (i = 0; i < 200; i++)
    {
      [random addObject: [NSUUID UUID]];
    }
  PASS(inByteOrder([random sortedArrayUsingSelector: @selector(compare:)]),
    "random UUIDs sort by their bytes");

  [arp release];
  return 0;
}
