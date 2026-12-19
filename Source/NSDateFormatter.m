/** Implementation of NSDateFormatter class
   Copyright (C) 1998 Free Software Foundation, Inc.

   Written by:  Richard Frith-Macdonald <richard@brainstorm.co.uk>
   Created: December 1998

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

   <title>NSDateFormatter class reference</title>
   $Date$ $Revision$
   */

#define	GS_NSDateFormatter_IVARS \
  NSUInteger 		_behavior; \
  NSLocale   		*_locale; \
  NSTimeZone 		*_tz; \
  NSDateFormatterStyle	_timeStyle; \
  NSDateFormatterStyle	_dateStyle; \
  void      		*_formatter; \
  BOOL			_relative; \
  NSMutableDictionary	*_settings

#define	EXPOSE_NSDateFormatter_IVARS	1
#import "common.h"
#import "Foundation/NSArray.h"
#import "Foundation/NSDate.h"
#import "Foundation/NSDictionary.h"
#import "Foundation/NSCalendar.h"
#import "Foundation/NSCalendarDate.h"
#import "Foundation/NSLocale.h"
#import "Foundation/NSTimeZone.h"
#import "Foundation/NSValue.h"
#import "Foundation/NSFormatter.h"
#import "Foundation/NSDateFormatter.h"
#import "Foundation/NSCoder.h"
#import "GSPrivate.h"

#if defined(HAVE_UNICODE_UDAT_H) && defined(HAVE_UNICODE_UDATPG_H)
#define id id_ucal
#include <unicode/udat.h>
#undef id
#include <unicode/udatpg.h>
#elif defined(HAVE_ICU_H)
#include <icu.h>
#endif



#define BUFFER_SIZE 1024

@interface NSDateFormatter (PrivateMethods)
- (void) _resetUDateFormat;
- (void) _setSymbols: (NSArray*)array : (NSInteger)symbol;
- (NSArray*) _getSymbols: (NSInteger)symbol;
@end

#if GS_USE_ICU == 1
static inline UDateFormatStyle
NSToUDateFormatStyle(NSDateFormatterStyle style)
{
  switch (style)
    {
      case NSDateFormatterNoStyle:	return UDAT_NONE;
      case NSDateFormatterShortStyle:	return UDAT_SHORT;
      case NSDateFormatterMediumStyle:	return UDAT_MEDIUM;
      case NSDateFormatterLongStyle:	return UDAT_LONG;
      case NSDateFormatterFullStyle:	return UDAT_FULL;
    }
  return -1;
}
#endif


#define	GSInternal		NSDateFormatterInternal
#include	"GSInternal.h"
GS_PRIVATE_INTERNAL(NSDateFormatter)


@implementation NSDateFormatter

static NSDateFormatterBehavior _defaultBehavior = 0;

- (id) init
{
  self = [super init];
  if (self == nil)
    return nil;
  
  GS_CREATE_INTERNAL(NSDateFormatter)

  internal->_behavior = _defaultBehavior;
  internal->_locale = RETAIN([NSLocale currentLocale]);
  internal->_tz = RETAIN([NSTimeZone defaultTimeZone]);
  
  [self _resetUDateFormat];
  
  return self;
}

- (BOOL) allowsNaturalLanguage
{
  return _allowsNaturalLanguage;
}

- (NSAttributedString*) attributedStringForObjectValue: (id)anObject
				 withDefaultAttributes: (NSDictionary*)attr
{
  return nil;
}

- (id) copyWithZone: (NSZone*)zone
{
  NSDateFormatter	*o = (id)NSCopyObject(self, 0, zone);

  IF_NO_ARC(RETAIN(o->_dateFormat);)
  if (0 != internal)
    {
      GS_COPY_INTERNAL(o, zone)
      IF_NO_ARC(RETAIN(GSIVar(o,_locale));)
      IF_NO_ARC(RETAIN(GSIVar(o,_tz));)
      GSIVar(o,_settings) = [internal->_settings mutableCopyWithZone: zone];
#if GS_USE_ICU == 1
      {
        UErrorCode err = U_ZERO_ERROR;
        GSIVar(o,_formatter) = udat_clone (internal->_formatter, &err);
      }
#endif
    }
  
  return o;
}

