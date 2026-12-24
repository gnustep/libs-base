/** NSCalendar.m

   Copyright (C) 2010 Free Software Foundation, Inc.

   Written by: Stefan Bidigaray
   Date: December, 2010

   This library is free software; you can redistribute it and/or
   modify it under the terms of the GNU Lesser General Public
   License as published by the Free Software Foundation; either
   version 2 of the License, or (at your option) any later version.

   This library is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
   Lesser General Public License for more details.

   You should have received a copy of the GNU Lesser General Public
   License along with this library; see the file COPYING.LIB.
   If not, see <http://www.gnu.org/licenses/> or write to the
   Free Software Foundation, 31 Milk Street #960789 Boston, MA 02196 USA.
*/

#import "common.h"
#import "Foundation/NSCalendar.h"
#import "Foundation/NSCoder.h"
#import "Foundation/NSDate.h"
#import "Foundation/NSDictionary.h"
#import "Foundation/NSException.h"
#import "Foundation/NSLocale.h"
#import "Foundation/NSLock.h"
#import "Foundation/NSNotification.h"
#import "Foundation/NSSet.h"
#import "Foundation/NSString.h"
#import "Foundation/NSTimeZone.h"
#import "Foundation/NSUserDefaults.h"

#if defined(HAVE_UNICODE_UCAL_H)
#define id ucal_id
#include <unicode/ucal.h>
#include <unicode/uvernum.h>
#undef id
#elif defined(HAVE_ICU_H)
#include <icu.h>
#endif


#if GS_USE_ICU == 1
static UCalendarDateFields _NSCalendarUnitToDateField(NSCalendarUnit unit)
{
  if (unit & NSCalendarUnitEra)
    return UCAL_ERA;
  if (unit & NSCalendarUnitYear)
    return UCAL_YEAR;
  if (unit & NSCalendarUnitMonth)
    return UCAL_MONTH;
  if (unit & NSCalendarUnitDay)
    return UCAL_DAY_OF_MONTH;
  if (unit & NSCalendarUnitHour)
    return UCAL_HOUR_OF_DAY;
  if (unit & NSCalendarUnitMinute)
    return UCAL_MINUTE;
  if (unit & NSCalendarUnitSecond)
    return UCAL_SECOND;
  if (unit & NSCalendarUnitWeekOfYear)
    return UCAL_WEEK_OF_YEAR;
  if (unit & NSCalendarUnitWeekday)
    return UCAL_DAY_OF_WEEK;
  if (unit & NSCalendarUnitWeekdayOrdinal)
    return UCAL_DAY_OF_WEEK_IN_MONTH;
  return (UCalendarDateFields)-1;
}

/* The ICU field whose range a smaller unit spans within a larger unit, or -1
 * when the pair is not a supported containment.  The larger unit selects the
 * field for the ambiguous day/week cases (a day is UCAL_DATE within a month
 * but UCAL_DAY_OF_YEAR within a year). */
static UCalendarDateFields
_NSRangeOfUnitField(NSCalendarUnit smaller, NSCalendarUnit larger)
{
  switch (smaller)
    {
      case NSCalendarUnitSecond:
        if (larger & (NSCalendarUnitMinute | NSCalendarUnitHour
          | NSCalendarUnitDay | NSCalendarUnitWeekday
          | NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
          | NSCalendarUnitMonth | NSCalendarUnitYear | NSCalendarUnitEra))
          return UCAL_SECOND;
        break;
      case NSCalendarUnitMinute:
        if (larger & (NSCalendarUnitHour | NSCalendarUnitDay
          | NSCalendarUnitWeekday | NSCalendarUnitWeekOfMonth
          | NSCalendarUnitWeekOfYear | NSCalendarUnitMonth
          | NSCalendarUnitYear | NSCalendarUnitEra))
          return UCAL_MINUTE;
        break;
      case NSCalendarUnitHour:
        if (larger & (NSCalendarUnitDay | NSCalendarUnitWeekday
          | NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
          | NSCalendarUnitMonth | NSCalendarUnitYear | NSCalendarUnitEra))
          return UCAL_HOUR_OF_DAY;
        break;
      case NSCalendarUnitDay:
        if (larger & NSCalendarUnitMonth)
          return UCAL_DAY_OF_MONTH;
        if (larger & NSCalendarUnitYear)
          return UCAL_DAY_OF_YEAR;
        break;
      case NSCalendarUnitWeekday:
        if (larger & (NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
          | NSCalendarUnitMonth | NSCalendarUnitYear))
          return UCAL_DAY_OF_WEEK;
        break;
      case NSCalendarUnitWeekOfMonth:
        if (larger & NSCalendarUnitMonth)
          return UCAL_WEEK_OF_MONTH;
        break;
      case NSCalendarUnitWeekOfYear:
        if (larger & NSCalendarUnitYear)
          return UCAL_WEEK_OF_YEAR;
        break;
      case NSCalendarUnitMonth:
        if (larger & (NSCalendarUnitYear | NSCalendarUnitEra))
          return UCAL_MONTH;
        break;
      default:
        break;
    }
  return (UCalendarDateFields)-1;
}
#endif /* GS_USE_ICU */

typedef struct {
  NSString      *identifier;
  NSString      *localeID;
  NSTimeZone    *tz;
  void          *cal;
  NSInteger     firstWeekday;
  NSInteger     minimumDaysInFirstWeek;
} Calendar;
#define my ((Calendar*)_NSCalendarInternal)

@interface NSCalendar (PrivateMethods)
- (void*) _openCalendarFor: (NSTimeZone*)timeZone;
- (void) _resetCalendar;
- (void*) _UCalendar;
- (NSString*) _localeIDWithLocale: (NSLocale*)locale;
- (NSString*) _localeIdentifier;
- (void) _setLocaleIdentifier: (NSString*)identifier;
@end

static NSCalendar *autoupdatingCalendar = nil;
static NSRecursiveLock *classLock = nil;
static NSSet *knownIdentifiers = nil;

#define TZ_NAME_LENGTH 1024
#define SECOND_TO_MILLI 1000.0
#define MILLI_TO_NANO 1000000

#if GS_USE_ICU == 1
static inline UDate
_udate(NSDate *date)
{
  return (UDate)floor([date timeIntervalSince1970] * SECOND_TO_MILLI);
}

static NSInteger
_nanosecond(NSDate *date)
{
  NSTimeInterval	t = [date timeIntervalSinceReferenceDate];

  return (NSInteger)((t - floor(t)) * 1000000000.0);
}

static NSDateComponents *
_components(UCalendar *cal, NSUInteger unitFlags, NSDate *date,
  NSCalendar *calendar, NSTimeZone *tz)
{
  NSDateComponents *comps;
  UErrorCode err = U_ZERO_ERROR;

  ucal_setMillis(cal, _udate(date), &err);
  if (U_FAILURE(err))
    {
      return nil;
    }

  comps = [[NSDateComponents alloc] init];
  if (unitFlags & NSCalendarUnitEra)
    {
      [comps setEra: ucal_get(cal, UCAL_ERA, &err)];
    }
  if (unitFlags & NSCalendarUnitYear)
    {
      [comps setYear: ucal_get(cal, UCAL_YEAR, &err)];
    }
  if (unitFlags & NSCalendarUnitMonth)
    {
      [comps setMonth: ucal_get(cal, UCAL_MONTH, &err) + 1];
      [comps setLeapMonth: ucal_get(cal, UCAL_IS_LEAP_MONTH, &err) != 0];
    }
  if (unitFlags & NSCalendarUnitDay)
    {
      [comps setDay: ucal_get(cal, UCAL_DAY_OF_MONTH, &err)];
    }
  if (unitFlags & NSCalendarUnitHour)
    {
      [comps setHour: ucal_get(cal, UCAL_HOUR_OF_DAY, &err)];
    }
  if (unitFlags & NSCalendarUnitMinute)
    {
      [comps setMinute: ucal_get(cal, UCAL_MINUTE, &err)];
    }
  if (unitFlags & NSCalendarUnitSecond)
    {
      [comps setSecond: ucal_get(cal, UCAL_SECOND, &err)];
    }
  if (unitFlags & (NSWeekCalendarUnit | NSCalendarUnitWeekOfYear))
    {
      [comps setWeek: ucal_get(cal, UCAL_WEEK_OF_YEAR, &err)];
    }
  if (unitFlags & NSCalendarUnitWeekday)
    {
      [comps setWeekday: ucal_get(cal, UCAL_DAY_OF_WEEK, &err)];
    }
  if (unitFlags & NSCalendarUnitWeekdayOrdinal)
    {
      [comps setWeekdayOrdinal:
               ucal_get(cal, UCAL_DAY_OF_WEEK_IN_MONTH, &err)];
    }
  if (unitFlags & NSCalendarUnitQuarter)
    {
      [comps setQuarter: (ucal_get(cal, UCAL_MONTH, &err) + 3) / 3];
    }
  if (unitFlags & NSCalendarUnitWeekOfMonth)
    {
      [comps setWeekOfMonth: ucal_get(cal, UCAL_WEEK_OF_MONTH, &err)];
    }
  if (unitFlags & NSCalendarUnitYearForWeekOfYear)
    {
      [comps setYearForWeekOfYear: ucal_get(cal, UCAL_YEAR_WOY, &err)];
    }
  if (unitFlags & NSCalendarUnitNanosecond)
    {
      [comps setNanosecond: _nanosecond(date)];
    }
  if (unitFlags & NSCalendarUnitCalendar)
    {
      [comps setCalendar: calendar];
    }
  if (unitFlags & NSCalendarUnitTimeZone)
    {
      [comps setTimeZone: tz];
    }
  if (U_FAILURE(err))
    {
      RELEASE(comps);
      return nil;
    }
  return AUTORELEASE(comps);
}

