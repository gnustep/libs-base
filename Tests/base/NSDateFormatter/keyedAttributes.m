#import <Foundation/Foundation.h>
#import "Testing.h"

/* Writes what macOS writes for a date formatter: its 10.0 format and
 * natural language flag, and its settings in NS.attributes.
 */
@interface	ArchivedDateFormatter : NSObject
{
  NSString	*format;
  BOOL		natural;
  NSDictionary	*attributes;
}
- (id) initWithFormat: (NSString*)f
	      natural: (BOOL)n
	   attributes: (NSDictionary*)a;
@end

@implementation	ArchivedDateFormatter
- (id) initWithFormat: (NSString*)f
	      natural: (BOOL)n
	   attributes: (NSDictionary*)a
{
  if (nil != (self = [super init]))
    {
      format = [f copy];
      natural = n;
      attributes = [a mutableCopy];
    }
  return self;
}
- (void) dealloc
{
  [format release];
  [attributes release];
  [super dealloc];
}
- (void) encodeWithCoder: (NSCoder*)coder
{
  [coder encodeObject: attributes forKey: @"NS.attributes"];
  [coder encodeObject: format forKey: @"NS.format"];
  [coder encodeBool: natural forKey: @"NS.natural"];
}
@end

/* Reads back what a date formatter wrote. */
@interface	WrittenDateFormatter : NSObject
{
@public
  NSDictionary	*attributes;
  NSString	*format;
}
@end

@implementation	WrittenDateFormatter
- (void) dealloc
{
  [attributes release];
  [format release];
  [super dealloc];
}
- (id) initWithCoder: (NSCoder*)coder
{
  attributes = [[coder decodeObjectForKey: @"NS.attributes"] retain];
  format = [[coder decodeObjectForKey: @"NS.format"] retain];
  return self;
}
@end

static WrittenDateFormatter *
written(NSData *data)
{
  NSKeyedUnarchiver	*unarchiver;
  id			o;

  unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
  [unarchiver setClass: [WrittenDateFormatter class]
	  forClassName: @"NSDateFormatter"];
  o = [[[unarchiver decodeObjectForKey: @"root"] retain] autorelease];
  [unarchiver release];
  return o;
}