- (NSString*) dateFormat
{
#if GS_USE_ICU == 1
  NSString	*str = @"";

  if ([_dateFormat length] > 0
    || NSDateFormatterNoStyle != internal->_dateStyle
    || NSDateFormatterNoStyle != internal->_timeStyle)
    {
      if (internal->_formatter != NULL)
	{
	  UChar		buf[BUFSIZ];
	  UChar		*pat = NULL;
	  int32_t 		len = sizeof(buf)/sizeof(*buf);
	  UErrorCode 	err = U_ZERO_ERROR;
	  
	  len = udat_toPattern(internal->_formatter, 0, buf, len, &err);
	  if (len > sizeof(buf)/sizeof(*buf))
	    {
	      err = U_ZERO_ERROR;
	      pat = (UChar*)malloc(len * sizeof(UChar));
	      udat_toPattern(internal->_formatter, 0, pat, len, &err);
	    }
	  if (U_FAILURE(err))
	    {
	      if (pat)
		{
		  free(pat);
		}
	    }
	  else
	    {
	      if (pat)
		{
		  str = [[NSString alloc] initWithBytesNoCopy: pat
		    length: len * sizeof(UChar)
		    encoding: NSUnicodeStringEncoding
		    freeWhenDone: YES];
		}
	      else
		{
		  str = [[NSString alloc] initWithCharacters: buf
						      length: len];
		}
	    }
	}
    }
  return AUTORELEASE(str);
#endif
  return _dateFormat;
}

- (void) dealloc
{
  RELEASE(_dateFormat);
  if (GS_EXISTS_INTERNAL)
    {
      RELEASE(internal->_locale);
      RELEASE(internal->_tz);
      RELEASE(internal->_settings);
#if GS_USE_ICU == 1
      udat_close(internal->_formatter);
#endif
      GS_DESTROY_INTERNAL(NSDateFormatter)
    }
  DEALLOC
}

- (NSString*) editingStringForObjectValue: (id)anObject
{
  return [self stringForObjectValue: anObject];
}

- (void) encodeWithCoder: (NSCoder*)aCoder
{
  if ([aCoder allowsKeyedCoding])
    {
      NSMutableDictionary	*attributes;
      NSDateFormatterBehavior	behavior = [self formatterBehavior];

      if (NSDateFormatterBehavior10_0 == behavior)
        {
          attributes = [NSMutableDictionary dictionary];
          if (nil != _dateFormat)
            {
              [attributes setObject: _dateFormat forKey: @"dateFormat_10_0"];
            }
          [attributes setObject: [NSNumber numberWithBool:
            _allowsNaturalLanguage] forKey: @"lenient"];
        }
      else
        {
          behavior = NSDateFormatterBehavior10_4;
          attributes = [NSMutableDictionary dictionary];
          if (nil != internal->_settings)
            {
              [attributes addEntriesFromDictionary: internal->_settings];
            }
        }
      [attributes setObject: [NSNumber numberWithUnsignedInteger: behavior]
                     forKey: @"formatterBehavior"];
      [aCoder encodeObject: attributes forKey: @"NS.attributes"];
      [aCoder encodeObject: [self dateFormat] forKey: @"NS.format"];
      [aCoder encodeBool: _allowsNaturalLanguage forKey: @"NS.natural"];
      return;
    }
  [aCoder encodeValuesOfObjCTypes: "@C", &_dateFormat, &_allowsNaturalLanguage];
}