/* The fields of one day. */
typedef struct {
  int32_t	jd;
  int32_t	era;
  int32_t	year;
  int32_t	month;		/* 1-based */
  int32_t	day;
  int32_t	weekday;
  int32_t	weekdayOrdinal;
  int32_t	weekOfMonth;
  int32_t	weekOfYear;
  int32_t	yearForWeekOfYear;
  int32_t	dayOfYear;
  int32_t	monthLength;
  int32_t	yearLength;
} GSDay;

static void
_day(UCalendar *cal, int32_t jd, GSDay *d)
{
  UErrorCode err = U_ZERO_ERROR;

  ucal_clear(cal);
  ucal_set(cal, UCAL_JULIAN_DAY, jd);
  d->jd = jd;
  d->era = ucal_get(cal, UCAL_ERA, &err);
  d->year = ucal_get(cal, UCAL_YEAR, &err);
  d->month = ucal_get(cal, UCAL_MONTH, &err) + 1;
  d->day = ucal_get(cal, UCAL_DAY_OF_MONTH, &err);
  d->weekday = ucal_get(cal, UCAL_DAY_OF_WEEK, &err);
  d->weekdayOrdinal = ucal_get(cal, UCAL_DAY_OF_WEEK_IN_MONTH, &err);
  d->weekOfMonth = ucal_get(cal, UCAL_WEEK_OF_MONTH, &err);
  d->weekOfYear = ucal_get(cal, UCAL_WEEK_OF_YEAR, &err);
  d->yearForWeekOfYear = ucal_get(cal, UCAL_YEAR_WOY, &err);
  d->dayOfYear = ucal_get(cal, UCAL_DAY_OF_YEAR, &err);
  d->monthLength = ucal_getLimit(cal, UCAL_DAY_OF_MONTH,
    UCAL_ACTUAL_MAXIMUM, &err);
  d->yearLength = ucal_getLimit(cal, UCAL_DAY_OF_YEAR,
    UCAL_ACTUAL_MAXIMUM, &err);
}

/* The local day containing a moment, as a Julian day number. */
static int32_t
_julianDay(UCalendar *cal, UDate udate)
{
  UErrorCode err = U_ZERO_ERROR;

  ucal_setMillis(cal, udate, &err);
  return ucal_get(cal, UCAL_JULIAN_DAY, &err);
}

/* The wall time h:m:s on day jd; *exists says whether the clock shows it. */
static UDate
_wallTime(UCalendar *cal, int32_t jd, int32_t h, int32_t m, int32_t s,
  UCalendarWallTimeOption skipped, UCalendarWallTimeOption repeated,
  BOOL *exists)
{
  UErrorCode	err = U_ZERO_ERROR;
  UDate		udate;

  ucal_setAttribute(cal, UCAL_SKIPPED_WALL_TIME, skipped);
  ucal_setAttribute(cal, UCAL_REPEATED_WALL_TIME, repeated);
  ucal_clear(cal);
  ucal_set(cal, UCAL_JULIAN_DAY, jd);
  ucal_set(cal, UCAL_HOUR_OF_DAY, h);
  ucal_set(cal, UCAL_MINUTE, m);
  ucal_set(cal, UCAL_SECOND, s);
  udate = ucal_getMillis(cal, &err);
  ucal_setAttribute(cal, UCAL_SKIPPED_WALL_TIME, UCAL_WALLTIME_LAST);
  ucal_setAttribute(cal, UCAL_REPEATED_WALL_TIME, UCAL_WALLTIME_FIRST);
  if (exists != NULL)
    {
      ucal_setMillis(cal, udate, &err);
      *exists = (ucal_get(cal, UCAL_JULIAN_DAY, &err) == jd
        && ucal_get(cal, UCAL_HOUR_OF_DAY, &err) == h
        && ucal_get(cal, UCAL_MINUTE, &err) == m
        && ucal_get(cal, UCAL_SECOND, &err) == s);
    }
  return udate;
}

/* The first moment of day jd, which need not be midnight. */
static UDate
_startOfDay(UCalendar *cal, int32_t jd)
{
  return _wallTime(cal, jd, 0, 0, 0,
    UCAL_WALLTIME_LAST, UCAL_WALLTIME_FIRST, NULL);
}

/* The first day of the unit containing d, and the first day after it. */
static BOOL
_unitDays(UCalendar *cal, NSCalendarUnit unit, const GSDay *d,
  int32_t firstWeekday, int32_t *first, int32_t *next)
{
  GSDay		o;
  int		i;

  switch (unit)
    {
      case NSCalendarUnitDay:
      case NSCalendarUnitWeekday:
      case NSCalendarUnitWeekdayOrdinal:
        *first = d->jd;
        *next = d->jd + 1;
        return YES;
      case NSCalendarUnitWeekOfYear:
      case NSCalendarUnitWeekOfMonth:
        *first = d->jd - (d->weekday - firstWeekday + 7) % 7;
        *next = *first + 7;
        return YES;
      case NSCalendarUnitMonth:
        *first = d->jd - d->day + 1;
        *next = *first + d->monthLength;
        return YES;
      case NSCalendarUnitQuarter:
        *first = d->jd - d->day + 1;
        for (i = (d->month - 1) % 3; i > 0; i--)
          {
            _day(cal, *first - 1, &o);
            *first -= o.monthLength;
          }
        *next = *first;
        for (i = 0; i < 3; i++)
          {
            _day(cal, *next, &o);
            *next += o.monthLength;
          }
        return YES;
      case NSCalendarUnitYear:
        *first = d->jd - d->dayOfYear + 1;
        *next = *first + d->yearLength;
        return YES;
      case NSCalendarUnitYearForWeekOfYear:
        *first = d->jd - (d->weekday - firstWeekday + 7) % 7
          - 7 * (d->weekOfYear - 1);
        *next = *first + 7 * 52;
        _day(cal, *next, &o);
        if (o.yearForWeekOfYear == d->yearForWeekOfYear)
          {
            *next += 7;
          }
        return YES;
      default:
        return NO;
    }
}
#endif /* GS_USE_ICU */

@implementation NSCalendar (PrivateMethods)

#if GS_USE_ICU == 1
- (void*) _openCalendarFor: (NSTimeZone*)timeZone
{
  NSString *tzName;
  NSUInteger tzLen;
  unichar cTzId[TZ_NAME_LENGTH];
  const char *cLocaleId;
  UErrorCode err = U_ZERO_ERROR;
  UCalendarType type;
  UCalendar *cal;

  cLocaleId = [my->localeID UTF8String];
  tzName = [timeZone name];
  tzLen = [tzName length];
  if (tzLen > TZ_NAME_LENGTH)
    {
      tzLen = TZ_NAME_LENGTH;
    }
  [tzName getCharacters: cTzId range: NSMakeRange(0, tzLen)];

  if ([NSGregorianCalendar isEqualToString: my->identifier])
    {
      type = UCAL_GREGORIAN;
    }
  else
    {
#ifndef	UCAL_DEFAULT
/*
 * Older versions of ICU used UCAL_TRADITIONAL rather than UCAL_DEFAULT
 * so if one is not available we use the other.
 */
      type = UCAL_TRADITIONAL;
#else
      type = UCAL_DEFAULT;
#endif
      // We do not need to call uloc_setKeywordValue() here to set the calendar on the locale
      // as the calendar is already encoded in the locale id by _localeIDWithLocale:.
    }

  cal = ucal_open((const UChar*)cTzId, tzLen, cLocaleId, type, &err);
  if (U_FAILURE(err))
    {
      return NULL;
    }
  ucal_setAttribute(cal, UCAL_REPEATED_WALL_TIME, UCAL_WALLTIME_FIRST);
  if (NSNotFound != my->firstWeekday)
    {
      ucal_setAttribute(cal, UCAL_FIRST_DAY_OF_WEEK,
        (int32_t)my->firstWeekday);
    }
  if (NSNotFound != my->minimumDaysInFirstWeek)
    {
      ucal_setAttribute(cal, UCAL_MINIMAL_DAYS_IN_FIRST_WEEK,
        (int32_t)my->minimumDaysInFirstWeek);
    }
  return cal;
}
#endif