static NSDateFormatter *
unarchived(NSString *format, BOOL natural, NSDictionary *attributes)
{
  ArchivedDateFormatter	*archived;
  NSKeyedArchiver	*archiver;
  NSMutableData		*data = [NSMutableData data];

  archived = [[[ArchivedDateFormatter alloc] initWithFormat: format
						    natural: natural
						 attributes: attributes]
    autorelease];
  archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData: data];
  [archiver setClassName: @"NSDateFormatter"
		forClass: [ArchivedDateFormatter class]];
  [archiver encodeObject: archived forKey: @"root"];
  [archiver finishEncoding];
  [archiver release];
  return [NSKeyedUnarchiver unarchiveObjectWithData: data];
}

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSDateFormatter	*fmt;
  NSDateFormatter	*back;
  WrittenDateFormatter	*w;
  NSData		*data;

  START_SET("NSDateFormatter keyed attributes")

    fmt = unarchived(@"M/d/yy, h:mm a", NO,
      [NSDictionary dictionaryWithObjectsAndKeys:
	[NSNumber numberWithInt: 1040], @"formatterBehavior",
	[NSNumber numberWithInt: 1], @"dateStyle",
	[NSNumber numberWithInt: 1], @"timeStyle",
	nil]);
    PASS([fmt isKindOfClass: [NSDateFormatter class]],
      "a date formatter is unarchived")
    PASS([fmt formatterBehavior] == NSDateFormatterBehavior10_4,
      "formatterBehavior is read from NS.attributes")
    PASS([fmt dateStyle] == NSDateFormatterShortStyle,
      "dateStyle is read from NS.attributes")
    PASS([fmt timeStyle] == NSDateFormatterShortStyle,
      "timeStyle is read from NS.attributes")

    fmt = unarchived(@"yyyy-MM-dd", YES,
      [NSDictionary dictionaryWithObjectsAndKeys:
	[NSNumber numberWithInt: 1040], @"formatterBehavior",
	@"yyyy-MM-dd", @"dateFormat",
	[NSNumber numberWithBool: YES], @"lenient",
	nil]);
    PASS([fmt formatterBehavior] == NSDateFormatterBehavior10_4,
      "a custom format keeps the 10.4 behavior")
    PASS_EQUAL([fmt dateFormat], @"yyyy-MM-dd",
      "dateFormat is read from NS.attributes")
    PASS([fmt isLenient], "lenient is read from NS.attributes")

    fmt = unarchived(@"%Y", YES,
      [NSDictionary dictionaryWithObjectsAndKeys:
	[NSNumber numberWithInt: 1000], @"formatterBehavior",
	@"%Y", @"dateFormat_10_0",
	nil]);
    PASS([fmt formatterBehavior] == NSDateFormatterBehavior10_0,
      "a 10.0 formatter keeps its behavior")
    PASS_EQUAL([fmt dateFormat], @"%Y", "NS.format is read")
    PASS([fmt allowsNaturalLanguage], "NS.natural is read")

    /* What a formatter writes is what macOS writes. */
    fmt = [[NSDateFormatter new] autorelease];
    [fmt setFormatterBehavior: NSDateFormatterBehavior10_4];
    [fmt setLocale: [[[NSLocale alloc] initWithLocaleIdentifier: @"en_US"]
      autorelease]];
    [fmt setDateStyle: NSDateFormatterShortStyle];
    [fmt setTimeStyle: NSDateFormatterShortStyle];
    data = [NSKeyedArchiver archivedDataWithRootObject: fmt];
    w = written(data);
    PASS_EQUAL([w->attributes objectForKey: @"formatterBehavior"],
      [NSNumber numberWithInt: 1040], "formatterBehavior is written")
    PASS_EQUAL([w->attributes objectForKey: @"dateStyle"],
      [NSNumber numberWithInt: 1], "dateStyle is written")
    PASS_EQUAL([w->attributes objectForKey: @"timeStyle"],
      [NSNumber numberWithInt: 1], "timeStyle is written")
    PASS([w->attributes objectForKey: @"dateFormat"] == nil,
      "the format the styles give is not written")
    PASS_EQUAL(w->format, [fmt dateFormat], "NS.format is the format in use")
    back = [NSKeyedUnarchiver unarchiveObjectWithData: data];
    PASS([back formatterBehavior] == NSDateFormatterBehavior10_4
      && [back dateStyle] == NSDateFormatterShortStyle
      && [back timeStyle] == NSDateFormatterShortStyle
      && [[[back locale] localeIdentifier] isEqual: @"en_US"],
      "the styles survive a keyed archive")

    fmt = [[NSDateFormatter new] autorelease];
    [fmt setFormatterBehavior: NSDateFormatterBehavior10_4];
    [fmt setDateFormat: @"yyyy-MM-dd"];
    data = [NSKeyedArchiver archivedDataWithRootObject: fmt];
    w = written(data);
    PASS_EQUAL([w->attributes objectForKey: @"dateFormat"], @"yyyy-MM-dd",
      "a format that was set is written")
    back = [NSKeyedUnarchiver unarchiveObjectWithData: data];
    PASS_EQUAL([back dateFormat], @"yyyy-MM-dd",
      "the format survives a keyed archive")

    fmt = [[[NSDateFormatter alloc] initWithDateFormat: @"%Y-%m"
				  allowNaturalLanguage: YES] autorelease];
    data = [NSKeyedArchiver archivedDataWithRootObject: fmt];
    w = written(data);
    PASS_EQUAL([w->attributes objectForKey: @"formatterBehavior"],
      [NSNumber numberWithInt: 1000], "a 10.0 formatter writes its behavior")
    PASS_EQUAL([w->attributes objectForKey: @"dateFormat_10_0"], @"%Y-%m",
      "a 10.0 formatter writes its format as macOS does")
    back = [NSKeyedUnarchiver unarchiveObjectWithData: data];
    PASS([back formatterBehavior] == NSDateFormatterBehavior10_0
      && [[back dateFormat] isEqual: @"%Y-%m"]
      && [back allowsNaturalLanguage],
      "a 10.0 formatter survives a keyed archive")

    /* macOS writes each setting that was set, whatever its value, and
     * forgets one set to nil.  A style forgets the format.
     */
    fmt = [[NSDateFormatter new] autorelease];
    [fmt setFormatterBehavior: NSDateFormatterBehavior10_4];
    w = written([NSKeyedArchiver archivedDataWithRootObject: fmt]);
    PASS_EQUAL([w->attributes allKeys],
      [NSArray arrayWithObject: @"formatterBehavior"],
      "a formatter with nothing set writes only its behavior")
    [fmt setLocale: [NSLocale currentLocale]];
    [fmt setTimeZone: [NSTimeZone defaultTimeZone]];
    [fmt setDateStyle: NSDateFormatterNoStyle];
    [fmt setLenient: NO];
    [fmt setAMSymbol: [fmt AMSymbol]];
    w = written([NSKeyedArchiver archivedDataWithRootObject: fmt]);
    PASS([w->attributes objectForKey: @"locale"] != nil
      && [w->attributes objectForKey: @"timeZone"] != nil
      && [w->attributes objectForKey: @"AMSymbol"] != nil
      && [[w->attributes objectForKey: @"dateStyle"] intValue] == 0
      && [w->attributes objectForKey: @"lenient"] != nil,
      "a setting set to the value in use is written")
    w = written([NSKeyedArchiver archivedDataWithRootObject:
      [[fmt copy] autorelease]]);
    PASS([w->attributes count] == 6, "a copy writes the same settings")
    [fmt setTimeZone: nil];
    [fmt setLocale: nil];
    w = written([NSKeyedArchiver archivedDataWithRootObject: fmt]);
    PASS([w->attributes objectForKey: @"locale"] == nil
      && [w->attributes objectForKey: @"timeZone"] == nil,
      "a setting set to nil is not written")

    fmt = [[NSDateFormatter new] autorelease];
    [fmt setFormatterBehavior: NSDateFormatterBehavior10_4];
    [fmt setDateFormat: @"yyyy"];
    [fmt setDateStyle: NSDateFormatterShortStyle];
    w = written([NSKeyedArchiver archivedDataWithRootObject: fmt]);
    PASS([w->attributes objectForKey: @"dateFormat"] == nil
      && [[w->attributes objectForKey: @"dateStyle"] intValue] == 1,
      "a style set after a format replaces it")
    [fmt setDateFormat: @"yyyy"];
    w = written([NSKeyedArchiver archivedDataWithRootObject: fmt]);
    PASS_EQUAL([w->attributes objectForKey: @"dateFormat"], @"yyyy",
      "a format set after a style is written with it")

  END_SET("NSDateFormatter keyed attributes")

  [arp release];
  return 0;
}