- (BOOL) getObjectValue: (id*)anObject
	      forString: (NSString*)string
       errorDescription: (NSString**)error
{
  NSCalendarDate	*d;

  if (internal->_behavior == NSDateFormatterBehavior10_4)
    {
      NSDate	*parsed = [self dateFromString: string];

      if (parsed == nil && [string length] > 0)
	{
	  if (error)
	    {
	      *error = @"Couldn't convert to date";
	    }
	  return NO;
	}
      if (anObject)
	{
	  *anObject = parsed;
	}
      return YES;
    }

  if ([string length] == 0)
    {
      d = nil;
    }
  else
    {
      d = [NSCalendarDate dateWithString: string calendarFormat: _dateFormat];
    }
  if (d == nil)
    {
      if (_allowsNaturalLanguage)
	{
	  d = [NSCalendarDate dateWithNaturalLanguageString: string];
	}
      if (d == nil)
	{
	  if (error)
	    {
	      *error = @"Couldn't convert to date";
	    }
	  return NO;
	}
    }
  if (anObject)
    {
      *anObject = d;
    }
  return YES;
}

- (id) initWithCoder: (NSCoder*)aCoder
{
  NSString	*fmt;
  BOOL		nl;

  if ([aCoder allowsKeyedCoding])
    {
      NSDictionary	*attributes;

      attributes = [aCoder decodeObjectForKey: @"NS.attributes"];
      if (NO == [attributes isKindOfClass: [NSDictionary class]])
        {
          attributes = nil;
        }
      /* With the 10.4 behaviour NS.format is only what the settings in
       * NS.attributes give.
       */
      if (nil != attributes
        && [[attributes objectForKey: @"formatterBehavior"] intValue]
        != NSDateFormatterBehavior10_0)
        {
          self = [self init];
        }
      else
        {
          fmt = [aCoder decodeObjectForKey: @"NS.format"];
          nl = [aCoder decodeBoolForKey: @"NS.natural"];
          self = [self initWithDateFormat: fmt allowNaturalLanguage: nl];
        }
      if (self != nil && nil != attributes)
        {
          GSPrivateSetFormatterAttributes(self, attributes,
            [NSArray arrayWithObjects: @"formatterBehavior", @"locale",
              @"calendar", @"timeZone", @"dateStyle", @"timeStyle", nil]);
        }
      return self;
    }
  [aCoder decodeValuesOfObjCTypes: "@C", &fmt, &nl];
  return [self initWithDateFormat: AUTORELEASE(fmt) allowNaturalLanguage: nl];
}

- (id) initWithDateFormat: (NSString*)format
     allowNaturalLanguage: (BOOL)flag
{
  self = [self init];
  if (self == nil)
    return nil;

  [self setDateFormat: format];
  DESTROY(internal->_settings);
  _allowsNaturalLanguage = flag;
  internal->_behavior = NSDateFormatterBehavior10_0;
  return self;
}

- (BOOL) isPartialStringValid: (NSString*)partialString
	     newEditingString: (NSString**)newString
	     errorDescription: (NSString**)error
{
  if (newString)
    {
      *newString = nil;
    }
  if (error)
    {
      *error = nil;
    }
  return YES;
}

- (NSString*) stringForObjectValue: (id)anObject
{
  if ([anObject isKindOfClass: [NSDate class]] == NO)
    {
      return nil;
    }
  return [self stringFromDate: (NSDate*)anObject];
}



+ (NSDateFormatterBehavior) defaultFormatterBehavior
{
  return _defaultBehavior;
}

+ (void) setDefaultFormatterBehavior: (NSDateFormatterBehavior)behavior
{
  _defaultBehavior = behavior;
}

- (NSDateFormatterBehavior) formatterBehavior
{
  return internal->_behavior;
}

- (void) setFormatterBehavior: (NSDateFormatterBehavior)behavior
{
  internal->_behavior = behavior;
}

- (BOOL) generatesCalendarDates
{
  return NO; // FIXME
}