- (void) _resetCalendar
{
#if GS_USE_ICU == 1
  if (my->cal != NULL)
    {
      ucal_close(my->cal);
    }

  my->cal = [self _openCalendarFor: my->tz];

  if (NSNotFound == my->firstWeekday)
    {
      my->firstWeekday
        = ucal_getAttribute(my->cal, UCAL_FIRST_DAY_OF_WEEK);
    }
  else
    {
      ucal_setAttribute(my->cal, UCAL_FIRST_DAY_OF_WEEK,
        (int32_t)my->firstWeekday);
    }

  if (NSNotFound == my->minimumDaysInFirstWeek)
    {
      my->minimumDaysInFirstWeek
        = ucal_getAttribute(my->cal, UCAL_MINIMAL_DAYS_IN_FIRST_WEEK);
    }
  else
    {
      ucal_setAttribute(my->cal, UCAL_MINIMAL_DAYS_IN_FIRST_WEEK,
        (int32_t)my->minimumDaysInFirstWeek);
    }
#endif
}

- (void*) _UCalendar
{
  return my->cal;
}

- (NSString*) _localeIDWithLocale: (NSLocale*)locale
{
  NSString *result;
  NSString *localeId;
  NSMutableDictionary *tmpDict;

  localeId = [locale localeIdentifier];
  if (my->identifier)
    {
      tmpDict = [[NSLocale componentsFromLocaleIdentifier: localeId]
                  mutableCopyWithZone: NULL];
      [tmpDict removeObjectForKey: NSLocaleCalendar];
      [tmpDict setObject: my->identifier forKey: NSLocaleCalendarIdentifier];
      result = [NSLocale localeIdentifierFromComponents: tmpDict];
      RELEASE(tmpDict);
    }
  else
    {
      result = localeId;
    }

  return result;
}

- (NSString*) _localeIdentifier
{
  return my->localeID;
}

- (void) _setLocaleIdentifier: (NSString*) identifier
{
  if ([identifier isEqualToString: my->localeID])
    {
      return;
    }

  ASSIGN(my->localeID, identifier);
  [self _resetCalendar];
}

- (void) _defaultsDidChange: (NSNotification*)n
{
  NSUserDefaults *defs;
  NSString *locale;
  NSString *calendar;
  NSString *tz;

  defs = [NSUserDefaults standardUserDefaults];
  locale = [defs stringForKey: @"Locale"];
  calendar = [defs stringForKey: @"Calendar"];
  tz = [defs stringForKey: @"Local Time Zone"];

  [classLock lock];
  if ([locale isEqual: my->localeID] == NO
    || [calendar isEqual: my->identifier] == NO
    || [tz isEqual: [my->tz name]] == NO)
    {
#if GS_USE_ICU == 1
      ucal_close(my->cal);
#endif

      ASSIGN(my->localeID, locale);
      ASSIGN(my->identifier, calendar);
      RELEASE(my->tz);
      my->tz = [[NSTimeZone alloc] initWithName: tz];

      [self _resetCalendar];
    }
  [classLock unlock];
}
@end

@implementation NSCalendar

+ (void) initialize
{
  if (self == [NSCalendar class])
    {
#if GS_USE_ICU == 1
      UErrorCode	err = U_ZERO_ERROR;
      UEnumeration	*types;
      NSMutableSet	*known = [NSMutableSet set];
      const char	*type;

      types = ucal_getKeywordValuesForLocale("calendar", "", 0, &err);
      while (U_SUCCESS(err)
        && (type = uenum_next(types, NULL, &err)) != NULL)
        {
          [known addObject: [NSString stringWithUTF8String: type]];
        }
      uenum_close(types);
      knownIdentifiers = [known copy];
#endif
      classLock = [NSRecursiveLock new];
    }
}

+ (NSCalendar*) currentCalendar
{
  NSCalendar *result;
  NSString *identifier;

  // This identifier may be nil 
  identifier = [[NSLocale currentLocale] objectForKey: NSLocaleCalendarIdentifier];
  result = [[NSCalendar alloc] initWithCalendarIdentifier: identifier];

  return AUTORELEASE(result);
}

+ (NSCalendar*) autoupdatingCurrentCalendar
{
  [classLock lock];
  if (nil == autoupdatingCalendar)
    {
      autoupdatingCalendar = [[self currentCalendar] copy];
      [[NSNotificationCenter defaultCenter]
        addObserver: autoupdatingCalendar
        selector: @selector(_defaultsDidChange:)
        name: NSUserDefaultsDidChangeNotification
        object: nil];
    }

  [classLock unlock];
  return autoupdatingCalendar;
}


+ (id) calendarWithIdentifier: (NSString*)identifier
{
  return AUTORELEASE([[self alloc] initWithCalendarIdentifier: identifier]);
}

- (id) init
{
  return [self initWithCalendarIdentifier: nil];
}

- (id) initWithCalendarIdentifier: (NSString*)identifier
{
  NSAssert(0 == _NSCalendarInternal, NSInvalidArgumentException);
  if (identifier != nil && knownIdentifiers != nil
    && [knownIdentifiers containsObject: identifier] == NO)
    {
      DESTROY(self);
      return nil;
    }
  _NSCalendarInternal = NSZoneCalloc([self zone], sizeof(Calendar), 1);

  my->firstWeekday = NSNotFound;
  my->minimumDaysInFirstWeek = NSNotFound;
  ASSIGN(my->identifier, identifier);
  ASSIGN(my->tz, [NSTimeZone defaultTimeZone]);
  [self setLocale: [NSLocale currentLocale]];

  return self;
}

- (void) dealloc
{
  if (0 != _NSCalendarInternal)
    {
#if GS_USE_ICU == 1
      ucal_close (my->cal);
#endif
      RELEASE(my->identifier);
      RELEASE(my->localeID);
      RELEASE(my->tz);
      NSZoneFree([self zone], _NSCalendarInternal);
    }
  [super dealloc];
}

- (NSString*) calendarIdentifier
{
  return my->identifier;
}

- (NSInteger) component: (NSCalendarUnit)unit 
               fromDate: (NSDate*)date
{
  NSDateComponents *comps = [self components: unit
                                    fromDate: date];
  NSInteger val = 0;

  switch (unit)
    {
    case NSCalendarUnitEra:
      val = [comps era];
      break;
    case NSCalendarUnitYear:
      val = [comps year];
      break;
    case NSCalendarUnitMonth:
      val = [comps month];
      break;
    case NSCalendarUnitDay:
      val = [comps day];
      break;
    case NSCalendarUnitHour:
      val = [comps hour];
      break;
    case NSCalendarUnitMinute:
      val = [comps minute];
      break;
    case NSCalendarUnitSecond:
      val = [comps second];
      break;
    case NSCalendarUnitWeekday:
      val = [comps weekday];
      break;
    case NSCalendarUnitWeekdayOrdinal:
      val = [comps weekdayOrdinal];
      break;
    case NSCalendarUnitQuarter:
      val = [comps quarter];
      break;
    case NSCalendarUnitWeekOfMonth: 
      val = [comps weekOfMonth];
      break;
    case NSCalendarUnitWeekOfYear: 
      val = [comps weekOfYear];
      break;
    case NSCalendarUnitYearForWeekOfYear:
      val = [comps yearForWeekOfYear];
      break;
    case NSCalendarUnitNanosecond:
      val = [comps nanosecond];
      break;
    case NSCalendarUnitCalendar:
    case NSCalendarUnitTimeZone:
      // in these cases do nothing since they are undefined.
      break;
    }

  return val;
}

