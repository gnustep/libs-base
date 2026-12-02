#import "ObjectTesting.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSException.h>
#import <Foundation/NSKeyValueCoding.h>
#import <Foundation/NSSortDescriptor.h>
#import <Foundation/NSString.h>

static int	live = 0;
static int	stringsFreed = 0;
static Class	stringClass;
static IMP	stringDealloc;

static void
countingDealloc(id self, SEL _cmd)
{
  if (object_getClass(self) == stringClass)
    {
      stringsFreed++;
    }
  ((void (*)(id, SEL))stringDealloc)(self, _cmd);
}

@interface RVItem : NSObject
@end
@implementation RVItem
- (id) init
{
  live++;
  return [super init];
}
- (void) dealloc
{
  live--;
  [super dealloc];
}
- (id) me
{
  return self;
}
@end

@interface RVFailing : RVItem
@end
@implementation RVFailing
- (id) me
{
  [NSException raise: NSGenericException format: @"me"];
  return nil;
}
- (NSString*) description
{
  [NSException raise: NSGenericException format: @"description"];
  return nil;
}
@end

static BOOL
raises(int which)
{
  NSAutoreleasePool	*p = [NSAutoreleasePool new];
  NSMutableArray	*items = [NSMutableArray array];
  NSArray		*byMe;
  BOOL			raised = NO;
  int			i;

  for (i = 0; i < 3; i++)
    {
      [items addObject: AUTORELEASE([RVItem new])];
    }
  [items addObject: AUTORELEASE([RVFailing new])];
  byMe = [NSArray arrayWithObject:
    [NSSortDescriptor sortDescriptorWithKey: @"me" ascending: YES]];
  NS_DURING
    {
      switch (which)
	{
	  case 0: [items valueForKey: @"me"]; break;
	  case 1: [items sortedArrayUsingDescriptors: byMe]; break;
	  default: [items componentsJoinedByString: @","]; break;
	}
    }
  NS_HANDLER
    {
      raised = YES;
    }
  NS_ENDHANDLER
  [p release];
  return raised;
}

int main()
{
  START_SET("NSAutoreleasePool return values and exceptions")
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  SEL			sel = @selector(dealloc);
  Method		m;
  int			before;

  stringClass = [[[NSMutableString new] autorelease] class];
  m = class_getInstanceMethod(stringClass, sel);
  stringDealloc = method_getImplementation(m);
  if (class_addMethod(stringClass, sel, (IMP)countingDealloc,
    method_getTypeEncoding(m)) == NO)
    {
      method_setImplementation(m, (IMP)countingDealloc);
    }

  PASS(raises(0) && live == 0,
    "-valueForKey: frees its result when an element raises")
  PASS(raises(1) && live == 0,
    "-sortedArrayUsingDescriptors: frees its result when a comparison raises")
  before = stringsFreed;
  PASS(raises(2) && stringsFreed > before,
    "-componentsJoinedByString: frees its result when a description raises")

  [arp release];
  END_SET("NSAutoreleasePool return values and exceptions")
  return 0;
}