- (void) setGeneratesCalendarDates: (BOOL)flag
{
  GSPrivateFormatterRecord(&internal->_settings, @"generatesCalendarDates",
    [NSNumber numberWithBool: flag]);
  return; // FIXME
}

- (BOOL) isLenient
{
#if GS_USE_ICU == 1
  return (BOOL)udat_isLenient (internal->_formatter);
#else
  return NO;
#endif
}

- (void) setLenient: (BOOL)flag
{
  GSPrivateFormatterRecord(&internal->_settings, @"lenient",
    [NSNumber numberWithBool: flag]);
#if GS_USE_ICU == 1
  udat_setLenient (internal->_formatter, flag);
#else
  return;
#endif
}


- (NSDate*) dateFromString: (NSString*) string
{
#if GS_USE_ICU == 1
  NSDate *result = nil;
  UDate date;
  UChar *text;
  int32_t textLength;
  UErrorCode err = U_ZERO_ERROR;
  int32_t pPos = 0;
  
  textLength = [string length];
  text = malloc(sizeof(UChar) * textLength);
  if (text == NULL)
    return nil;
  
  [string getCharacters: text range: NSMakeRange (0, textLength)];
  
  date = udat_parse (internal->_formatter, text, textLength, &pPos, &err);
  if (U_SUCCESS(err))
    result =
      [NSDate dateWithTimeIntervalSince1970: (NSTimeInterval)(date / 1000.0)];
  
  free(text);
  return result;
#else
  return nil;
#endif
}

- (NSString*) stringFromDate: (NSDate*)date
{
  NSString	*result = nil;

#if GS_USE_ICU == 1
  int32_t	length;
  unichar	*string;
  UDate		udate = [date timeIntervalSince1970] * 1000.0;
  UErrorCode	err = U_ZERO_ERROR;
  
  length = udat_format (internal->_formatter, udate, NULL, 0, NULL, &err);
  string = malloc(sizeof(UChar) * (length + 1));
  err = U_ZERO_ERROR;
  udat_format (internal->_formatter, udate, string, length, NULL, &err);
  if (U_SUCCESS(err))
    {
      result = AUTORELEASE([[NSString allocWithZone: NSDefaultMallocZone()]
        initWithBytesNoCopy: string
        length: length * sizeof(UChar)
        encoding: NSUnicodeStringEncoding
        freeWhenDone: YES]);
    }
  else
    {
      result = nil;
      free(string);
    }
#endif
  if (nil == result)
    {
      /* Fallback for backward compatibility in -stringForObjectValue:
       * use old style format if we don't have ICU or if ICU fails.
       */
      result = [date descriptionWithCalendarFormat: _dateFormat
					  timeZone: [NSTimeZone defaultTimeZone]
					    locale: nil];
    }
  return result;
}

- (BOOL) getObjectValue: (out id*) obj
              forString: (NSString*) string
                  range: (inout NSRange*) range
                  error: (out NSError **) error
{
  return NO; // FIXME
}

- (void) setDateFormat: (NSString*)string
{
  GSPrivateFormatterRecord(&internal->_settings, @"dateFormat", string);
  ASSIGNCOPY(_dateFormat, string);
  [self _resetUDateFormat];
}

- (NSDateFormatterStyle) dateStyle
{
  return internal->_dateStyle;
}

- (void) setDateStyle: (NSDateFormatterStyle)style
{
  GSPrivateFormatterRecord(&internal->_settings, @"dateStyle",
    [NSNumber numberWithInteger: style]);
  internal->_dateStyle = style;
  [self setDateFormat: nil];
}

- (NSDateFormatterStyle) timeStyle
{
  return internal->_timeStyle;
}

- (void) setTimeStyle: (NSDateFormatterStyle)style
{
  GSPrivateFormatterRecord(&internal->_settings, @"timeStyle",
    [NSNumber numberWithInteger: style]);
  internal->_timeStyle = style;
  [self setDateFormat: nil];
}