- (NSDateComponents*) components: (NSUInteger) unitFlags
                         fromDate: (NSDate*) date
{
#if GS_USE_ICU == 1
  return _components(my->cal, unitFlags, date, self, my->tz);
#else
  return nil;
#endif
}

/*
 * Convenience macro for field extraction.
 * TODO: We need to implement NSWrapCalendarComponents,
 * but it is unclear how that actually works.
 */
#define COMPONENT_DIFF( \
  cal, units, components, toDate, nsunit, setSel, uunit, err) \
do \
  { \
    if (nsunit == (units & nsunit)) \
      { \
        int32_t uunit ## Diff \
          = ucal_getFieldDifference(cal, toDate, uunit, &err); \
        if (U_FAILURE(err)) \
          { \
            RELEASE(components); \
            return nil; \
          } \
        [components setSel uunit ## Diff]; \
      } \
  } while (0)


- (NSDateComponents*) components: (NSUInteger) unitFlags
                         fromDate: (NSDate*) startingDate
                           toDate: (NSDate*) resultDate
                          options: (NSUInteger) opts
{
#if GS_USE_ICU == 1 && (U_ICU_VERSION_MAJOR_NUM > 4 \
  || (U_ICU_VERSION_MAJOR_NUM == 4 && U_ICU_VERSION_MINOR_NUM >= 8) \
  || defined(HAVE_ICU_H))

  NSDateComponents *comps = nil;
  UErrorCode err = U_ZERO_ERROR;
  UDate udateFrom = (UDate)floor([startingDate timeIntervalSince1970] * SECOND_TO_MILLI);
  UDate udateTo = (UDate)floor([resultDate timeIntervalSince1970] * SECOND_TO_MILLI);

  ucal_setMillis(my->cal, udateFrom, &err);
  if (U_FAILURE(err))
    {
      return nil;
    }
  comps = [[NSDateComponents alloc] init];
  /*
   * Since the ICU field difference function automatically advances
   * the calendar as appropriate, we need to process the units from
   * the largest to the smallest.
   */
  if (unitFlags & NSCalendarUnitEra)
    {
      int32_t	era = ucal_get(my->cal, UCAL_ERA, &err);

      /* ICU has no difference of eras: take the eras' numbers. */
      ucal_setMillis(my->cal, udateTo, &err);
      era = ucal_get(my->cal, UCAL_ERA, &err) - era;
      ucal_setMillis(my->cal, udateFrom, &err);
      if (U_FAILURE(err))
        {
          RELEASE(comps);
          return nil;
        }
      [comps setEra: era];
    }
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitYear, setYear:, UCAL_YEAR, err);
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitMonth, setMonth:, UCAL_MONTH, err);
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitWeekOfYear, setWeek:, UCAL_WEEK_OF_YEAR, err);
  if (!(unitFlags & NSCalendarUnitWeekOfYear))
    {
      /* We must avoid setting the same unit twice (it would be zero because
       * of the automatic advancement.
       */
      COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
        NSWeekCalendarUnit, setWeek:, UCAL_WEEK_OF_YEAR, err);
    }
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitWeekOfMonth, setWeekOfMonth:, UCAL_WEEK_OF_MONTH, err);
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitDay, setDay:, UCAL_DAY_OF_MONTH, err);
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitWeekdayOrdinal, setWeekdayOrdinal:,
    UCAL_DAY_OF_WEEK_IN_MONTH, err);
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitWeekday, setWeekday:, UCAL_DAY_OF_WEEK, err);
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitHour, setHour:, UCAL_HOUR_OF_DAY, err);
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitMinute, setMinute:, UCAL_MINUTE, err);
  COMPONENT_DIFF(my->cal, unitFlags, comps, udateTo,
    NSCalendarUnitSecond, setSecond:, UCAL_SECOND, err);
  if (unitFlags & NSCalendarUnitNanosecond)
    {
      UDate reached = ucal_getMillis(my->cal, &err);

      [comps setNanosecond: (NSInteger)round(1.0e9
        * ([resultDate timeIntervalSince1970]
        - [startingDate timeIntervalSince1970]
        - (reached - udateFrom) / SECOND_TO_MILLI))];
    }
  if (unitFlags & NSCalendarUnitCalendar)
    {
      [comps setCalendar: self];
    }

  return AUTORELEASE(comps);

#else
  return nil;
#endif
}

#undef COMPONENT_DIFF

#define _ADD_COMPONENT(c, n)           \
  if (opts & NSWrapCalendarComponents) \
    ucal_roll(my->cal, c, n, &err); \
  else \
    ucal_add(my->cal, c, n, &err); \
  if (U_FAILURE(err)) \
    { \
      return nil; \
    }

- (NSDate*) dateByAddingComponents: (NSDateComponents*) comps
                             toDate: (NSDate*) date
                            options: (NSUInteger) opts
{
#if GS_USE_ICU == 1
  NSInteger amount;
  UErrorCode err = U_ZERO_ERROR;
  UDate udate;

  [self _resetCalendar];
  udate = (UDate)([date timeIntervalSince1970] * SECOND_TO_MILLI);
  ucal_setMillis(my->cal, udate, &err);

  if ((amount = [comps era]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_ERA, (int32_t)amount);
    }
  if ((amount = [comps year]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_YEAR, (int32_t)amount);
    }
  if ((amount = [comps month]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_MONTH, (int32_t)amount);
    }
  if ((amount = [comps day]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_DAY_OF_MONTH, (int32_t)amount);
    }
  if ((amount = [comps hour]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_HOUR_OF_DAY, (int32_t)amount);
    }
  if ((amount = [comps minute]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_MINUTE, (int32_t)amount);
    }
  if ((amount = [comps second]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_SECOND, (int32_t)amount);
    }
  if ((amount = [comps week]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_WEEK_OF_YEAR, (int32_t)amount);
    }
  if ((amount = [comps weekday]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_DAY_OF_WEEK, (int32_t)amount);
    }
  if ((amount = [comps weekOfMonth]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_WEEK_OF_MONTH, (int32_t)amount);
    }
  if ((amount = [comps yearForWeekOfYear]) != NSDateComponentUndefined)
    {
      _ADD_COMPONENT(UCAL_YEAR_WOY, (int32_t)amount);
    }

  udate = ucal_getMillis(my->cal, &err);
  if (U_FAILURE(err))
    {
      return nil;
    }
  if ((amount = [comps nanosecond]) != NSDateComponentUndefined)
    {
      udate += amount / (double)MILLI_TO_NANO;
    }

  return [NSDate dateWithTimeIntervalSince1970: (udate / SECOND_TO_MILLI)];
#else
  return nil;
#endif
}

#undef _ADD_COMPONENT

- (NSDate*) dateFromComponents: (NSDateComponents*) comps
{
#if GS_USE_ICU == 1
  NSInteger amount;
  UDate udate;
  UErrorCode err = U_ZERO_ERROR;
  void *cal;
  NSTimeZone *timeZone;

  timeZone = [comps timeZone];
  if (timeZone == nil)
    {
      timeZone = [self timeZone];
    }
  cal = [self _openCalendarFor: timeZone];
  if (!cal)
    {
      return nil;
    }
  ucal_clear(cal);

  if ((amount = [comps era]) != NSDateComponentUndefined)
    {
      ucal_set(cal, UCAL_ERA, (int32_t)amount);
    }
  if ((amount = [comps year]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_YEAR, (int32_t)amount);
    }
  if ((amount = [comps month]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_MONTH, amount - 1);
    }
  if ((amount = [comps day]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_DAY_OF_MONTH, (int32_t)amount);
    }
  if ((amount = [comps hour]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_HOUR_OF_DAY, (int32_t)amount);
    }
  if ((amount = [comps minute]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_MINUTE, (int32_t)amount);
    }
  if ((amount = [comps second]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_SECOND, (int32_t)amount);
    }
  if ((amount = [comps week]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_WEEK_OF_YEAR, (int32_t)amount);
    }
  if ((amount = [comps weekday]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_DAY_OF_WEEK, (int32_t)amount);
    }
  if ((amount = [comps weekdayOrdinal]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_DAY_OF_WEEK_IN_MONTH, (int32_t)amount);
    }
  if ((amount = [comps weekOfMonth]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_WEEK_OF_MONTH, (int32_t)amount);
    }
  if ((amount = [comps yearForWeekOfYear]) != NSDateComponentUndefined)
    {
      ucal_set (cal, UCAL_YEAR_WOY, (int32_t)amount);
    }
  if ([comps leapMonth])
    {
      ucal_set (cal, UCAL_IS_LEAP_MONTH, 1);
    }

  udate = ucal_getMillis(cal, &err);
  ucal_close(cal);
  if (U_FAILURE(err))
    {
      return nil;
    }
  if ((amount = [comps nanosecond]) != NSDateComponentUndefined)
    {
      udate += amount / (double)MILLI_TO_NANO;
    }

  return [NSDate dateWithTimeIntervalSince1970: (udate / SECOND_TO_MILLI)];
#else
  return nil;
#endif
}

