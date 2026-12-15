#import <Foundation/Foundation.h>
#import "ObjectTesting.h"

/* Windows rpcndr.h defines small to be char which stops us using it as a
 * variable name, so we undefine it here.
 */
#ifdef	small
#undef	small
#endif

typedef struct {
  int a;
  float b;
  char *c;
} SmallStruct;

typedef struct {
  double d1;
  int i1;
  double d2;
  long l1;
} MixedStruct;

typedef struct {
  uintptr_t words[10];
} LargeStruct;

@interface Foo : NSObject
{
@public
  BOOL		a;
  NSInteger	b;
  NSString	*c;
  NSArray	*d;
  NSRect	rect;
  SmallStruct	small;
  MixedStruct	mixed;
  LargeStruct	large;
}
- (void) setA: (BOOL)v;
- (void) setB: (NSInteger)v;
- (void) setC: (NSString *)v;
- (NSRect) rect;
- (void) setRect: (NSRect)v;
- (SmallStruct) small;
- (void) setSmall: (SmallStruct)v;
- (MixedStruct) mixed;
- (void) setMixed: (MixedStruct)v;
- (LargeStruct) large;
- (void) setLarge: (LargeStruct)v;
@end

@implementation Foo
- (void) setA: (BOOL)v
{
  a = v;
}
- (void) setB: (NSInteger)v
{
  b = v;
}
- (void) setC: (NSString *)v
{
  c = v;
}
- (NSRect) rect
{
  return rect;
}
- (void) setRect: (NSRect)v
{
  rect = v;
}
- (SmallStruct) small
{
  return small;
}
- (void) setSmall: (SmallStruct)v
{
  small = v;
}
- (MixedStruct) mixed
{
  return mixed;
}
- (void) setMixed: (MixedStruct)v
{
  mixed = v;
}
- (LargeStruct) large
{
  return large;
}
- (void) setLarge: (LargeStruct)v
{
  large = v;
}
@end

@interface Observer : NSObject
{
  Foo		*object;
  NSString	*expectedKeyPath;
  NSInteger	receivedCalls;
  id		lastOldValue;
  id		lastNewValue;
}
- (NSString*) expectedKeyPath;
- (void) setExpectedKeyPath: (NSString*)s;
- (NSInteger) receivedCalls;
- (void) setReceivedCalls: (NSInteger)i;
- (id) lastOldValue;
- (id) lastNewValue;
@end

@implementation Observer

- (id)init
{
  self = [super init];
  if (self)
    {
      receivedCalls = 0;
    }
  return self;
}

static char observerContext;

- (void) startObserving: (Foo *)target
{
  object = target;
  [target addObserver: self
	   forKeyPath: @"a"
	      options: 0
	      context: &observerContext];
  [target addObserver: self
	   forKeyPath: @"b"
	      options: 0
	      context: &observerContext];
  [target addObserver: self
	   forKeyPath: @"c"
	      options: 0
	      context: &observerContext];
  [target addObserver: self forKeyPath: @"rect"
    options: NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
    context: &observerContext];
  [target addObserver: self forKeyPath: @"small"
    options: NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
    context: &observerContext];
  [target addObserver: self forKeyPath: @"mixed"
    options: NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
    context: &observerContext];
#if GS_USE_LIBFFI
  [target addObserver: self forKeyPath: @"large"
    options: NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
    context: &observerContext];
#endif
}

- (void) observeValueForKeyPath: (NSString *)keyPath
                       ofObject: (id)o
                         change: (NSDictionary *)change
                        context: (void *)context
{
  PASS(context == &observerContext, "context");
  PASS(o == self->object, "object");
  PASS([keyPath isEqualToString: [self expectedKeyPath]], "key path");
  ASSIGN(lastOldValue, [change objectForKey: NSKeyValueChangeOldKey]);
  ASSIGN(lastNewValue, [change objectForKey: NSKeyValueChangeNewKey]);
  [self setReceivedCalls: [self receivedCalls] + 1];
}

- (NSString*) expectedKeyPath
{
  return expectedKeyPath;
}
- (void) setExpectedKeyPath: (NSString*)s
{
  expectedKeyPath = s;
}
- (NSInteger) receivedCalls
{
  return receivedCalls;
}
- (void) setReceivedCalls: (NSInteger)i
{
  receivedCalls = i;
}
- (id) lastOldValue
{
  return lastOldValue;
}
- (id) lastNewValue
{
  return lastNewValue;
}