- (NSCalendar*) calendar
{
  return [internal->_locale objectForKey: NSLocaleCalendar];
}

- (void) setCalendar: (NSCalendar*)calendar
{
  NSMutableDictionary	*dict;
  NSLocale 		*locale;
  
  GSPrivateFormatterRecord(&internal->_settings, @"calendar", calendar);

  dict = [[NSLocale componentsFromLocaleIdentifier:
    [internal->_locale localeIdentifier]] mutableCopy];
  [dict setValue: calendar forKey: NSLocaleCalendar];
  locale = [[NSLocale alloc] initWithLocaleIdentifier:
    [NSLocale localeIdentifierFromComponents: dict]];
  ASSIGN(internal->_locale, locale);
  [self _resetUDateFormat];
  RELEASE(locale);
  RELEASE(dict);
}

- (NSDate*) defaultDate
{
  return nil;  // FIXME
}

- (void) setDefaultDate: (NSDate*)date
{
  GSPrivateFormatterRecord(&internal->_settings, @"defaultDate", date);
  return; // FIXME
}

- (NSLocale*) locale
{
  return internal->_locale;
}

- (void) setLocale: (NSLocale*)locale
{
  GSPrivateFormatterRecord(&internal->_settings, @"locale", locale);
  if (nil == locale)
    {
      locale = [NSLocale currentLocale];
    }
  if (locale == internal->_locale)
    return;
  RELEASE(internal->_locale);
  internal->_locale = RETAIN(locale);
  [self _resetUDateFormat];
}

- (NSTimeZone*) timeZone
{
  return internal->_tz;
}

- (void) setTimeZone: (NSTimeZone*)tz
{
  GSPrivateFormatterRecord(&internal->_settings, @"timeZone", tz);
  if (nil == tz)
    {
      tz = [NSTimeZone defaultTimeZone];
    }
  if (tz == internal->_tz)
    return;
  RELEASE(internal->_tz);
  
  internal->_tz = RETAIN(tz);
  [self _resetUDateFormat];
}

- (NSDate*) twoDigitStartDate
{
#if GS_USE_ICU == 1
  UErrorCode err = U_ZERO_ERROR;
  return [NSDate dateWithTimeIntervalSince1970:
    (udat_get2DigitYearStart (internal->_formatter, &err) / 1000.0)];
#else
  return nil;
#endif
}

- (void) setTwoDigitStartDate: (NSDate*)date
{
#if GS_USE_ICU == 1
  UErrorCode err = U_ZERO_ERROR;

  GSPrivateFormatterRecord(&internal->_settings, @"twoDigitStartDate", date);
  udat_set2DigitYearStart(internal->_formatter,
    ([date timeIntervalSince1970] * 1000.0),
    &err);
#else
  GSPrivateFormatterRecord(&internal->_settings, @"twoDigitStartDate", date);
#endif
}


- (NSString*) AMSymbol
{
#if GS_USE_ICU == 1
  NSArray *array = [self _getSymbols: UDAT_AM_PMS];
  
  return [array objectAtIndex: 0];
#else
  return nil;
#endif
}

- (void) setAMSymbol: (NSString*) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"AMSymbol", string);
  return;
}

- (NSString*) PMSymbol
{
#if GS_USE_ICU == 1
  NSArray *array = [self _getSymbols: UDAT_AM_PMS];
  
  return [array objectAtIndex: 1];
#else
  return nil;
#endif
}

- (void) setPMSymbol: (NSString*)string
{
  GSPrivateFormatterRecord(&internal->_settings, @"PMSymbol", string);
  return;
}

- (NSArray*) weekdaySymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_WEEKDAYS];
#else
  return nil;
#endif
}

- (void) setWeekdaySymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"weekdaySymbols", array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_WEEKDAYS];
#else
  return;
#endif
}

- (NSArray*) shortWeekdaySymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_SHORT_WEEKDAYS];
#else
  return nil;
#endif
}