- (NSLocale*) locale
{
  return AUTORELEASE([[NSLocale alloc] initWithLocaleIdentifier: my->localeID]);
}

- (void) setLocale: (NSLocale*) locale
{
  // It's much easier to keep a copy of the NSLocale's string representation
  // than to have to build it everytime we have to open a UCalendar.
  [self _setLocaleIdentifier: [self _localeIDWithLocale: locale]];
}

- (NSUInteger) firstWeekday
{
  return my->firstWeekday;
}

- (void) setFirstWeekday: (NSUInteger)weekday
{
  my->firstWeekday = weekday;
#if GS_USE_ICU == 1
  ucal_setAttribute(my->cal, UCAL_FIRST_DAY_OF_WEEK, my->firstWeekday);
#endif
}

- (NSUInteger) minimumDaysInFirstWeek
{
  return my->minimumDaysInFirstWeek;
}

- (void) setMinimumDaysInFirstWeek: (NSUInteger)mdw
{
  my->minimumDaysInFirstWeek = (int32_t)mdw;
#if GS_USE_ICU == 1
  ucal_setAttribute(my->cal, UCAL_MINIMAL_DAYS_IN_FIRST_WEEK,
    my->minimumDaysInFirstWeek);
#endif
}

- (NSTimeZone*) timeZone
{
  return my->tz;
}

- (void) setTimeZone: (NSTimeZone*) tz
{
  if ([tz isEqual: my->tz])
    {
      return;
    }

  ASSIGN(my->tz, tz);
  [self _resetCalendar];
}

- (NSRange) maximumRangeOfUnit: (NSCalendarUnit) unit
{
  NSRange result = NSMakeRange (0, 0);
#if GS_USE_ICU == 1
  UCalendarDateFields dateField;
  UErrorCode err = U_ZERO_ERROR;

  [self _resetCalendar];
  dateField = _NSCalendarUnitToDateField(unit);
  if (dateField != (UCalendarDateFields)-1)
    {
      // We really don't care if there are any errors...
      result.location =
        (NSUInteger)ucal_getLimit(my->cal, dateField, UCAL_MINIMUM, &err);
      result.length =
        (NSUInteger)ucal_getLimit(my->cal, dateField, UCAL_MAXIMUM, &err)
        - result.location + 1;
      // ICU's month is 0-based, while NSCalendar is 1-based
      if (dateField == UCAL_MONTH)
        {
          result.location += 1;
        }
    }
#endif

  return result;
}

- (NSRange) minimumRangeofUnit: (NSCalendarUnit) unit
{
  return [self minimumRangeOfUnit: unit];
}

- (NSRange) minimumRangeOfUnit: (NSCalendarUnit) unit
{
  NSRange result = NSMakeRange (0, 0);
#if GS_USE_ICU == 1
  UCalendarDateFields dateField;
  UErrorCode err = U_ZERO_ERROR;

  [self _resetCalendar];
  dateField = _NSCalendarUnitToDateField(unit);
  if (dateField != (UCalendarDateFields)-1)
    {
      // We really don't care if there are any errors...
      result.location =
        (NSUInteger)ucal_getLimit(my->cal, dateField, UCAL_GREATEST_MINIMUM, &err);
      result.length =
        (NSUInteger)ucal_getLimit(my->cal, dateField, UCAL_LEAST_MAXIMUM, &err)
        - result.location + 1;
      // ICU's month is 0-based, while NSCalendar is 1-based
      if (dateField == UCAL_MONTH)
        {
          result.location += 1;
        }
    }
#endif
  return result;
}

- (NSUInteger) ordinalityOfUnit: (NSCalendarUnit) smaller
                         inUnit: (NSCalendarUnit) larger
                        forDate: (NSDate*) date
{
#if GS_USE_ICU == 1
  UErrorCode	err = U_ZERO_ERROR;
  UDate		udate = _udate(date);
  GSDay		d;
  GSDay		s;
  int32_t	first;
  int32_t	next;
  int32_t	days = 0;
  int32_t	hour;
  int32_t	minute;
  int32_t	second;

  _day(my->cal, _julianDay(my->cal, udate), &d);
  ucal_setMillis(my->cal, udate, &err);
  hour = ucal_get(my->cal, UCAL_HOUR_OF_DAY, &err);
  minute = ucal_get(my->cal, UCAL_MINUTE, &err);
  second = ucal_get(my->cal, UCAL_SECOND, &err);
  if (U_FAILURE(err))
    {
      return NSNotFound;
    }

  switch (smaller)
    {
      case NSCalendarUnitYear:
        return (larger == NSCalendarUnitEra) ? d.year : NSNotFound;
      case NSCalendarUnitQuarter:
        return (larger == NSCalendarUnitYear) ? (d.month + 2) / 3 : NSNotFound;
      case NSCalendarUnitMonth:
        if (larger == NSCalendarUnitYear)
          return d.month;
        if (larger == NSCalendarUnitQuarter)
          return (d.month - 1) % 3 + 1;
        return NSNotFound;
      case NSCalendarUnitWeekdayOrdinal:
        return (larger == NSCalendarUnitMonth)
          ? (d.day - 1) / 7 + 1 : NSNotFound;
      case NSCalendarUnitWeekOfYear:
      case NSCalendarUnitWeekOfMonth:
        if (larger != ((smaller == NSCalendarUnitWeekOfYear)
          ? NSCalendarUnitYear : NSCalendarUnitMonth))
          return NSNotFound;
        _unitDays(my->cal, larger, &d, (int32_t)my->firstWeekday,
          &first, &next);
        _day(my->cal, first, &s);
        return (d.jd - first + (s.weekday - (int32_t)my->firstWeekday + 7) % 7)
          / 7 + 1;
      case NSCalendarUnitDay:
      case NSCalendarUnitWeekday:
      case NSCalendarUnitHour:
      case NSCalendarUnitMinute:
      case NSCalendarUnitSecond:
        if (larger == NSCalendarUnitMinute)
          return (smaller == NSCalendarUnitSecond) ? second + 1 : NSNotFound;
        if (larger == NSCalendarUnitHour)
          {
            if (smaller == NSCalendarUnitMinute)
              return minute + 1;
            if (smaller == NSCalendarUnitSecond)
              return minute * 60 + second + 1;
            return NSNotFound;
          }
        if (larger == NSCalendarUnitDay || larger == NSCalendarUnitWeekday)
          {
            if (smaller == NSCalendarUnitDay || smaller == NSCalendarUnitWeekday)
              return NSNotFound;
          }
        else if (_unitDays(my->cal, larger, &d, (int32_t)my->firstWeekday,
          &first, &next))
          {
            days = d.jd - first;
          }
        else
          {
            return NSNotFound;
          }
        switch (smaller)
          {
            case NSCalendarUnitDay:
              return days + 1;
            case NSCalendarUnitWeekday:
              if (larger == NSCalendarUnitWeekOfYear
                || larger == NSCalendarUnitWeekOfMonth)
                return days + 1;
              return days / 7 + 1;
            case NSCalendarUnitHour:
              return days * 24 + hour + 1;
            case NSCalendarUnitMinute:
              return (days * 24 + hour) * 60 + minute + 1;
            default:
              return ((days * 24 + hour) * 60 + minute) * 60 + second + 1;
          }
      default:
        return NSNotFound;
    }
#else
  return NSNotFound;
#endif
}

- (NSRange) rangeOfUnit: (NSCalendarUnit) smaller
                 inUnit: (NSCalendarUnit) larger
                forDate: (NSDate*) date
{
  NSRange result = NSMakeRange (NSNotFound, NSNotFound);
#if GS_USE_ICU == 1
  UCalendarDateFields field = _NSRangeOfUnitField(smaller, larger);

  if (field != (UCalendarDateFields)-1)
    {
      UErrorCode	err = U_ZERO_ERROR;
      UDate		udate;

      [self _resetCalendar];
      udate = (UDate)floor([date timeIntervalSince1970] * 1000.0);
      ucal_setMillis(my->cal, udate, &err);
      result.location = (NSUInteger)
        ucal_getLimit(my->cal, field, UCAL_ACTUAL_MINIMUM, &err);
      result.length = (NSUInteger)
        ucal_getLimit(my->cal, field, UCAL_ACTUAL_MAXIMUM, &err)
        - result.location + 1;
      // ICU's month is 0-based, while NSCalendar is 1-based
      if (field == UCAL_MONTH)
        {
          result.location += 1;
        }
      if (U_FAILURE(err))
        {
          result = NSMakeRange (NSNotFound, NSNotFound);
        }
    }
#endif
  return result;
}

