/*
   Copyright (C) 2026 Free Software Foundation, Inc.
   Written by Gregory Casamento <greg.casamento@gmail.com>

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
   License along with this library; if not, write to the Free Software
   Foundation, 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301, USA.
*/

#import "common.h"
#import "Foundation/NSRelativeDateTimeFormatter.h"
#import "Foundation/NSCalendar.h"
#import "Foundation/NSCoder.h"
#import "Foundation/NSException.h"
#import "Foundation/NSLocale.h"

#include <math.h>

#if GS_USE_ICU == 1
# if defined(HAVE_ICU_H)
#  include <icu.h>
# else
#  include <unicode/uvernum.h>
#  if U_ICU_VERSION_MAJOR_NUM >= 57
#   include <unicode/ureldatefmt.h>
#  endif
# endif
#endif

#if GS_USE_ICU == 1 && U_ICU_VERSION_MAJOR_NUM >= 57
#define GS_HAVE_RELATIVE_DATE_FORMAT 1
#endif

static const NSCalendarUnit relativeUnits[] = {
  NSCalendarUnitYear, NSCalendarUnitMonth, NSCalendarUnitWeekOfMonth,
  NSCalendarUnitDay, NSCalendarUnitHour, NSCalendarUnitMinute,
  NSCalendarUnitSecond
};

@interface NSRelativeDateTimeFormatter (Private)

- (NSString *) _stringForValue: (double)value unitIndex: (NSUInteger)index;

@end

@implementation NSRelativeDateTimeFormatter

- (id) init
{
  self = [super init];
  return self;
}

- (void) dealloc
{
  RELEASE(_calendar);
  RELEASE(_locale);
  DEALLOC
}

- (NSCalendar *) calendar
{
  return _calendar != nil
    ? _calendar : [NSCalendar autoupdatingCurrentCalendar];
}

- (void) setCalendar: (NSCalendar *)calendar
{
  NSCalendar *copy = nil;

  if (calendar != nil)
    {
      /* NSCalendar's current copyWithZone: may retain a mutable instance.
       * Recreate its public settings to keep this copy property independent.
       */
      copy = [[NSCalendar alloc]
        initWithCalendarIdentifier: [calendar calendarIdentifier]];
      [copy setLocale: [calendar locale]];
      [copy setTimeZone: [calendar timeZone]];
      [copy setFirstWeekday: [calendar firstWeekday]];
      [copy setMinimumDaysInFirstWeek: [calendar minimumDaysInFirstWeek]];
    }
  RELEASE(_calendar);
  _calendar = copy;
}

- (NSLocale *) locale
{
  return _locale != nil ? _locale : [NSLocale autoupdatingCurrentLocale];
}

- (void) setLocale: (NSLocale *)locale
{
  ASSIGNCOPY(_locale, locale);
}

- (NSRelativeDateTimeFormatterStyle) dateTimeStyle
{
  return _dateTimeStyle;
}

- (void) setDateTimeStyle: (NSRelativeDateTimeFormatterStyle)style
{
  _dateTimeStyle = style;
}

- (NSRelativeDateTimeFormatterUnitsStyle) unitsStyle
{
  return _unitsStyle;
}

- (void) setUnitsStyle: (NSRelativeDateTimeFormatterUnitsStyle)style
{
  _unitsStyle = style;
}

- (NSFormattingContext) formattingContext
{
  return _formattingContext;
}

- (void) setFormattingContext: (NSFormattingContext)context
{
  _formattingContext = context;
}