@end

int
main(int argc, char *argv[])
{
  ENTER_POOL

  Foo      *foo = [Foo new];
  Observer *obs = [Observer new];

  NSRect r1 = NSMakeRect(1.5, 2.5, 100.0, 200.0);
  NSRect r2 = NSMakeRect(10.25, 20.75, 300.5, 400.25);
  SmallStruct s1 = { 42, 3.14, "hello" };
  SmallStruct s2 = { -11, 6.28, "world" };
  MixedStruct m1 = { 3.14, 42, -9.5, 123456L };
  MixedStruct m2 = { 6.28, -99, 18.75, 654321L };

  [foo setRect: r1];
  [foo setMixed: m1];
  [foo setSmall: s1];

  [obs startObserving: foo];

  [obs setExpectedKeyPath: @"a"];
  [foo setA: YES];
  PASS([obs receivedCalls] == 1, "received calls")

  [obs setExpectedKeyPath: @"b"];
  [foo setB: 1];
  PASS([obs receivedCalls] == 2, "received calls")

  [obs setExpectedKeyPath: @"c"];
  [foo setC: @"henlo"];
  PASS([obs receivedCalls] == 3, "received calls")

  [obs setExpectedKeyPath: @"rect"];
  [foo setRect: r2];
  PASS([obs receivedCalls] == 4, "received calls for NSRect")
  PASS(NSEqualRects(foo->rect, r2), "NSRect value updated accurately")
  {
    NSRect oldRect = NSZeroRect;
    NSRect newRect = NSZeroRect;
    [[obs lastOldValue] getValue: &oldRect];
    [[obs lastNewValue] getValue: &newRect];
    PASS(NSEqualRects(oldRect, r1) && NSEqualRects(newRect, r2),
      "NSRect old and new KVO change values match")
  }

  [obs setExpectedKeyPath: @"small"];
  [foo setSmall: s2];
  PASS([obs receivedCalls] == 5, "received calls for SmallStruct")
  PASS(foo->small.a == s2.a && foo->small.b == s2.b
    && strcmp(foo->small.c, s2.c) == 0,
    "SmallStruct value updated without ABI corruption")
  {
    SmallStruct oldSmall;
    SmallStruct newSmall;
    [[obs lastOldValue] getValue: &oldSmall];
    [[obs lastNewValue] getValue: &newSmall];
    PASS(oldSmall.a == s1.a && oldSmall.b == s1.b
      && strcmp(oldSmall.c, s1.c) == 0,
      "SmallStruct old and new KVO change values match")
  }

  [obs setExpectedKeyPath: @"mixed"];
  [foo setMixed: m2];
  PASS([obs receivedCalls] == 6, "received calls for MixedStruct")
  PASS(foo->mixed.d1 == m2.d1 && foo->mixed.i1 == m2.i1
    && foo->mixed.d2 == m2.d2 && foo->mixed.l1 == m2.l1,
    "MixedStruct value updated without ABI corruption")
  {
    MixedStruct oldMixed;
    MixedStruct newMixed;
    [[obs lastOldValue] getValue: &oldMixed];
    [[obs lastNewValue] getValue: &newMixed];
    PASS(oldMixed.i1 == m1.i1 && oldMixed.d2 == m1.d2
      && newMixed.i1 == m2.i1 && newMixed.d2 == m2.d2,
      "MixedStruct old and new KVO change values match")
  }

#if GS_USE_LIBFFI
  {
    LargeStruct l1;
    LargeStruct l2;
    LargeStruct newLarge;
    NSUInteger i;

    for (i = 0; i < 10; i++)
      {
        l1.words[i] = (uintptr_t)(i + 1);
        l2.words[i] = (uintptr_t)((i + 1) * 100);
      }

    [foo setLarge: l1];
    [obs setExpectedKeyPath: @"large"];
    [foo setLarge: l2];
    PASS([obs receivedCalls] == 7, "received calls for LargeStruct (>6 words)")
    [[obs lastNewValue] getValue: &newLarge];
    PASS(foo->large.words[0] == 100 && foo->large.words[9] == 1000
      && newLarge.words[0] == 100 && newLarge.words[9] == 1000,
      "LargeStruct value updated accurately via libffi")
  }
#endif
  LEAVE_POOL

  return 0;
}