- (BOOL) rangeOfUnit: (NSCalendarUnit) unit
           startDate: (NSDate **) datep
            interval: (NSTimeInterval*)tip
             forDate: (NSDate*)date
{
#if GS_USE_ICU == 1
  UErrorCode	err = U_ZERO_ERROR;
  UDate		udate, start, end;
  GSDay		d;
  int32_t	first, next;

  udate = _udate(date);
  switch (unit)
    {
      case NSCalendarUnitHour:
      case NSCalendarUnitMinute:
      case NSCalendarUnitSecond:
        ucal_setMillis(my->cal, udate, &err);
        start = udate - ucal_get(my->cal, UCAL_MILLISECOND, &err);
        end = start + 1000.0;
        if (unit != NSCalendarUnitSecond)
          {
            start -= ucal_get(my->cal, UCAL_SECOND, &err) * 1000.0;
            end = start + 60000.0;
          }
        if (unit == NSCalendarUnitHour)
          {
            start -= ucal_get(my->cal, UCAL_MINUTE, &err) * 60000.0;
            end = start + 3600000.0;
          }
        break;
      default:
        _day(my->cal, _julianDay(my->cal, udate), &d);
        if (!_unitDays(my->cal, unit, &d, (int32_t)my->firstWeekday,
          &first, &next))
          {
            return NO;	// Era and any composite units are not handled.
          }
        start = _startOfDay(my->cal, first);
        end = _startOfDay(my->cal, next);
        break;
    }
  if (U_FAILURE(err))
    {
      return NO;
    }

  if (datep != NULL)
    {
      *datep = [NSDate dateWithTimeIntervalSince1970: start / 1000.0];
    }
  if (tip != NULL)
    {
      *tip = (end - start) / 1000.0;
    }
  return YES;
#else
  return NO;
#endif
}

- (BOOL) isEqual: (id) obj
{
#if GS_USE_ICU == 1
  if ([obj isKindOfClass: [NSCalendar class]] == NO)
    {
      return NO;
    }
  return (BOOL)ucal_equivalentTo(my->cal, [obj _UCalendar]);
#else
  if ([obj isKindOfClass: [self class]])
    {
      if (![my->identifier isEqual: [obj calendarIdentifier]])
        return NO;
      if (![my->localeID isEqual: [obj localeIdentifier]])
        return NO;
      if (![my->tz isEqual: [obj timeZone]])
        return NO;
      if (my->firstWeekday != [obj firstWeekday])
        return NO;
      if (my->minimumDaysInFirstWeek != [obj minimumDaysInFirstWeek])
        return NO;
      return YES;
    }

  return NO;
#endif
}

- (NSDate*) dateWithEra: (NSInteger)eraValue
                   year: (NSInteger)yearValue
                  month: (NSInteger)monthValue
                    day: (NSInteger)dayValue
                   hour: (NSInteger)hourValue
                 minute: (NSInteger)minuteValue
                 second: (NSInteger)secondValue
             nanosecond: (NSInteger)nanosecondValue
{
  NSDateComponents	*comps = AUTORELEASE([NSDateComponents new]);

  [comps setEra: eraValue];
  [comps setYear: yearValue];
  [comps setMonth: monthValue];
  [comps setDay: dayValue];
  [comps setHour: hourValue];
  [comps setMinute: minuteValue];
  [comps setSecond: secondValue];
  [comps setNanosecond: nanosecondValue];
  return [self dateFromComponents: comps];
}

- (NSDate*) dateWithEra: (NSInteger)eraValue
      yearForWeekOfYear: (NSInteger)yearValue
             weekOfYear: (NSInteger)weekValue
                weekday: (NSInteger)weekdayValue
                   hour: (NSInteger)hourValue
                 minute: (NSInteger)minuteValue
                 second: (NSInteger)secondValue
             nanosecond: (NSInteger)nanosecondValue
{
  NSDateComponents	*comps = AUTORELEASE([NSDateComponents new]);

  [comps setEra: eraValue];
  [comps setYearForWeekOfYear: yearValue];
  [comps setWeekOfYear: weekValue];
  [comps setWeekday: weekdayValue];
  [comps setHour: hourValue];
  [comps setMinute: minuteValue];
  [comps setSecond: secondValue];
  [comps setNanosecond: nanosecondValue];
  return [self dateFromComponents: comps];
}

- (NSDate*) startOfDayForDate: (NSDate*)date
{
  NSDate	*start = nil;

  if ([self rangeOfUnit: NSCalendarUnitDay
              startDate: &start
               interval: NULL
                forDate: date])
    {
      return start;
    }
  return nil;
}

- (NSDateComponents*) componentsInTimeZone: (NSTimeZone*)tz
                                  fromDate: (NSDate*)date
{
  NSCalendar	*cal = AUTORELEASE([self copy]);

  [cal setTimeZone: tz];
  return [cal components: NSCalendarUnitEra | NSCalendarUnitYear
    | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour
    | NSCalendarUnitMinute | NSCalendarUnitSecond | NSCalendarUnitWeekday
    | NSCalendarUnitWeekdayOrdinal | NSCalendarUnitQuarter
    | NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
    | NSCalendarUnitYearForWeekOfYear | NSCalendarUnitNanosecond
    | NSCalendarUnitCalendar | NSCalendarUnitTimeZone
                fromDate: date];
}

- (NSComparisonResult) compareDate: (NSDate*)date1
                            toDate: (NSDate*)date2
                 toUnitGranularity: (NSCalendarUnit)unit
{
  NSComparisonResult	order = [date1 compare: date2];
  NSDate		*start1 = nil;
  NSDate		*start2 = nil;
  NSDateComponents	*c1;
  NSDateComponents	*c2;
  NSCalendarUnit	units;
  NSCalendarUnit	u;

  switch (unit)
    {
      case NSCalendarUnitNanosecond:
        return order;
      case NSCalendarUnitSecond:
      case NSCalendarUnitMinute:
      case NSCalendarUnitHour:
        if ([self rangeOfUnit: unit startDate: &start1 interval: NULL
                      forDate: date1]
          && [self rangeOfUnit: unit startDate: &start2 interval: NULL
                       forDate: date2]
          && [start1 isEqualToDate: start2])
          {
            return NSOrderedSame;
          }
        return order;
      case NSCalendarUnitEra:
        units = NSCalendarUnitEra;
        break;
      case NSCalendarUnitYear:
        units = NSCalendarUnitEra | NSCalendarUnitYear;
        break;
      case NSCalendarUnitYearForWeekOfYear:
        units = NSCalendarUnitEra | NSCalendarUnitYearForWeekOfYear;
        break;
      case NSCalendarUnitQuarter:
        units = NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitQuarter;
        break;
      case NSCalendarUnitMonth:
        units = NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth;
        break;
      case NSCalendarUnitWeekOfYear:
        units = NSCalendarUnitEra | NSCalendarUnitYearForWeekOfYear
          | NSCalendarUnitWeekOfYear;
        break;
      case NSCalendarUnitWeekOfMonth:
      case NSCalendarUnitWeekdayOrdinal:
        units = NSCalendarUnitEra | NSCalendarUnitYear
          | NSCalendarUnitMonth | unit;
        break;
      case NSCalendarUnitDay:
      case NSCalendarUnitWeekday:
        units = NSCalendarUnitEra | NSCalendarUnitYear
          | NSCalendarUnitMonth | NSCalendarUnitDay;
        break;
      default:
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ unit %lu is not supported",
          NSStringFromSelector(_cmd), (unsigned long)unit];
        return NSOrderedSame;
    }
  c1 = [self components: units fromDate: date1];
  c2 = [self components: units fromDate: date2];
  for (u = 1; u <= units; u <<= 1)
    {
      if ((units & u) && [c1 valueForComponent: u] != [c2 valueForComponent: u])
        {
          return order;
        }
    }
  if ([c1 leapMonth] != [c2 leapMonth])
    {
      return order;
    }
  return NSOrderedSame;
}

- (BOOL) isDate: (NSDate*)date1
    equalToDate: (NSDate*)date2