- (void) setShortWeekdaySymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"shortWeekdaySymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_SHORT_WEEKDAYS];
#else
  return;
#endif
}

- (NSArray*) monthSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_MONTHS];
#else
  return nil;
#endif
}

- (void) setMonthSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"monthSymbols", array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_MONTHS];
#else
  return;
#endif
}

- (NSArray*) shortMonthSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_SHORT_MONTHS];
#else
  return nil;
#endif
}

- (void) setShortMonthSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"shortMonthSymbols", array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_SHORT_MONTHS];
#else
  return;
#endif
}

- (NSArray*) eraSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_ERAS];
#else
  return nil;
#endif
}

- (void) setEraSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"eraSymbols", array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_ERAS];
#else
  return;
#endif
}

- (NSDate*) gregorianStartDate
{
  return nil;
}

- (void) setGregorianStartDate: (NSDate*)date
{
  GSPrivateFormatterRecord(&internal->_settings, @"gregorianStartDate", date);
  return;
}

- (NSArray*) longEraSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_ERA_NAMES];
#else
  return nil;
#endif
}

- (void) setLongEraSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"longEraSymbols", array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_ERA_NAMES];
#else
  return;
#endif
}


- (NSArray*) quarterSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_QUARTERS];
#else
  return nil;
#endif
}

- (void) setQuarterSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"quarterSymbols", array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_QUARTERS];
#else
  return;
#endif
}

- (NSArray*) shortQuarterSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_SHORT_QUARTERS];
#else
  return nil;
#endif
}

- (void) setShortQuarterSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"shortQuarterSymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_SHORT_QUARTERS];
#else
  return;
#endif
}

- (NSArray*) standaloneQuarterSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_STANDALONE_QUARTERS];
#else
  return nil;
#endif
}

- (void) setStandaloneQuarterSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"standaloneQuarterSymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_STANDALONE_QUARTERS];
#else
  return;
#endif
}

- (NSArray*) shortStandaloneQuarterSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_STANDALONE_SHORT_QUARTERS];
#else
  return nil;
#endif
}

- (void) setShortStandaloneQuarterSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"shortStandaloneQuarterSymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_STANDALONE_SHORT_QUARTERS];
#else
  return;
#endif
}

- (NSArray*) shortStandaloneMonthSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_STANDALONE_SHORT_MONTHS];
#else
  return nil;
#endif
}

- (void) setShortStandaloneMonthSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"shortStandaloneMonthSymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_STANDALONE_SHORT_MONTHS];
#else
  return;
#endif
}

- (NSArray*) standaloneMonthSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_STANDALONE_MONTHS];
#else
  return nil;
#endif
}

- (void) setStandaloneMonthSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"standaloneMonthSymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_STANDALONE_MONTHS];
#else
  return;
#endif
}

- (NSArray*) veryShortMonthSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_NARROW_MONTHS];
#else
  return nil;
#endif
}

- (void) setVeryShortMonthSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"veryShortMonthSymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_NARROW_MONTHS];
#else
  return;
#endif
}

- (NSArray*) veryShortStandaloneMonthSymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_STANDALONE_NARROW_MONTHS];
#else
  return nil;
#endif
}

- (void) setVeryShortStandaloneMonthSymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"veryShortStandaloneMonthSymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_STANDALONE_NARROW_MONTHS];
#else
  return;
#endif
}

- (NSArray*) shortStandaloneWeekdaySymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_STANDALONE_SHORT_WEEKDAYS];
#else
  return nil;
#endif
}

- (void) setShortStandaloneWeekdaySymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"shortStandaloneWeekdaySymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_STANDALONE_SHORT_WEEKDAYS];
#else
  return;
#endif
}

- (NSArray*) standaloneWeekdaySymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_STANDALONE_WEEKDAYS];
#else
  return nil;
#endif
}

- (void) setStandaloneWeekdaySymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"standaloneWeekdaySymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_STANDALONE_WEEKDAYS];
#else
  return;