- (id) copyWithZone: (NSZone *)zone
{
  NSRelativeDateTimeFormatter *copy = [[[self class] allocWithZone: zone] init];

  [copy setCalendar: _calendar];
  [copy setLocale: _locale];
  [copy setDateTimeStyle: _dateTimeStyle];
  [copy setUnitsStyle: _unitsStyle];
  [copy setFormattingContext: _formattingContext];
  return copy;
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  [super encodeWithCoder: coder];
  if ([coder allowsKeyedCoding])
    {
      [coder encodeObject: _calendar forKey: @"NS.calendar"];
      [coder encodeObject: _locale forKey: @"NS.locale"];
      [coder encodeInteger: _dateTimeStyle forKey: @"NS.dateTimeStyle"];
      [coder encodeInteger: _unitsStyle forKey: @"NS.unitsStyle"];
      [coder encodeInteger: _formattingContext forKey: @"NS.formattingContext"];
    }
  else
    {
      [coder encodeObject: _calendar];
      [coder encodeObject: _locale];
      [coder encodeValueOfObjCType: @encode(NSInteger) at: &_dateTimeStyle];
      [coder encodeValueOfObjCType: @encode(NSInteger) at: &_unitsStyle];
      [coder encodeValueOfObjCType: @encode(NSInteger) at: &_formattingContext];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  self = [super initWithCoder: coder];
  if (self != nil)
    {
      if ([coder allowsKeyedCoding])
        {
          [self setCalendar: [coder decodeObjectForKey: @"NS.calendar"]];
          [self setLocale: [coder decodeObjectForKey: @"NS.locale"]];
          _dateTimeStyle = [coder decodeIntegerForKey: @"NS.dateTimeStyle"];
          _unitsStyle = [coder decodeIntegerForKey: @"NS.unitsStyle"];
          _formattingContext =
            [coder decodeIntegerForKey: @"NS.formattingContext"];
        }
      else
        {
          [self setCalendar: [coder decodeObject]];
          [self setLocale: [coder decodeObject]];
          [coder decodeValueOfObjCType: @encode(NSInteger) at: &_dateTimeStyle];
          [coder decodeValueOfObjCType: @encode(NSInteger) at: &_unitsStyle];
          [coder decodeValueOfObjCType: @encode(NSInteger)
                                   at: &_formattingContext];
        }
    }
  return self;
}

- (NSString *) localizedStringFromDateComponents: (NSDateComponents *)components
{
  NSUInteger i;
  NSUInteger zeroIndex = NSNotFound;

  if (components == nil)
    {
      [NSException raise: NSInvalidArgumentException
                  format: @"Relative date components must not be nil"];
    }
  for (i = 0; i < sizeof(relativeUnits) / sizeof(relativeUnits[0]); i++)
    {
      NSInteger value = [components valueForComponent: relativeUnits[i]];

      if (value != NSDateComponentUndefined)
        {
          if (value != 0)
            {
              return [self _stringForValue: value unitIndex: i];
            }
          if (zeroIndex == NSNotFound)
            {
              zeroIndex = i;
            }
        }
    }
  return zeroIndex == NSNotFound ? @""
    : [self _stringForValue: 0 unitIndex: zeroIndex];
}

- (NSString *) localizedStringForDate: (NSDate *)date
                     relativeToDate: (NSDate *)referenceDate
{
  NSCalendar *calendar = [self calendar];
  NSDateComponents *components;
  NSCalendarUnit units = 0;
  NSUInteger i;

  if (date == nil || referenceDate == nil)
    {
      [NSException raise: NSInvalidArgumentException
                  format: @"Relative dates must not be nil"];
    }
  if (!isfinite([date timeIntervalSinceReferenceDate])
    || !isfinite([referenceDate timeIntervalSinceReferenceDate]))
    {
      return nil;
    }
  /* Round subsecond differences before decomposing so that a rounded
   * minute or hour carries into the appropriate larger calendar unit.
   */
  date = [referenceDate dateByAddingTimeInterval:
    round([date timeIntervalSinceDate: referenceDate])];
  for (i = 0; i < sizeof(relativeUnits) / sizeof(relativeUnits[0]); i++)
    {
      units |= relativeUnits[i];
    }
  components = [calendar components: units fromDate: referenceDate
                            toDate: date options: 0];
  if (components == nil)
    {
      return nil;
    }
  for (i = 0; i < sizeof(relativeUnits) / sizeof(relativeUnits[0]); i++)
    {
      NSInteger value = [components valueForComponent: relativeUnits[i]];

      if (value != NSDateComponentUndefined && value != 0)
        {
          if (_dateTimeStyle == NSRelativeDateTimeFormatterStyleNamed
            && i < 4)
            {
              NSDate *start;
              NSDate *end;

              /* Named days, weeks, months and years follow calendar
               * boundaries rather than rounding elapsed durations.
               */
              if ([calendar rangeOfUnit: relativeUnits[i] startDate: &start
                               interval: NULL forDate: referenceDate]
                && [calendar rangeOfUnit: relativeUnits[i] startDate: &end
                                interval: NULL forDate: date])
                {
                  NSDateComponents *aligned = [calendar
                    components: relativeUnits[i] fromDate: start
                    toDate: end options: 0];

                  value = [aligned valueForComponent: relativeUnits[i]];
                }
            }
          else if (i < 6)
            {
              NSDateComponents *step = [[NSDateComponents alloc] init];
              NSDate *anchor;
              NSDate *next;
              NSInteger direction = value < 0 ? -1 : 1;

              /* Measure the remainder against the actual calendar unit,
               * including variable month lengths and daylight saving.
               * Rounding retains the selected unit (59m 50s -> 60m).
               */
              [step setValue: value forComponent: relativeUnits[i]];
              anchor = [calendar dateByAddingComponents: step
                toDate: referenceDate options: 0];
              [step setValue: value + direction
                forComponent: relativeUnits[i]];
              next = [calendar dateByAddingComponents: step
                toDate: referenceDate options: 0];
              if (anchor != nil && next != nil
                && fabs([date timeIntervalSinceDate: anchor])
                  >= fabs([next timeIntervalSinceDate: anchor]) / 2.0)
                {
                  value += direction;
                }
              RELEASE(step);
            }
          return [self _stringForValue: value unitIndex: i];
        }
    }
  return [self _stringForValue: 0 unitIndex: 6];
}

- (NSString *) localizedStringFromTimeInterval: (NSTimeInterval)timeInterval
{
  NSDate *now;

  if (!isfinite(timeInterval))
    {
      return nil;
    }
  now = [NSDate date];
  return [self localizedStringForDate:
    [now dateByAddingTimeInterval: timeInterval] relativeToDate: now];
}

- (NSString *) stringForObjectValue: (id)object
{
  if (![object isKindOfClass: [NSDate class]])
    {
      return nil;
    }
  return [self localizedStringForDate: object relativeToDate: [NSDate date]];
}

- (BOOL) getObjectValue: (id *)object forString: (NSString *)string
       errorDescription: (NSString **)error
{
  if (object != NULL)
    {
      *object = nil;
    }
  if (error != NULL)
    {
      *error = @"Relative date strings cannot be parsed";
    }
  return NO;
}

- (NSString *) _stringForValue: (double)value unitIndex: (NSUInteger)index
{
#if GS_HAVE_RELATIVE_DATE_FORMAT
  static const URelativeDateTimeUnit units[] = {
    UDAT_REL_UNIT_YEAR, UDAT_REL_UNIT_MONTH, UDAT_REL_UNIT_WEEK,
    UDAT_REL_UNIT_DAY, UDAT_REL_UNIT_HOUR, UDAT_REL_UNIT_MINUTE,
    UDAT_REL_UNIT_SECOND
  };
  UErrorCode status = U_ZERO_ERROR;
  UDateRelativeDateTimeFormatterStyle style = UDAT_STYLE_LONG;
  UDisplayContext context = UDISPCTX_CAPITALIZATION_NONE;
  UNumberFormat *number = NULL;
  URelativeDateTimeFormatter *formatter;
  const char *locale = [[[self locale] localeIdentifier] UTF8String];
  UChar stack[128];
  UChar *buffer = stack;
  int32_t length;
  NSString *result = nil;

  if (_unitsStyle == NSRelativeDateTimeFormatterUnitsStyleShort)
    {
      style = UDAT_STYLE_SHORT;
    }
  else if (_unitsStyle == NSRelativeDateTimeFormatterUnitsStyleAbbreviated)
    {
      style = UDAT_STYLE_NARROW;
    }
  else if (_unitsStyle == NSRelativeDateTimeFormatterUnitsStyleSpellOut)
    {
      number = unum_open(UNUM_SPELLOUT, NULL, 0, locale, NULL, &status);
      if (U_FAILURE(status))
        {
          return nil;
        }
    }
  switch (_formattingContext)
    {
      case NSFormattingContextStandalone:
        context = UDISPCTX_CAPITALIZATION_FOR_STANDALONE;
        break;
      case NSFormattingContextListItem:
        context = UDISPCTX_CAPITALIZATION_FOR_UI_LIST_OR_MENU;
        break;
      case NSFormattingContextBeginningOfSentence:
        context = UDISPCTX_CAPITALIZATION_FOR_BEGINNING_OF_SENTENCE;
        break;
      case NSFormattingContextMiddleOfSentence:
        context = UDISPCTX_CAPITALIZATION_FOR_MIDDLE_OF_SENTENCE;
        break;
      default:
        break;
    }
  /* ICU takes ownership of the optional number formatter. */
  formatter = ureldatefmt_open(locale, number, style, context, &status);
  if (U_FAILURE(status))
    {
      return nil;
    }
  if (_dateTimeStyle == NSRelativeDateTimeFormatterStyleNamed)
    {
      length = ureldatefmt_format(formatter, value, units[index], buffer,
        128, &status);
    }
  else
    {
      length = ureldatefmt_formatNumeric(formatter, value, units[index],
        buffer, 128, &status);
    }
  if (status == U_BUFFER_OVERFLOW_ERROR)
    {
      buffer = NSZoneMalloc(NSDefaultMallocZone(),
        ((NSUInteger)length + 1) * sizeof(UChar));
      status = U_ZERO_ERROR;
      if (_dateTimeStyle == NSRelativeDateTimeFormatterStyleNamed)
        {
          length = ureldatefmt_format(formatter, value, units[index],
            buffer, length + 1, &status);
        }
      else
        {
          length = ureldatefmt_formatNumeric(formatter, value, units[index],
            buffer, length + 1, &status);
        }
    }
  if (U_SUCCESS(status))
    {
      result = [NSString stringWithCharacters: buffer length: length];
    }
  if (buffer != stack)
    {
      NSZoneFree(NSDefaultMallocZone(), buffer);
    }
  ureldatefmt_close(formatter);
  return result;
#else
  return nil;
#endif
}

@end