toUnitGranularity: (NSCalendarUnit)unit
{
  return [self compareDate: date1 toDate: date2 toUnitGranularity: unit]
    == NSOrderedSame;
}

- (BOOL) isDate: (NSDate*)date1 inSameDayAsDate: (NSDate*)date2
{
  return [self compareDate: date1
                    toDate: date2
         toUnitGranularity: NSCalendarUnitDay] == NSOrderedSame;
}

- (BOOL) isDateInToday: (NSDate*)date
{
  return [self isDate: date inSameDayAsDate: [NSDate date]];
}

- (BOOL) isDateInYesterday: (NSDate*)date
{
  NSDate	*day = [self dateByAddingUnit: NSCalendarUnitDay
					value: -1
				       toDate: [NSDate date]
				      options: 0];

  return [self isDate: date inSameDayAsDate: day];
}

- (BOOL) isDateInTomorrow: (NSDate*)date
{
  NSDate	*day = [self dateByAddingUnit: NSCalendarUnitDay
					value: 1
				       toDate: [NSDate date]
				      options: 0];

  return [self isDate: date inSameDayAsDate: day];
}

- (NSDateComponents*) components: (NSCalendarUnit)unitFlags
              fromDateComponents: (NSDateComponents*)startingDateComp
                toDateComponents: (NSDateComponents*)resultDateComp
                         options: (NSCalendarOptions)options
{
  NSDate	*from = [self dateFromComponents: startingDateComp];
  NSDate	*to = [self dateFromComponents: resultDateComp];

  if (from == nil || to == nil)
    {
      return nil;
    }
  return [self components: unitFlags
                 fromDate: from
                   toDate: to
                  options: options];
}

- (NSDate*) dateByAddingUnit: (NSCalendarUnit)unit
                       value: (NSInteger)value
                      toDate: (NSDate*)date
                     options: (NSCalendarOptions)options
{
  NSDateComponents	*comps = AUTORELEASE([NSDateComponents new]);

  [comps setValue: value forComponent: unit];
  return [self dateByAddingComponents: comps toDate: date options: options];
}

- (void) getEra: (NSInteger*)eraValuePointer
           year: (NSInteger*)yearValuePointer
          month: (NSInteger*)monthValuePointer
            day: (NSInteger*)dayValuePointer
       fromDate: (NSDate*)date
{
#if GS_USE_ICU == 1
  UErrorCode err = U_ZERO_ERROR;
  UDate udate;
  [self _resetCalendar];
  ucal_clear (my->cal);
  
  udate = (UDate)floor([date timeIntervalSince1970] * 1000.0);
  ucal_setMillis (my->cal, udate, &err);
  if (U_FAILURE(err))
    return;
  
  if (eraValuePointer != NULL)
    *eraValuePointer = ucal_get(my->cal, UCAL_ERA, &err);
  if (yearValuePointer != NULL)
    *yearValuePointer = ucal_get(my->cal, UCAL_YEAR, &err);
  if (monthValuePointer != NULL)
    *monthValuePointer = ucal_get(my->cal, UCAL_MONTH, &err) + 1;
  if (dayValuePointer != NULL)
    *dayValuePointer = ucal_get(my->cal, UCAL_DAY_OF_MONTH, &err);
#endif
}

- (void) getHour: (NSInteger*)hourValuePointer
          minute: (NSInteger*)minuteValuePointer
          second: (NSInteger*)secondValuePointer
      nanosecond: (NSInteger*)nanosecondValuePointer
        fromDate: (NSDate*)date
{ 
#if GS_USE_ICU == 1
  UErrorCode err = U_ZERO_ERROR;
  UDate udate;
  [self _resetCalendar];
  ucal_clear (my->cal);

  udate = (UDate)floor([date timeIntervalSince1970] * 1000.0);
  ucal_setMillis (my->cal, udate, &err);
  if (U_FAILURE(err))
    return;
	
  if (hourValuePointer != NULL)
    *hourValuePointer = ucal_get(my->cal, UCAL_HOUR_OF_DAY, &err);
  if (minuteValuePointer != NULL)
    *minuteValuePointer = ucal_get(my->cal, UCAL_MINUTE, &err);
  if (secondValuePointer != NULL)
    *secondValuePointer = ucal_get(my->cal, UCAL_SECOND, &err);
  if (nanosecondValuePointer != NULL)
    *nanosecondValuePointer = _nanosecond(date);
#endif
}

- (void) getEra: (NSInteger*)eraValuePointer 
yearForWeekOfYear: (NSInteger*)yearValuePointer 
     weekOfYear: (NSInteger*)weekValuePointer 
        weekday: (NSInteger*)weekdayValuePointer 
       fromDate: (NSDate*)date
{
#if GS_USE_ICU == 1
  UErrorCode err = U_ZERO_ERROR;
  UDate udate;
  [self _resetCalendar];
  ucal_clear (my->cal);

  udate = (UDate)floor([date timeIntervalSince1970] * 1000.0);
  ucal_setMillis (my->cal, udate, &err);
  if (U_FAILURE(err))
    return;
	
  if (eraValuePointer != NULL)
    *eraValuePointer = ucal_get(my->cal, UCAL_ERA, &err);
  if (yearValuePointer != NULL)
    *yearValuePointer = ucal_get(my->cal, UCAL_YEAR_WOY, &err);
  if (weekValuePointer != NULL)
    *weekValuePointer = ucal_get(my->cal, UCAL_WEEK_OF_YEAR, &err);
  if (weekdayValuePointer != NULL)
    *weekdayValuePointer = ucal_get(my->cal, UCAL_DAY_OF_WEEK, &err);
#endif
}

- (void) encodeWithCoder: (NSCoder*)encoder
{
  [encoder encodeObject: my->identifier];
  [encoder encodeObject: my->localeID];
  [encoder encodeObject: my->tz];
}

- (id) initWithCoder: (NSCoder*)decoder
{
  NSString	*s = [decoder decodeObject];

  if (nil != (self = [self initWithCalendarIdentifier: s]))
    {
      [self _setLocaleIdentifier: [decoder decodeObject]];
      [self setTimeZone: [decoder decodeObject]];
    }
  return self;
}

- (id) copyWithZone: (NSZone*)zone
{
  NSCalendar *result;

  result = [[[self class] allocWithZone: zone]
    initWithCalendarIdentifier: my->identifier];
  [result _setLocaleIdentifier: my->localeID];
  [result setTimeZone: my->tz];
  if (my->firstWeekday != NSNotFound)
    {
      [result setFirstWeekday: my->firstWeekday];
    }
  if (my->minimumDaysInFirstWeek != NSNotFound)
    {
      [result setMinimumDaysInFirstWeek: my->minimumDaysInFirstWeek];
    }

  return result;
}

@end

#undef  my


@implementation NSDateComponents

typedef struct {
  NSInteger era;
  NSInteger year;
  NSInteger month;
  NSInteger day;
  NSInteger hour;
  NSInteger minute;
  NSInteger second;
  NSInteger week;
  NSInteger weekday;
  NSInteger weekdayOrdinal;
  NSInteger quarter;
  NSInteger weekOfMonth;
  NSInteger yearForWeekOfYear;
  BOOL leapMonth;
  NSInteger nanosecond;
  NSCalendar *cal;
  NSTimeZone *tz;
} DateComp;

#define my ((DateComp*)_NSDateComponentsInternal)

- (void) dealloc
{
  if (0 != _NSDateComponentsInternal)
    {
      RELEASE(my->cal);
      RELEASE(my->tz);
      NSZoneFree([self zone], _NSDateComponentsInternal);
    }
  [super dealloc];
}

- (id) init
{
  if (nil != (self = [super init]))
    {
      _NSDateComponentsInternal =
        NSZoneCalloc([self zone], sizeof(DateComp), 1);

      my->era = NSDateComponentUndefined;
      my->year = NSDateComponentUndefined;
      my->month = NSDateComponentUndefined;
      my->day = NSDateComponentUndefined;
      my->hour = NSDateComponentUndefined;
      my->minute = NSDateComponentUndefined;
      my->second = NSDateComponentUndefined;
      my->week = NSDateComponentUndefined;
      my->weekday = NSDateComponentUndefined;
      my->weekdayOrdinal = NSDateComponentUndefined;
      my->quarter = NSDateComponentUndefined;
      my->weekOfMonth = NSDateComponentUndefined;
      my->yearForWeekOfYear = NSDateComponentUndefined;
      my->leapMonth = NO;
      my->nanosecond = NSDateComponentUndefined;
      my->cal = NULL;
      my->tz = NULL;
     }
  return self;
}