#endif
}

- (NSArray*) veryShortWeekdaySymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_SHORT_WEEKDAYS];
#else
  return nil;
#endif
}

- (void) setVeryShortWeekdaySymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"veryShortWeekdaySymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_SHORT_WEEKDAYS];
#else
  return;
#endif
}

- (NSArray*) veryShortStandaloneWeekdaySymbols
{
#if GS_USE_ICU == 1
  return [self _getSymbols: UDAT_STANDALONE_NARROW_WEEKDAYS];
#else
  return nil;
#endif
}

- (void) setVeryShortStandaloneWeekdaySymbols: (NSArray*)array
{
  GSPrivateFormatterRecord(&internal->_settings, @"veryShortStandaloneWeekdaySymbols",
    array);
#if GS_USE_ICU == 1
  [self _setSymbols: array : UDAT_STANDALONE_NARROW_WEEKDAYS];
#else
  return;
#endif
}

+ (NSString*) localizedStringFromDate: (NSDate*) date
                             dateStyle: (NSDateFormatterStyle) dateStyle
                             timeStyle: (NSDateFormatterStyle) timeStyle
{
  NSString *result;
  NSDateFormatter *fmt = [[self alloc] init];
  
  [fmt setDateStyle: dateStyle];
  [fmt setTimeStyle: timeStyle];
  
  result = [fmt stringFromDate: date];
  RELEASE(fmt);
  
  return result;
}

+ (NSString*) dateFormatFromTemplate: (NSString*) aTemplate
                              options: (NSUInteger) opts
                               locale: (NSLocale*) locale
{
#if GS_USE_ICU == 1
  unichar pat[BUFFER_SIZE];
  unichar skel[BUFFER_SIZE];
  int32_t patLen;
  int32_t skelLen;
  UDateTimePatternGenerator *datpg;
  UErrorCode err = U_ZERO_ERROR;
  
  datpg = udatpg_open ([[locale localeIdentifier] UTF8String], &err);
  if (U_FAILURE(err))
    return nil;
  
  if ((patLen = [aTemplate length]) > BUFFER_SIZE)
    patLen = BUFFER_SIZE;
  [aTemplate getCharacters: pat range: NSMakeRange(0, patLen)];
  
  skelLen = udatpg_getSkeleton (datpg, pat, patLen, skel, BUFFER_SIZE, &err);
  if (U_FAILURE(err))
    return nil;
  
  patLen =
    udatpg_getBestPattern (datpg, skel, skelLen, pat, BUFFER_SIZE, &err);
  
  udatpg_close (datpg);
  return [NSString stringWithCharacters: pat length: patLen];
#else
  return nil;
#endif
}

- (BOOL) doesRelativeDateFormatting
{
  return internal->_relative;
}

- (void) setDoesRelativeDateFormatting: (BOOL)flag
{
  GSPrivateFormatterRecord(&internal->_settings, @"doesRelativeDateFormatting",
    [NSNumber numberWithBool: flag]);
  internal->_relative = (flag ? YES : NO);
}
@end