- (NSInteger) day
{
  return my->day;
}

- (NSInteger) era
{
  return my->era;
}

- (NSInteger) hour
{
  return my->hour;
}

- (NSInteger) minute
{
  return my->minute;
}

- (NSInteger) month
{
  return my->month;
}

- (NSInteger) quarter
{
  return my->quarter;
}

- (NSInteger) second
{
  return my->second;
}

- (NSInteger) nanosecond
{
  return my->nanosecond;
}

- (NSInteger) week
{
  return my->week;
}

- (NSInteger) weekday
{
  return my->weekday;
}

- (NSInteger) weekdayOrdinal
{
  return my->weekdayOrdinal;
}

- (NSInteger) year
{
  return my->year;
}

- (NSInteger) weekOfMonth
{
  return my->weekOfMonth;
}

- (NSInteger) weekOfYear
{
  return my->week;
}

- (NSInteger) yearForWeekOfYear
{
  return my->yearForWeekOfYear;
}

- (BOOL) isLeapMonth
{
  return my->leapMonth;
}

- (BOOL) leapMonth
{
  return my->leapMonth;
}

- (NSCalendar*) calendar
{
  return my->cal;
}

- (NSTimeZone*) timeZone
{
  return my->tz;
}

- (NSDate*) date
{
  NSCalendar* cal = [self calendar];

  return [cal dateFromComponents: self];
}


- (void) setDay: (NSInteger) v
{
  my->day = v;
}

- (void) setEra: (NSInteger) v
{
  my->era = v;
}

- (void) setHour: (NSInteger) v
{
  my->hour = v;
}

- (void) setMinute: (NSInteger) v
{
  my->minute = v;
}

- (void) setMonth: (NSInteger) v
{
  my->month = v;
}

- (void) setQuarter: (NSInteger) v
{
  my->quarter = v;
}

- (void) setSecond: (NSInteger) v
{
  my->second = v;
}

- (void) setNanosecond: (NSInteger) v
{
  my->nanosecond = v;
}

- (void) setWeek: (NSInteger) v
{
  my->week = v;
}

- (void) setWeekday: (NSInteger) v
{
  my->weekday = v;
}

- (void) setWeekdayOrdinal: (NSInteger) v
{
  my->weekdayOrdinal = v;
}

- (void) setYear: (NSInteger) v
{
  my->year = v;
}

- (void) setWeekOfYear: (NSInteger) v
{
  my->week = v;
}

- (void) setWeekOfMonth: (NSInteger) v
{
  my->weekOfMonth = v;
}

- (void) setYearForWeekOfYear: (NSInteger) v
{
  my->yearForWeekOfYear = v;
}

- (void) setLeapMonth: (BOOL) v
{
  my->leapMonth = v;
}

- (void) setCalendar: (NSCalendar*) cal
{
  ASSIGNCOPY(my->cal, cal);
}

- (void) setTimeZone: (NSTimeZone*) tz
{
  ASSIGN(my->tz, tz);
}

- (BOOL) isValidDate
{
  if (my->cal == nil)
    {
      return NO;
    }
  return [self isValidDateInCalendar: my->cal];
}

- (BOOL) isValidDateInCalendar: (NSCalendar*) calendar
{
  NSCalendarUnit	units = NSCalendarUnitEra | NSCalendarUnitYear
    | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour
    | NSCalendarUnitMinute | NSCalendarUnitSecond | NSCalendarUnitWeekday
    | NSCalendarUnitWeekdayOrdinal | NSCalendarUnitQuarter
    | NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
    | NSCalendarUnitYearForWeekOfYear;
  NSDateComponents	*found;
  NSDate		*date;
  NSCalendarUnit	u;

  if (my->nanosecond != NSDateComponentUndefined
    && (my->nanosecond < 0 || my->nanosecond >= 1000000000))
    {
      return NO;
    }
  date = [calendar dateFromComponents: self];
  if (date == nil)
    {
      return NO;
    }
  if (my->tz != nil)
    {
      found = [calendar componentsInTimeZone: my->tz fromDate: date];
    }
  else
    {
      found = [calendar components: units fromDate: date];
    }
  for (u = 1; u <= units; u <<= 1)
    {
      if ((units & u) && [self valueForComponent: u] != NSDateComponentUndefined
        && [self valueForComponent: u] != [found valueForComponent: u])
        {
          return NO;
        }
    }
  return my->leapMonth == [found leapMonth];
}

- (NSInteger) valueForComponent: (NSCalendarUnit) unit
{
  switch (unit)
    {
      case NSCalendarUnitEra: return my->era;
      case NSCalendarUnitYear: return my->year;
      case NSCalendarUnitMonth: return my->month;
      case NSCalendarUnitDay: return my->day;
      case NSCalendarUnitHour: return my->hour;
      case NSCalendarUnitMinute: return my->minute;
      case NSCalendarUnitSecond: return my->second;
      case NSCalendarUnitWeekday: return my->weekday;
      case NSCalendarUnitWeekdayOrdinal: return my->weekdayOrdinal;
      case NSCalendarUnitQuarter: return my->quarter;
      case NSCalendarUnitWeekOfMonth: return my->weekOfMonth;
      case NSCalendarUnitWeekOfYear: return my->week;
      case NSWeekCalendarUnit: return my->week;
      case NSCalendarUnitYearForWeekOfYear: return my->yearForWeekOfYear;
      case NSCalendarUnitNanosecond: return my->nanosecond;
      default: return NSDateComponentUndefined;
    }
}

- (void) setValue: (NSInteger) value
     forComponent: (NSCalendarUnit) unit
{
  switch (unit)
    {
      case NSCalendarUnitEra:
        my->era = value;
        break;
      case NSCalendarUnitYear:
        my->year = value;
        break;
      case NSCalendarUnitMonth:
        my->month = value;
        break;
      case NSCalendarUnitDay:
          my->day = value;
        break;
      case NSCalendarUnitHour:
        my->hour = value;
        break;
      case NSCalendarUnitMinute:
        my->minute = value;
        break;
      case NSCalendarUnitSecond:
        my->second = value;
        break;
      case NSCalendarUnitWeekday:
        my->weekday = value;
        break;
      case NSCalendarUnitWeekdayOrdinal:
        my->weekdayOrdinal = value;
        break;
      case NSCalendarUnitQuarter:
        my->quarter = value;
        break;
      case NSCalendarUnitWeekOfMonth:
        my->weekOfMonth = value;
        break;
      case NSCalendarUnitWeekOfYear:
        my->week = value;
        break;
      case NSWeekCalendarUnit:
        my->week = value;
        break;
      case NSCalendarUnitYearForWeekOfYear:
        my->yearForWeekOfYear = value;
        break;
      case NSCalendarUnitNanosecond:
        my->nanosecond = value;
        break;
      default:
        break;
    }
}

- (NSUInteger) hash
{
  return (NSUInteger)(my->year * 372 + my->month * 31 + my->day)
    ^ (NSUInteger)((my->hour * 60 + my->minute) * 60 + my->second)
    ^ (NSUInteger)my->nanosecond ^ (NSUInteger)my->weekday;
}

- (BOOL) isEqual: (id)other
{
  DateComp	*o;

  if (other == self)
    {
      return YES;
    }
  if ([other isKindOfClass: [NSDateComponents class]] == NO)
    {
      return NO;
    }
  o = (DateComp*)((NSDateComponents*)other)->_NSDateComponentsInternal;
  return my->era == o->era && my->year == o->year && my->month == o->month
    && my->day == o->day && my->hour == o->hour && my->minute == o->minute
    && my->second == o->second && my->nanosecond == o->nanosecond
    && my->week == o->week && my->weekday == o->weekday
    && my->weekdayOrdinal == o->weekdayOrdinal && my->quarter == o->quarter
    && my->weekOfMonth == o->weekOfMonth
    && my->yearForWeekOfYear == o->yearForWeekOfYear
    && my->leapMonth == o->leapMonth
    && (my->cal == o->cal
      || (my->cal != nil && o->cal != nil && [my->cal isEqual: o->cal]))
    && (my->tz == o->tz || [my->tz isEqual: o->tz]);
}

- (id) copyWithZone: (NSZone*)zone
{
  NSDateComponents  *c = [[NSDateComponents allocWithZone: zone] init];

  memcpy(c->_NSDateComponentsInternal, _NSDateComponentsInternal,
    sizeof(DateComp));
  /* We gave objects to the copy, so we need to retain them too.
   */
  RETAIN(my->cal);
  RETAIN(my->tz);
  return c;
}

@end