@implementation NSDateFormatter (PrivateMethods)
- (void) _resetUDateFormat
{
#if GS_USE_ICU == 1
  UChar *pat = NULL;
  UChar *tzID;
  int32_t patLength = 0;
  int32_t tzIDLength;
  UDateFormatStyle timeStyle;
  UDateFormatStyle dateStyle;
  UErrorCode err = U_ZERO_ERROR;
  
  if (internal->_formatter)
    udat_close(internal->_formatter);
  
  tzIDLength = [[internal->_tz name] length];
  tzID = malloc(sizeof(UChar) * tzIDLength);
  [[internal->_tz name] getCharacters: tzID];
  
  if (self->_dateFormat)
    {
      patLength = [self->_dateFormat length];
      pat = malloc(sizeof(UChar) * patLength);
      [self->_dateFormat getCharacters: pat];
    }
#if U_ICU_VERSION_MAJOR_NUM >= 50 || defined(HAVE_ICU_H)
  if (pat)
    {
      timeStyle = UDAT_PATTERN;
      dateStyle = UDAT_PATTERN;
    }
  else
    {
      timeStyle = NSToUDateFormatStyle(internal->_timeStyle);
      dateStyle = NSToUDateFormatStyle(internal->_dateStyle);
      if (internal->_relative)
	{
	  dateStyle |= UDAT_RELATIVE;
	}
    }
#else
  timeStyle = NSToUDateFormatStyle(internal->_timeStyle);
  dateStyle = NSToUDateFormatStyle(internal->_dateStyle);
  if (internal->_relative)
    {
      dateStyle |= UDAT_RELATIVE;
    }
#endif
  internal->_formatter = udat_open (timeStyle, dateStyle,
                          [[internal->_locale localeIdentifier] UTF8String],
                          tzID, tzIDLength, pat, patLength, &err);
  if (U_FAILURE(err))
    internal->_formatter = NULL;
  if (pat)
    free(pat);
  free(tzID);
#else
  return;
#endif
}

#if GS_USE_ICU == 1
static inline void
symbolRange(NSInteger symbol, int *from)
{
  switch (symbol)
    {
      case UDAT_SHORT_WEEKDAYS:
      case UDAT_STANDALONE_NARROW_WEEKDAYS:
      case UDAT_STANDALONE_SHORT_WEEKDAYS:
      case UDAT_STANDALONE_WEEKDAYS:
      case UDAT_WEEKDAYS:
        /* In ICU days of the week number from 1 rather than zero.
         */
        *from = 1;
        break;

      default:
        *from = 0;
        break;
    }
}
#endif

- (void) _setSymbols: (NSArray*)array : (NSInteger)symbol
{
#if GS_USE_ICU == 1
  int idx;
  int count = udat_countSymbols (internal->_formatter, symbol);
  
  symbolRange(symbol, &idx);
  if ([array count] == count - idx)
    {
      while (idx < count)
        {
          int           length;
          UChar         *value;
          UErrorCode    err = U_ZERO_ERROR;
          NSString      *string = [array objectAtIndex: idx];
          
          length = [string length];
          value = malloc(sizeof(unichar) * length);
          [string getCharacters: value range: NSMakeRange(0, length)];
          udat_setSymbols(internal->_formatter, symbol, idx,
            value, length, &err);
          free(value);
          ++idx;
        }
    }
#endif
  return;
}

- (NSArray*) _getSymbols: (NSInteger)symbol
{
#if GS_USE_ICU == 1
  NSMutableArray        *mArray;
  int                   idx;
  int                   count;
  
  count = udat_countSymbols(internal->_formatter, symbol);
  symbolRange(symbol, &idx);
  mArray = [NSMutableArray arrayWithCapacity: count - idx];
  while (idx < count)
    {
      int               length;
      unichar           *value;
      NSString          *str;
      NSZone            *z = [self zone];
      UErrorCode        err = U_ZERO_ERROR;
      
      length
        = udat_getSymbols(internal->_formatter, symbol, idx, NULL, 0, &err);
      value = NSZoneMalloc(z, sizeof(unichar) * (length + 1));
      err = U_ZERO_ERROR;
      udat_getSymbols(internal->_formatter, symbol, idx, value, length, &err);
      if (U_SUCCESS(err))
        {
          str = [[NSString allocWithZone: z]
            initWithBytesNoCopy: value
            length: length * sizeof(unichar)
            encoding: NSUnicodeStringEncoding
            freeWhenDone: YES];
          [mArray addObject: str];
          RELEASE(str);
        }
      else
        {
          NSZoneFree (z, value);
        }
      
      ++idx;
    }
  
  return [NSArray arrayWithArray: mArray];
#else
  return nil;
#endif
}
@end

