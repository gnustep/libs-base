/**
   NSNumberFormatter class
   Copyright (C) 2000 Free Software Foundation, Inc.

   Written by: Fred Kiefer <FredKiefer@gmx.de>
   Created: July 2000
   Updated by: Richard Frith-Macdonald <rfm@gnu.org> Sept 2001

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

   <title>NSNumberFormatter class reference</title>
   $Date$ $Revision$
   */

/* Unfortunately, libicu does not define the maximum values allowed for all
   of these attributes.  We define them here to, though.
   These are based off libicu version 4.6.
 */
#define MAX_SYMBOLS 27
#define MAX_TEXTATTRIBUTES 8
#define MAX_ATTRIBUTES 20
/* An attribute the formatter's style decides, rather than its owner. */
#define UNSET_ATTRIBUTE INT32_MIN

#define GS_NSNumberFormatter_IVARS \
  NSUInteger	_behavior; \
  BOOL		_genDecimal; \
  NSUInteger	_style; \
  NSLocale	*_locale; \
  void		*_formatter; \
  id		_symbols[MAX_SYMBOLS]; \
  id		_textAttributes[MAX_TEXTATTRIBUTES]; \
  int		_attributes[MAX_ATTRIBUTES]; \
  NSNumber	*_multiplier; \
  NSNumber	*_roundingIncrement; \
  NSString	*_positiveInfinitySymbol; \
  NSString	*_negativeInfinitySymbol; \
  NSDictionary	*_textAttributesForZero; \
  NSDictionary	*_textAttributesForNil; \
  NSDictionary	*_textAttributesForNotANumber; \
  NSDictionary	*_textAttributesForPositiveInfinity; \
  NSDictionary	*_textAttributesForNegativeInfinity; \
  BOOL		_partialStringValidation; \
  NSMutableDictionary	*_settings

#import "common.h"
#define	EXPOSE_NSNumberFormatter_IVARS	1
#import "Foundation/NSArray.h"
#import "Foundation/NSAttributedString.h"
#import "Foundation/NSDecimalNumber.h"
#import "Foundation/NSDictionary.h"
#import "Foundation/NSError.h"
#import "Foundation/NSException.h"
#import "Foundation/FoundationErrors.h"
#import "Foundation/NSLocale.h"
#import "Foundation/NSMapTable.h"
#import "Foundation/NSNull.h"
#import "Foundation/NSValue.h"
#import "Foundation/NSNumberFormatter.h"
#import "Foundation/NSUserDefaults.h"
#import "Foundation/NSCharacterSet.h"

#import "GNUstepBase/GSLocale.h"
#import "GSPrivate.h"

@class NSDoubleNumber;

#if	defined(HAVE_UNICODE_UNUM_H)
# include <unicode/unum.h>
#endif
#if defined(HAVE_ICU_H)
# include <icu.h>
#endif

#define BUFFER_SIZE 1024

#include <math.h>

#if GS_USE_ICU == 1
static inline UNumberFormatStyle
NSToICUFormatStyle (NSNumberFormatterStyle style)
{
  UNumberFormatStyle result;
  
  switch (style)
    {
      case NSNumberFormatterDecimalStyle:
        result = UNUM_DECIMAL;
        break;
      case NSNumberFormatterCurrencyStyle:
        result = UNUM_CURRENCY;
        break;
      case NSNumberFormatterPercentStyle:
        result = UNUM_PERCENT;
        break;
      case NSNumberFormatterScientificStyle:
        result = UNUM_SCIENTIFIC;
        break;
      case NSNumberFormatterSpellOutStyle:
        result = UNUM_SPELLOUT;
        break;
      case NSNumberFormatterOrdinalStyle:
        result = UNUM_ORDINAL;
        break;
#if U_ICU_VERSION_MAJOR_NUM >= 53
      case NSNumberFormatterCurrencyISOCodeStyle:
        result = UNUM_CURRENCY_ISO;
        break;
      case NSNumberFormatterCurrencyPluralStyle:
        result = UNUM_CURRENCY_PLURAL;
        break;
      case NSNumberFormatterCurrencyAccountingStyle:
        result = UNUM_CURRENCY_ACCOUNTING;
        break;
#endif
      case NSNumberFormatterNoStyle:
      default:
        result = UNUM_IGNORE;
    }
  
  return result;
}

static inline UNumberFormatPadPosition
NSToICUPadPosition (NSNumberFormatterPadPosition position)
{
  UNumberFormatPadPosition result = 0;
  
  switch (position)
    {
      case NSNumberFormatterPadBeforePrefix:
        result = UNUM_PAD_BEFORE_PREFIX;
        break;
      case NSNumberFormatterPadAfterPrefix:
        result = UNUM_PAD_AFTER_PREFIX;
        break;
      case NSNumberFormatterPadBeforeSuffix:
        result = UNUM_PAD_BEFORE_SUFFIX;
        break;
      case NSNumberFormatterPadAfterSuffix:
        result = UNUM_PAD_AFTER_SUFFIX;
        break;
    }
  
  return result;
}

static inline NSNumberFormatterPadPosition
ICUToNSPadPosition (UNumberFormatPadPosition position)
{
  NSNumberFormatterPadPosition result = 0;
  
  switch (position)
    {
      case UNUM_PAD_BEFORE_PREFIX:
        result = NSNumberFormatterPadBeforePrefix;
        break;
      case UNUM_PAD_AFTER_PREFIX:
        result = NSNumberFormatterPadAfterPrefix;
        break;
      case UNUM_PAD_BEFORE_SUFFIX:
        result = NSNumberFormatterPadBeforeSuffix;
        break;
      case UNUM_PAD_AFTER_SUFFIX:
        result = NSNumberFormatterPadAfterSuffix;
        break;
    }
  
  return result;
}

static inline UNumberFormatRoundingMode
NSToICURoundingMode (NSNumberFormatterRoundingMode mode)
{
  UNumberFormatRoundingMode result = 0;
  
  switch (mode)
    {
      case NSNumberFormatterRoundCeiling:
        result = UNUM_ROUND_CEILING;
        break;
      case NSNumberFormatterRoundFloor:
        result = UNUM_ROUND_FLOOR;
        break;
      case NSNumberFormatterRoundDown:
        result = UNUM_ROUND_DOWN;
        break;
      case NSNumberFormatterRoundUp:
        result = UNUM_ROUND_UP;
        break;
      case NSNumberFormatterRoundHalfEven:
        result = UNUM_ROUND_HALFEVEN;
        break;
      case NSNumberFormatterRoundHalfDown:
        result = UNUM_ROUND_HALFDOWN;
        break;
      case NSNumberFormatterRoundHalfUp:
        result = UNUM_ROUND_HALFUP;
        break;
    }
  
  return result;
}

static inline NSNumberFormatterRoundingMode
ICUToNSRoundingMode (UNumberFormatRoundingMode mode)
{
  NSNumberFormatterRoundingMode result = 0;
  
  switch (mode)
    {
      case UNUM_ROUND_CEILING:
        result = NSNumberFormatterRoundCeiling;
        break;
      case UNUM_ROUND_FLOOR:
        result = NSNumberFormatterRoundFloor;
        break;
      case UNUM_ROUND_DOWN:
        result = NSNumberFormatterRoundDown;
        break;
      case UNUM_ROUND_UP:
        result = NSNumberFormatterRoundUp;
        break;
      case UNUM_ROUND_HALFEVEN:
        result = NSNumberFormatterRoundHalfEven;
        break;
      case UNUM_ROUND_HALFDOWN:
        result = NSNumberFormatterRoundHalfDown;
        break;
      case UNUM_ROUND_HALFUP:
        result = NSNumberFormatterRoundHalfUp;
        break;
      default:
        result = NSNumberFormatterRoundHalfUp;
    }
  
  return result;
}

#else

/* Define fake ICU constants so we can use them when ICU is not available.
 */
#define NSToICUFormatStyle(X) X
#define	NSToICUPadPosition(X) X
#define	ICUToNSPadPosition(X) X
#define	NSToICURoundingMode(X) X
#define	ICUToNSRoundingMode(X) X

#define	UNUM_CURRENCY_CODE	0
#define	UNUM_CURRENCY_SYMBOL	0
#define	UNUM_DECIMAL_ALWAYS_SHOWN	0
#define	UNUM_DECIMAL_SEPARATOR_SYMBOL	0
#define	UNUM_EXPONENTIAL_SYMBOL	0
#define	UNUM_FORMAT_WIDTH	0
#define	UNUM_GROUPING_SEPARATOR_SYMBOL	0
#define	UNUM_GROUPING_SIZE	0
#define	UNUM_GROUPING_USED	0
#define	UNUM_INFINITY_SYMBOL	0
#define	UNUM_INTL_CURRENCY_SYMBOL	0
#define	UNUM_LENIENT_PARSE	0
#define	UNUM_MAX_FRACTION_DIGITS	0
#define	UNUM_MAX_INTEGER_DIGITS	0
#define	UNUM_MAX_SIGNIFICANT_DIGITS	0
#define	UNUM_MIN_FRACTION_DIGITS	0
#define	UNUM_MIN_INTEGER_DIGITS	0
#define	UNUM_MIN_SIGNIFICANT_DIGITS	0
#define	UNUM_MINUS_SIGN_SYMBOL	0
#define	UNUM_MONETARY_GROUPING_SEPARATOR_SYMBOL	0
#define	UNUM_MONETARY_SEPARATOR_SYMBOL	0
#define	UNUM_MULTIPLIER	0
#define	UNUM_NAN_SYMBOL	0
#define	UNUM_NEGATIVE_PREFIX	0
#define	UNUM_NEGATIVE_SUFFIX	0
#define	UNUM_PADDING_CHARACTER	0
#define	UNUM_PADDING_POSITION	0
#define	UNUM_PERCENT_SYMBOL	0
#define	UNUM_PERMILL_SYMBOL	0
#define	UNUM_PLUS_SIGN_SYMBOL	0
#define	UNUM_POSITIVE_PREFIX	0
#define	UNUM_POSITIVE_SUFFIX	0
#define	UNUM_ROUNDING_MODE	0
#define	UNUM_SECONDARY_GROUPING_SIZE	0
#define	UNUM_SIGNIFICANT_DIGITS_USED	0
#define	UNUM_ZERO_DIGIT_SYMBOL	0

#endif
 
#define GSInternal              NSNumberFormatterInternal
#include        "GSInternal.h"
GS_PRIVATE_INTERNAL(NSNumberFormatter)

#if GS_NONFRAGILE
@interface NSNumberFormatter (Internal)
#else
@interface	NSNumberFormatterInternal (Methods)
#endif
- (int32_t) attributeForKey: (int)key;
- (NSString*) symbolForKey: (int)key;
- (NSString*) textAttributeForKey: (int)key;
- (void) setAttribute: (int32_t)value forKey: (int)key;
- (void) setSymbol: (NSString*)value forKey: (int)key;
- (void) setTextAttribute: (NSString*)value forKey: (int)key;
@end

#if GS_NONFRAGILE
@implementation NSNumberFormatter (Internal)
#else
@implementation	NSNumberFormatterInternal (Methods)
#endif

- (int32_t) attributeForKey: (int)key
{
  NSAssert(key >= 0
    && key < sizeof(_attributes) / sizeof(*_attributes),
    NSInvalidArgumentException);
  if (_attributes[key] != UNSET_ATTRIBUTE)
    {
      return _attributes[key];
    }
#if GS_USE_ICU == 1
  return unum_getAttribute (_formatter, key);
#else
  return 0;
#endif
}

- (BOOL) boolForKey: (int)key
{
  return [self attributeForKey: key] ? YES : NO;
}

- (NSString*) symbolForKey: (int)key
{
#if GS_USE_ICU == 1
  UChar		buffer[BUFFER_SIZE];
  int32_t	length;
  UErrorCode	err = U_ZERO_ERROR;

  NSAssert(key >= 0
    && key < sizeof(_symbols) / sizeof(*_symbols),
    NSInvalidArgumentException);
  length = unum_getSymbol(_formatter, key, buffer, BUFFER_SIZE, &err);
  if (length > BUFFER_SIZE)
    length = BUFFER_SIZE;
  return [NSString stringWithCharacters: buffer length: length];
#else
  return nil;
#endif
}

- (NSString*) textAttributeForKey: (int)key
{
#if GS_USE_ICU == 1
  UChar		buffer[BUFFER_SIZE];
  int32_t	length;
  UErrorCode	err = U_ZERO_ERROR;

  NSAssert(key >= 0
    && key < sizeof(_textAttributes) / sizeof(*_textAttributes),
    NSInvalidArgumentException);
  length = unum_getTextAttribute(_formatter, key, buffer, BUFFER_SIZE, &err);
  if (length > BUFFER_SIZE)
    length = BUFFER_SIZE;
  return [NSString stringWithCharacters: buffer length: length];
#else
  return nil;
#endif
}

- (void) setAttribute: (int32_t)value forKey: (int)key
{
  NSAssert(key >= 0
    && key < sizeof(_attributes) / sizeof(*_attributes),
    NSInvalidArgumentException);
  _attributes[key] = value;
#if GS_USE_ICU == 1
  unum_setAttribute (_formatter, key, value);
#endif
  return;
}

- (void) setBool: (BOOL)value forKey: (int)key
{
  [self setAttribute: (value ? 1 : 0) forKey: key];
}

- (void) setSymbol: (NSString*)value forKey: (int)key
{
#if GS_USE_ICU == 1
  unichar	buffer[BUFFER_SIZE];
  NSUInteger	length;
  UErrorCode	err = U_ZERO_ERROR;

  NSAssert(key >= 0
    && key < sizeof(_symbols) / sizeof(*_symbols),
    NSInvalidArgumentException);
  ASSIGNCOPY(_symbols[key], value);
  length = [value length];
  if (length > BUFFER_SIZE)
    length = BUFFER_SIZE;
  [value getCharacters: buffer range: NSMakeRange (0, length)];
  unum_setSymbol (_formatter, key, buffer, length, &err);
#endif
  return;
}

- (void) setTextAttribute: (NSString*)value forKey: (int)key
{
#if GS_USE_ICU == 1
  unichar	buffer[BUFFER_SIZE];
  NSUInteger	length;
  UErrorCode	err = U_ZERO_ERROR;

  NSAssert(key >= 0
    && key < sizeof(_textAttributes) / sizeof(*_textAttributes),
    NSInvalidArgumentException);
  ASSIGNCOPY(_textAttributes[key], value);
  length = [value length];
  if (length > BUFFER_SIZE)
    length = BUFFER_SIZE;
  [value getCharacters: buffer range: NSMakeRange (0, length)];
  unum_setTextAttribute (_formatter, key, buffer, length, &err);
#endif
  return;
}
@end

@interface NSNumberFormatter (PrivateMethods)
- (void) _resetUNumberFormat;
- (void) _applyFormatAttributes: (NSString*)aFormat;
- (void) _applyFormatAffixes: (NSString*)aFormat
		     negative: (BOOL)isNegative;
- (NSString*) _pattern;
- (BOOL) _acceptParsed: (id*)anObject
                string: (NSString*)string
                 error: (NSError**)error;
@end

static NSError *
formattingError(NSString *description)
{
  return [NSError errorWithDomain: NSCocoaErrorDomain
    code: NSFormattingError
    userInfo: [NSDictionary dictionaryWithObject: description
					  forKey: NSLocalizedDescriptionKey]];
}

static NSError *
invalidValue(NSString *string)
{
  return formattingError([NSString stringWithFormat:
    @"The value %C%@%C is invalid.", (unichar)0x201C, string, (unichar)0x201D]);
}

static BOOL
integralMultiplier(NSNumber *multiplier, int32_t *value)
{
  double	d = [multiplier doubleValue];

  if (d == floor(d) && fabs(d) < 2147483647.0 && d != 0.0)
    {
      *value = (int32_t)d;
      return YES;
    }
  return NO;
}

@implementation NSNumberFormatter

#if GS_USE_ICU == 1
#define	MYBEHAVIOR	internal->_behavior
#else
#define	MYBEHAVIOR	NSNumberFormatterBehavior10_0
#endif
static NSUInteger _defaultBehavior = NSNumberFormatterBehavior10_4;

- (BOOL) allowsFloats
{
  return _allowsFloats;
}

- (NSAttributedString*) attributedStringForObjectValue: (id)anObject
				 withDefaultAttributes: (NSDictionary*)attr
{
  NSString	*string = [self stringForObjectValue: anObject];
  NSDictionary	*specific = nil;

  if (nil == anObject)
    {
      specific = internal->_textAttributesForNil;
    }
  else if (NO == [anObject isKindOfClass: [NSNumber class]])
    {
      specific = internal->_textAttributesForNotANumber;
    }
  else
    {
      double	d = [anObject doubleValue];

      if ([anObject isEqual: [NSDecimalNumber notANumber]] || isnan(d))
	{
	  specific = internal->_textAttributesForNotANumber;
	}
      else if (isinf(d))
	{
	  specific = (d > 0) ? internal->_textAttributesForPositiveInfinity
	    : internal->_textAttributesForNegativeInfinity;
	}
      else if (0.0 == d && nil != internal->_textAttributesForZero)
	{
	  specific = internal->_textAttributesForZero;
	}
      else if (d > 0)
	{
	  specific = _attributesForPositiveValues;
	}
      else if (d < 0)
	{
	  specific = _attributesForNegativeValues;
	}
    }
  if (nil == string)
    {
      string = @"";
    }
  if (nil != specific)
    {
      NSMutableDictionary	*m;

      m = [NSMutableDictionary dictionaryWithDictionary: attr];
      [m addEntriesFromDictionary: specific];
      attr = m;
    }
  return AUTORELEASE([[NSAttributedString alloc] initWithString: string
						     attributes: attr]);
}

- (NSAttributedString*) attributedStringForNil
{
  return _attributedStringForNil;
}

- (NSAttributedString*) attributedStringForNotANumber
{
  return _attributedStringForNotANumber;
}

- (NSAttributedString*) attributedStringForZero
{
  return _attributedStringForZero;
}

- (id) copyWithZone: (NSZone *)zone
{
  NSNumberFormatter	*o = (NSNumberFormatter*) NSCopyObject(self, 0, zone);

  IF_NO_ARC(RETAIN(o->_negativeFormat);)
  IF_NO_ARC(RETAIN(o->_positiveFormat);)
  IF_NO_ARC(RETAIN(o->_attributesForPositiveValues);)
  IF_NO_ARC(RETAIN(o->_attributesForNegativeValues);)
  IF_NO_ARC(RETAIN(o->_maximum);)
  IF_NO_ARC(RETAIN(o->_minimum);)
  IF_NO_ARC(RETAIN(o->_roundingBehavior);)
  IF_NO_ARC(RETAIN(o->_attributedStringForNil);)
  IF_NO_ARC(RETAIN(o->_attributedStringForNotANumber);)
  IF_NO_ARC(RETAIN(o->_attributedStringForZero);)
  if (0 != internal)
    {
      int	idx;

      GS_COPY_INTERNAL(o, zone)
      GSIVar(o,_settings) = [internal->_settings mutableCopyWithZone: zone];
      IF_NO_ARC(
	[GSIVar(o,_locale) retain];
	for (idx = 0; idx < MAX_SYMBOLS; ++idx)
	  {
	    [GSIVar(o,_symbols)[idx] retain];
	  }
	for (idx = 0; idx < MAX_TEXTATTRIBUTES; ++idx)
	  {
	    [GSIVar(o,_textAttributes)[idx] retain];
	  }
	[GSIVar(o,_multiplier) retain];
	[GSIVar(o,_roundingIncrement) retain];
	[GSIVar(o,_positiveInfinitySymbol) retain];
	[GSIVar(o,_negativeInfinitySymbol) retain];
	[GSIVar(o,_textAttributesForZero) retain];
	[GSIVar(o,_textAttributesForNil) retain];
	[GSIVar(o,_textAttributesForNotANumber) retain];
	[GSIVar(o,_textAttributesForPositiveInfinity) retain];
	[GSIVar(o,_textAttributesForNegativeInfinity) retain];
      )
#if GS_USE_ICU == 1
      {
        UErrorCode err = U_ZERO_ERROR;
        GSIVar(o,_formatter) = unum_clone (internal->_formatter, &err);
      }
#endif
    }
  return o;
}

- (void) dealloc
{
  RELEASE(_negativeFormat);
  RELEASE(_positiveFormat);
  RELEASE(_attributesForPositiveValues);
  RELEASE(_attributesForNegativeValues);
  RELEASE(_maximum);
  RELEASE(_minimum);
  RELEASE(_roundingBehavior);
  RELEASE(_attributedStringForNil);
  RELEASE(_attributedStringForNotANumber);
  RELEASE(_attributedStringForZero);
  if (GS_EXISTS_INTERNAL)
    {
      int idx;

      RELEASE(internal->_locale);
      RELEASE(internal->_settings);
#if GS_USE_ICU == 1
      unum_close (internal->_formatter);
#endif
      for (idx = 0; idx < MAX_SYMBOLS; ++idx)
	{
	  [internal->_symbols[idx] release];
	}
      for (idx = 0; idx < MAX_TEXTATTRIBUTES; ++idx)
	{
	  [internal->_textAttributes[idx] release];
        }
      RELEASE(internal->_multiplier);
      RELEASE(internal->_roundingIncrement);
      RELEASE(internal->_positiveInfinitySymbol);
      RELEASE(internal->_negativeInfinitySymbol);
      RELEASE(internal->_textAttributesForZero);
      RELEASE(internal->_textAttributesForNil);
      RELEASE(internal->_textAttributesForNotANumber);
      RELEASE(internal->_textAttributesForPositiveInfinity);
      RELEASE(internal->_textAttributesForNegativeInfinity);
      GS_DESTROY_INTERNAL(NSNumberFormatter)
    }
  [super dealloc];
}

- (NSString*) decimalSeparator
{
  if (MYBEHAVIOR == NSNumberFormatterBehavior10_4
    || MYBEHAVIOR == NSNumberFormatterBehaviorDefault)
    {
      return [internal symbolForKey: UNUM_DECIMAL_SEPARATOR_SYMBOL];
    }
  else if (MYBEHAVIOR == NSNumberFormatterBehavior10_0)
    {
      if (_decimalSeparator == 0)
        return @"";
      else
        return [NSString stringWithCharacters: &_decimalSeparator length: 1];
    }
  return nil;
}

- (NSString*) editingStringForObjectValue: (id)anObject
{
  return [self stringForObjectValue: anObject];
}

- (void) encodeWithCoder: (NSCoder*)encoder
{
  if ([encoder allowsKeyedCoding])
    {
      NSMutableDictionary	*attributes;
      NSNumberFormatterBehavior	behavior = [self formatterBehavior];
      id			value;

      if (NSNumberFormatterBehavior10_0 == behavior)
        {
          attributes = [NSMutableDictionary dictionary];
          [attributes setObject: [NSNumber numberWithBool:
            _hasThousandSeparators] forKey: @"usesGroupingSeparator"];
          if (nil != _positiveFormat)
            {
              [attributes setObject: _positiveFormat
                             forKey: @"positiveFormat"];
            }
          if (nil != _negativeFormat)
            {
              [attributes setObject: _negativeFormat
                             forKey: @"negativeFormat"];
            }
          if (nil != _attributedStringForZero)
            {
              [attributes setObject: _attributedStringForZero
                             forKey: @"attributedStringForZero"];
            }
        }
      else
        {
          behavior = NSNumberFormatterBehavior10_4;
          attributes = [NSMutableDictionary dictionary];
          if (nil != internal->_settings)
            {
              [attributes addEntriesFromDictionary: internal->_settings];
            }
        }
      /* These are always written, as macOS does. */
      [attributes setObject: [NSNumber numberWithUnsignedInteger: behavior]
                     forKey: @"formatterBehavior"];
      [attributes setObject: [NSNumber numberWithBool: _allowsFloats]
                     forKey: @"allowsFloats"];
      if (nil != (value = [self nilSymbol]))
        {
          [attributes setObject: value forKey: @"nilSymbol"];
        }
      if (nil != (value = [self positiveInfinitySymbol]))
        {
          [attributes setObject: value forKey: @"positiveInfinitySymbol"];
        }
      if (nil != (value = [self negativeInfinitySymbol]))
        {
          [attributes setObject: value forKey: @"negativeInfinitySymbol"];
        }
      [encoder encodeObject: attributes forKey: @"NS.attributes"];

      [encoder encodeBool: _allowsFloats forKey: @"NS.allowsfloats"];
      [encoder encodeBool: _hasThousandSeparators forKey: @"NS.hasthousands"];
      [encoder encodeBool: _localizesFormat forKey: @"NS.localized"];
      [encoder encodeObject: [self decimalSeparator] forKey: @"NS.decimal"];
      [encoder encodeObject: [self thousandSeparator] forKey: @"NS.thousand"];
      [encoder encodeObject: _maximum forKey: @"NS.max"];
      [encoder encodeObject: _minimum forKey: @"NS.min"];
      [encoder encodeObject: _attributedStringForNil forKey: @"NS.nil"];
      [encoder encodeObject: _attributedStringForNotANumber
                     forKey: @"NS.nan"];
      [encoder encodeObject: _attributedStringForZero forKey: @"NS.zero"];
      [encoder encodeObject: _positiveFormat forKey: @"NS.positiveformat"];
      [encoder encodeObject: _negativeFormat forKey: @"NS.negativeformat"];
      [encoder encodeObject: _attributesForPositiveValues
                     forKey: @"NS.positiveattrs"];
      [encoder encodeObject: _attributesForNegativeValues
                     forKey: @"NS.negativeattrs"];
      [encoder encodeObject: _roundingBehavior forKey: @"NS.rounding"];
      return;
    }
  [encoder encodeValueOfObjCType: @encode(BOOL) at: &_hasThousandSeparators];
  [encoder encodeValueOfObjCType: @encode(BOOL) at: &_allowsFloats];
  [encoder encodeValueOfObjCType: @encode(BOOL) at: &_localizesFormat];
  [encoder encodeValueOfObjCType: @encode(unichar) at: &_thousandSeparator];
  [encoder encodeValueOfObjCType: @encode(unichar) at: &_decimalSeparator];

  [encoder encodeObject: _roundingBehavior];
  [encoder encodeObject: _maximum];
  [encoder encodeObject: _minimum];
  [encoder encodeObject: _attributedStringForNil];
  [encoder encodeObject: _attributedStringForNotANumber];
  [encoder encodeObject: _attributedStringForZero];
  [encoder encodeObject: _negativeFormat];
  [encoder encodeObject: _positiveFormat];
  [encoder encodeObject: _attributesForPositiveValues];
  [encoder encodeObject: _attributesForNegativeValues];
  // FIXME: Add new ivars
}

- (NSString*) format
{
  if (_attributedStringForZero != nil)
    {
      return [NSString stringWithFormat: @"%@;%@;%@",
	_positiveFormat, [_attributedStringForZero string], _negativeFormat];
    }
  else
    {
      return [NSString stringWithFormat: @"%@;%@",
	_positiveFormat, _negativeFormat];
    }
}

- (BOOL) getObjectValue: (id*)anObject
              forString: (NSString*)string
       errorDescription: (NSString**)error
{
  if (MYBEHAVIOR == NSNumberFormatterBehavior10_4
    || MYBEHAVIOR == NSNumberFormatterBehaviorDefault)
    {
      BOOL result;
      NSRange range;
      NSError *outError = nil;
      id value = nil;

      string = [string stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([string length] == 0)
        {
          if (anObject)
            *anObject = nil;
          return YES;
        }
      range = NSMakeRange (0, [string length]);
      result = [self getObjectValue: &value
                          forString: string
                              range: &range
                              error: &outError];
      if (result && range.length != [string length])
        {
          result = NO;
          outError = invalidValue(string);
        }
      if (!result && error)
        *error = [outError localizedDescription];
      if (result && anObject)
        *anObject = value;
      
      return result;
    }
  else if (MYBEHAVIOR == NSNumberFormatterBehavior10_0)
    {
      /* FIXME: This is just a quick hack implementation.  */
      NSLog(@"NSNumberFormatter-getObjectValue:forString:... not fully implemented");

      if (nil == string)
        {
          if (0 != error)
	    {
	      *error = _(@"nil string");
	    }
          return NO;
        }

      if (NO == [self allowsFloats] && [string rangeOfString: @"."].length > 0)
        {
          if (0 != error)
	    {
	      *error = _(@"Floating Point not allowed");
	    }
          return NO;
        }

      /* Just assume nothing else has been setup and do a simple conversion. */
      if ([self hasThousandSeparators])
        {
          NSRange range;
          
          range = [string rangeOfString: [self thousandSeparator]];
          if (range.length != 0)
            {
	      string = AUTORELEASE([string mutableCopy]);
	      [(NSMutableString*)string replaceOccurrencesOfString:
	        [self thousandSeparator]
	        withString: @""
	        options: 0
	        range: NSMakeRange(0, [string length])];
	    }
        }

      if (anObject)
        {
          NSDictionary *locale;
          
          locale = [NSDictionary dictionaryWithObject: [self decimalSeparator] 
			         forKey: NSDecimalSeparator];
          *anObject = [NSDecimalNumber decimalNumberWithString: string
				       locale: locale];
          if (*anObject)
            {
	      return YES;
	    }
        }
    }

  return NO;
}

- (BOOL) hasThousandSeparators
{
  return _hasThousandSeparators;
}

- (id) init
{
  if (nil != (self = [super init]))
    {
      id	o;
      int 	idx;
      
      GS_CREATE_INTERNAL(NSNumberFormatter)
      
      _allowsFloats = YES;
      _decimalSeparator = '.';
      _thousandSeparator = ',';
      _hasThousandSeparators = YES;
      o = [[NSAttributedString alloc] initWithString: @""];
      [self setAttributedStringForNil: o];
      RELEASE(o);
      o = [[NSAttributedString alloc] initWithString: @"NaN"];
      [self setAttributedStringForNotANumber: o];
      RELEASE(o);
      
      internal->_behavior = _defaultBehavior;
      internal->_locale = RETAIN([NSLocale currentLocale]);
      internal->_style = NSNumberFormatterNoStyle;

      /* Set all attributes to UNSET_ATTRIBUTE before resetting the
       * formatter.  When resetting them, unset values will be skipped.
       */
      for (idx = 0; idx < MAX_ATTRIBUTES; ++idx)
	internal->_attributes[idx] = UNSET_ATTRIBUTE;
      internal->_positiveInfinitySymbol
	= [[NSString alloc] initWithFormat: @"+%C", (unichar)0x221E];
      internal->_negativeInfinitySymbol
	= [[NSString alloc] initWithFormat: @"-%C", (unichar)0x221E];
      
      [self _resetUNumberFormat];
#if GS_USE_ICU == 1
      if (internal->_formatter == NULL)
	{
	  RELEASE(self);
	  return nil;
	}
#endif
    }  
  return self;
}

- (id) initWithCoder: (NSCoder*)decoder
{
  NSDictionary	*attributes;

  /* We can call our -init method to set up default values, then
   * override settings with information from the archive.
   */
  if (nil == (self = [self init]))
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"Failed to initialise number formatter"];
    }

  if ([decoder allowsKeyedCoding])
    {
      attributes = [decoder decodeObjectForKey: @"NS.attributes"];
      if (NO == [attributes isKindOfClass: [NSDictionary class]])
        {
          attributes = nil;
        }
      /* With the 10.4 behaviour NS.attributes holds every setting, and
       * the 10.0 keys only repeat some of them for older readers.
       */
      if (nil != attributes
        && [[attributes objectForKey: @"formatterBehavior"] intValue]
        == NSNumberFormatterBehavior10_0)
        {
          [self setFormatterBehavior: NSNumberFormatterBehavior10_0];
        }
      if (nil == attributes
        || [self formatterBehavior] == NSNumberFormatterBehavior10_0)
        {
	  if ([decoder containsValueForKey: @"NS.allowsfloats"])
	    {
	      [self setAllowsFloats:
		[decoder decodeBoolForKey: @"NS.allowsfloats"]];
	    }
	  if ([decoder containsValueForKey: @"NS.decimal"])
	    {
	      [self setDecimalSeparator:
		[decoder decodeObjectForKey: @"NS.decimal"]];
	    }
	  if ([decoder containsValueForKey: @"NS.hasthousands"])
	    {
	      [self setHasThousandSeparators:
		[decoder decodeBoolForKey: @"NS.hasthousands"]];
	    }
	  if ([decoder containsValueForKey: @"NS.localized"])
	    {
	      [self setLocalizesFormat:
		[decoder decodeBoolForKey: @"NS.localized"]];
	    }
	  if ([decoder containsValueForKey: @"NS.max"])
	    {
	      [self setMaximum: [decoder decodeObjectForKey: @"NS.max"]];
	    }
	  if ([decoder containsValueForKey: @"NS.min"])
	    {
	      [self setMinimum: [decoder decodeObjectForKey: @"NS.min"]];
	    }
	  if ([decoder containsValueForKey: @"NS.nan"])
	    {
	      [self setAttributedStringForNotANumber:
		[decoder decodeObjectForKey: @"NS.nan"]];
	    }
	  if ([decoder containsValueForKey: @"NS.negativeattrs"])
	    {
	      [self setTextAttributesForNegativeValues:
		[decoder decodeObjectForKey: @"NS.negativeattrs"]];
	    }
	  if ([decoder containsValueForKey: @"NS.negativeformat"])
	    {
	      [self setNegativeFormat:
		[decoder decodeObjectForKey: @"NS.negativeformat"]];
	    }
	  if ([decoder containsValueForKey: @"NS.nil"])
	    {
	      [self setAttributedStringForNil:
		[decoder decodeObjectForKey: @"NS.nil"]];
	    }
	  if ([decoder containsValueForKey: @"NS.positiveattrs"])
	    {
	      [self setTextAttributesForPositiveValues:
		[decoder decodeObjectForKey: @"NS.positiveattrs"]];
	    }
	  if ([decoder containsValueForKey: @"NS.positiveformat"])
	    {
	      [self setPositiveFormat:
		[decoder decodeObjectForKey: @"NS.positiveformat"]];
	    }
	  if ([decoder containsValueForKey: @"NS.rounding"])
	    {
	      [self setRoundingBehavior:
		[decoder decodeObjectForKey: @"NS.rounding"]];
	    }
	  if ([decoder containsValueForKey: @"NS.thousand"])
	    {
	      [self setThousandSeparator:
		[decoder decodeObjectForKey: @"NS.thousand"]];
	    }
	  if ([decoder containsValueForKey: @"NS.zero"])
	    {
	      [self setAttributedStringForZero:
		[decoder decodeObjectForKey: @"NS.zero"]];
	    }
        }
      if (nil != attributes)
        {
          GSPrivateSetFormatterAttributes(self, attributes,
            [NSArray arrayWithObjects: @"formatterBehavior", @"locale",
              @"numberStyle", nil]);
        }
    }
  else
    {
      [decoder decodeValueOfObjCType: @encode(BOOL)
				  at: &_hasThousandSeparators];
      [decoder decodeValueOfObjCType: @encode(BOOL) at: &_allowsFloats];
      [decoder decodeValueOfObjCType: @encode(BOOL) at: &_localizesFormat];
      [decoder decodeValueOfObjCType: @encode(unichar) at: &_thousandSeparator];
      [decoder decodeValueOfObjCType: @encode(unichar) at: &_decimalSeparator];

      [decoder decodeValueOfObjCType: @encode(id) at: &_roundingBehavior];
      [decoder decodeValueOfObjCType: @encode(id) at: &_maximum];
      [decoder decodeValueOfObjCType: @encode(id) at: &_minimum];
      [decoder decodeValueOfObjCType: @encode(id) at: &_attributedStringForNil];
      [decoder decodeValueOfObjCType: @encode(id)
	                          at: &_attributedStringForNotANumber];
      [decoder decodeValueOfObjCType: @encode(id)
				  at: &_attributedStringForZero];
      [decoder decodeValueOfObjCType: @encode(id) at: &_negativeFormat];
      [decoder decodeValueOfObjCType: @encode(id) at: &_positiveFormat];
      [decoder decodeValueOfObjCType: @encode(id)
	                          at: &_attributesForPositiveValues];
      [decoder decodeValueOfObjCType: @encode(id)
	                          at: &_attributesForNegativeValues];
      // FIXME: add new ivars
    }
  return self;
}

- (BOOL) isPartialStringValid: (NSString*)partialString
	     newEditingString: (NSString**)newString
	     errorDescription: (NSString**)error
{
  // FIXME
  if (newString != NULL)
    {
      *newString = partialString;
    }
  if (error)
    {
      *error = nil;
    }

  return YES;
}

- (BOOL) localizesFormat
{
  return _localizesFormat;
}

- (NSNumber*) maximum
{
  return _maximum;
}

- (NSNumber*) minimum
{
  return _minimum;
}

- (NSString*) negativeFormat
{
  NSString	*pattern;
  NSRange	r;

  if (nil != _negativeFormat || MYBEHAVIOR == NSNumberFormatterBehavior10_0)
    {
      return _negativeFormat;
    }
  pattern = [self _pattern];
  r = [pattern rangeOfString: @";"];
  if (r.length > 0)
    {
      return [pattern substringFromIndex: NSMaxRange(r)];
    }
  return [self positiveFormat];
}

- (NSString*) positiveFormat
{
  NSString	*pattern;
  NSRange	r;

  if (nil != _positiveFormat || MYBEHAVIOR == NSNumberFormatterBehavior10_0)
    {
      return _positiveFormat;
    }
  pattern = [self _pattern];
  r = [pattern rangeOfString: @";"];
  if (r.length > 0)
    {
      return [pattern substringToIndex: r.location];
    }
  return pattern;
}

- (NSDecimalNumberHandler*) roundingBehavior
{
  return _roundingBehavior;
}

- (void) setAllowsFloats: (BOOL)flag
{
  _allowsFloats = flag;
}

/* The attributes of a string such as the one for nil. */
static NSDictionary *
attributesOf(NSAttributedString *s)
{
  NSDictionary	*attributes = nil;

  if ([s length] > 0)
    {
      attributes = [s attributesAtIndex: 0 effectiveRange: NULL];
    }
  return [attributes count] > 0 ? attributes : nil;
}

static NSAttributedString *
attributedString(NSString *s, NSDictionary *attributes)
{
  if (nil == s)
    {
      return nil;
    }
  return AUTORELEASE([[NSAttributedString alloc] initWithString: s
						     attributes: attributes]);
}

- (void) setAttributedStringForNil: (NSAttributedString*)newAttributedString
{
  ASSIGN(_attributedStringForNil, newAttributedString);
  ASSIGNCOPY(internal->_textAttributesForNil,
    attributesOf(newAttributedString));
}

- (void) setAttributedStringForNotANumber:
  (NSAttributedString*)newAttributedString
{
  ASSIGN(_attributedStringForNotANumber, newAttributedString);
  ASSIGNCOPY(internal->_textAttributesForNotANumber,
    attributesOf(newAttributedString));
#if GS_USE_ICU == 1
  if (nil != newAttributedString)
    {
      [internal setSymbol: [newAttributedString string]
		   forKey: UNUM_NAN_SYMBOL];
    }
#endif
}

- (void) setAttributedStringForZero: (NSAttributedString*)newAttributedString
{
  ASSIGN(_attributedStringForZero, newAttributedString);
  if (nil != newAttributedString)
    {
      ASSIGNCOPY(internal->_textAttributesForZero,
	attributesOf(newAttributedString));
    }
}

- (void) setDecimalSeparator: (NSString*)newSeparator
{
  GSPrivateFormatterRecord(&internal->_settings, @"decimalSeparator",
    newSeparator);
  if (MYBEHAVIOR == NSNumberFormatterBehavior10_4
    || MYBEHAVIOR == NSNumberFormatterBehaviorDefault)
    {
      [internal setSymbol: newSeparator
		    forKey: UNUM_DECIMAL_SEPARATOR_SYMBOL];
    }
  else if (MYBEHAVIOR == NSNumberFormatterBehavior10_0)
    {
      if ([newSeparator length] > 0)
        _decimalSeparator = [newSeparator characterAtIndex: 0];
      else
        _decimalSeparator = 0;
    }
}

- (void) setFormat: (NSString*)aFormat
{
  NSRange	r;

  r = [aFormat rangeOfString: @";"];
  if (r.length == 0)
    {
      [self setPositiveFormat: aFormat];
      [self setNegativeFormat: [@"-" stringByAppendingString: aFormat]];
    }
  else
    {
      [self setPositiveFormat: [aFormat substringToIndex: r.location]];
      aFormat = [aFormat substringFromIndex: NSMaxRange(r)];
      r = [aFormat rangeOfString: @";"];
      if (r.length == 0)
	{
	  [self setNegativeFormat: aFormat];
	}
      else
	{
	  RELEASE(_attributedStringForZero);
	  _attributedStringForZero = [[NSAttributedString alloc] initWithString:
	    [aFormat substringToIndex: r.location]];
	  [self setNegativeFormat: [aFormat substringFromIndex: NSMaxRange(r)]];
	}
    }

  /* Apply the format's digit positions, grouping and literal
   * affixes to the ICU formatter so that the 10_4 behavior honours
   * the format.  The format used to be stored but never applied to
   * ICU, which truncated all fractional digits (UNUM_MAX_FRACTION_DIGITS
   * stays 0 from -init).  The digit positions and grouping come from
   * the positive section; the literal prefix and suffix come from each
   * section separately, so a negative section such as "-(#,##0.00)"
   * still prints its parentheses.
   */
  if (MYBEHAVIOR == NSNumberFormatterBehavior10_4
    || MYBEHAVIOR == NSNumberFormatterBehaviorDefault)
    {
      [self _applyFormatAttributes: _positiveFormat];
      [self _applyFormatAffixes: _negativeFormat negative: YES];
    }
}

- (void) setHasThousandSeparators: (BOOL)flag
{
  _hasThousandSeparators = flag;
}

- (void) setLocalizesFormat: (BOOL)flag
{
  _localizesFormat = flag;
}

- (void) setMaximum: (NSNumber*)aMaximum
{
  GSPrivateFormatterRecord(&internal->_settings, @"maximum", aMaximum);
  // FIXME: NSNumberFormatterBehavior10_4
  ASSIGN(_maximum, aMaximum);
}

- (void) setMinimum: (NSNumber*)aMinimum
{
  GSPrivateFormatterRecord(&internal->_settings, @"minimum", aMinimum);
  // FIXME: NSNumberFormatterBehavior10_4
  ASSIGN(_minimum, aMinimum);
}

- (void) setNegativeFormat: (NSString*)aFormat
{
  GSPrivateFormatterRecord(&internal->_settings, @"negativeFormat", aFormat);
  ASSIGNCOPY(_negativeFormat, aFormat);
  if (MYBEHAVIOR != NSNumberFormatterBehavior10_0)
    {
      [self _resetUNumberFormat];
    }
}

- (void) setPositiveFormat: (NSString*)aFormat
{
  GSPrivateFormatterRecord(&internal->_settings, @"positiveFormat", aFormat);
  ASSIGNCOPY(_positiveFormat, aFormat);
  if (MYBEHAVIOR != NSNumberFormatterBehavior10_0)
    {
      [self _resetUNumberFormat];
    }
}

- (void) setRoundingBehavior: (NSDecimalNumberHandler*)newRoundingBehavior
{
  ASSIGN(_roundingBehavior, newRoundingBehavior);
}

- (void) setTextAttributesForNegativeValues: (NSDictionary*)newAttributes
{
  GSPrivateFormatterRecord(&internal->_settings, @"textAttributesForNegativeValues",
    newAttributes);
  ASSIGN(_attributesForNegativeValues, newAttributes);
}

- (void) setTextAttributesForPositiveValues: (NSDictionary*)newAttributes
{
  GSPrivateFormatterRecord(&internal->_settings, @"textAttributesForPositiveValues",
    newAttributes);
  ASSIGN(_attributesForPositiveValues, newAttributes);
}

- (void) setThousandSeparator: (NSString*)newSeparator
{
  if ([newSeparator length] > 0)
    _thousandSeparator = [newSeparator characterAtIndex: 0];
  else
    _thousandSeparator = 0;
}

- (NSString*) stringForObjectValue: (id)anObject
{
  NSDecimalNumber *zeroNumber;
  NSDecimalNumber *nanNumber;
  NSAttributedString *attrStr;
  
  // Handle nil objects
  if (nil == anObject)
    {
      attrStr = [self attributedStringForNil];
      if (attrStr != nil)
        {
          return [attrStr string];
        }
      return @"";
    }
  
  // Handle non-NSNumber objects
  if (![anObject isKindOfClass: [NSNumber class]])
    {
      attrStr = [self attributedStringForNotANumber];
      if (attrStr != nil)
        {
          return [attrStr string];
        }
      return @"";
    }
  
  // Handle NaN
  nanNumber = [NSDecimalNumber notANumber];
  if ([anObject isEqual: nanNumber] || isnan([anObject doubleValue]))
    {
      attrStr = [self attributedStringForNotANumber];
      if (attrStr != nil)
        {
          return [attrStr string];
        }
      return @"";
    }
  
  // Handle zero
  zeroNumber = [NSDecimalNumber zero];
  if ([anObject isEqual: zeroNumber])
    {
      attrStr = [self attributedStringForZero];
      if (attrStr != nil)
        {
          return [attrStr string];
        }
      // Fall through to normal formatting if no special zero string is set
    }

  // Handle infinities
  if (isinf([anObject doubleValue]))
    {
      return ([anObject doubleValue] > 0)
	? [self positiveInfinitySymbol] : [self negativeInfinitySymbol];
    }
  
  if (MYBEHAVIOR == NSNumberFormatterBehaviorDefault
    || MYBEHAVIOR == NSNumberFormatterBehavior10_4)
    {
#if GS_USE_ICU == 1

#define STRING_FROM_NUMBER(function, number) do \
  { \
    UErrorCode err = U_ZERO_ERROR; \
    int32_t len; \
    NSString *result; \
    \
    len = function (internal->_formatter, number, buffer, \
      BUFFER_SIZE, NULL, &err); \
    if (len > BUFFER_SIZE) \
      len = BUFFER_SIZE; \
    result = [NSString stringWithCharacters: buffer length: len]; \
    return result; \
  } while (0)

      /* This is quite inefficient.  See the GSUText stuff for how
       * to use ICU 4.6 UText objects as NSStrings.  This saves us from
       * needing to do a load of O(n) things.  In 4.6, these APIs in ICU
       * haven't been updated to use UText (so we have to use the UChar buffer
       * approach), but they probably will be in the future.  We should
       * revisit this code when they have been.
       */
      UChar buffer[BUFFER_SIZE];
      int32_t	m;

      if (nil != internal->_multiplier
        && NO == integralMultiplier(internal->_multiplier, &m))
        {
          anObject = [NSNumber numberWithDouble:
            [anObject doubleValue] * [internal->_multiplier doubleValue]];
        }
      
      /* FIXME: What to do with unsigned types?
       *
       * The only unsigned case we actually need to worry about is unsigned
       * long long - all of the others are stored as signed values.  We're now
       * falling through to the double case for this, which will lose us some
       * precision, but hopefully not matter too much...
       */
      switch ([anObject objCType][0])
        {
          case _C_LNG_LNG:
            STRING_FROM_NUMBER(unum_formatInt64, [anObject longLongValue]);
            break;
          case _C_INT:
            STRING_FROM_NUMBER(unum_format, [anObject intValue]);
            break;
          /* Note: This case is probably wrong: the compiler doesn't generate B
           * for bool, it generates C or c (depending on the platform).  I
           * don't think it matters, because we don't bother with anything
           * smaller than int for NSNumbers
	   */
#if defined(_C_BOOL) && (!defined(__GNUC__) || __GNUC__ > 2)
          case _C_BOOL:
            STRING_FROM_NUMBER(unum_format, (int)[anObject boolValue]);
            break;
#endif
          /* If it's not a type encoding that we recognise, let the receiver
           * cast it to a double, which probably has enough precision for what
           * we need.  This needs testing with NSDecimalNumber though, because
           * I managed to break stuff last time I did anything with NSNumber by
           * forgetting that NSDecimalNumber existed...
           */
          default:
          case _C_DBL:
            STRING_FROM_NUMBER(unum_formatDouble, [anObject doubleValue]);
            break;
          case _C_FLT:
            STRING_FROM_NUMBER(unum_formatDouble,
	      (double)[anObject floatValue]);
            break;
        }
#endif
    }
  else if (MYBEHAVIOR == NSNumberFormatterBehavior10_0)
    {
      NSMutableDictionary	*locale;
      NSCharacterSet	*formattingCharacters;
      NSCharacterSet	*placeHolders;
      NSString		*prefix;
      NSString		*suffix;
      NSString		*wholeString;
      NSString		*fracPad = nil;
      NSString		*fracPartString;
      NSMutableString	*intPartString;
      NSMutableString	*formattedNumber;
      NSRange		prefixRange;
      NSRange		decimalPlaceRange;
      NSRange		suffixRange;
      NSRange		intPartRange;
      NSMutableString	*intPad;
      NSDecimal		representativeDecimal;
      NSDecimal		roundedDecimal;
      NSDecimalNumber	*roundedNumber;
      NSDecimalNumber	*intPart;
      NSDecimalNumber	*fracPart;
      int		decimalPlaces = 0;
      BOOL		displayThousandsSeparators = NO;
      BOOL		displayFractionalPart = NO;
      BOOL		negativeNumber = NO;
      NSString		*useFormat;
      NSString		*defaultDecimalSeparator = nil;
      NSString		*defaultThousandsSeparator = nil;

      if (_localizesFormat)
        {
          NSDictionary *defaultLocale = GSDomainFromDefaultLocale();

          defaultDecimalSeparator 
	    = [defaultLocale objectForKey: NSDecimalSeparator];
          defaultThousandsSeparator 
	    = [defaultLocale objectForKey: NSThousandsSeparator];
        }

      if (defaultDecimalSeparator == nil)
        {
          defaultDecimalSeparator = @".";
        }
      if (defaultThousandsSeparator == nil)
        {
          defaultThousandsSeparator = @",";
        }
      formattingCharacters = [NSCharacterSet
        characterSetWithCharactersInString: @"0123456789#.,_"];
      placeHolders = [NSCharacterSet 
        characterSetWithCharactersInString: @"0123456789#_"];
      
      useFormat = _positiveFormat;
      if ([(NSNumber*)anObject compare: [NSDecimalNumber zero]]
        == NSOrderedAscending)
        {
          useFormat = _negativeFormat;
          negativeNumber = YES;
        }

      // if no format specified, use the same default that Cocoa does
      if (nil == useFormat)
        {
          useFormat = [NSString stringWithFormat: @"%@#%@###%@##",
	    negativeNumber ? @"-" : @"",
	    defaultThousandsSeparator,
	    defaultDecimalSeparator];
        }

      prefixRange = [useFormat rangeOfCharacterFromSet: formattingCharacters];
      if (NSNotFound != prefixRange.location)
        {
          prefix = [useFormat substringToIndex: prefixRange.location];
        }
      else
        {
          prefix = @"";
        }

      locale = [NSMutableDictionary dictionaryWithCapacity: 3];
      [locale setObject: @"" forKey: NSThousandsSeparator];
      [locale setObject: @"" forKey: NSDecimalSeparator];

      //should also set NSDecimalDigits?
      
      if ([self hasThousandSeparators]
        && (0 != [useFormat rangeOfString: defaultThousandsSeparator].length))
        {
          displayThousandsSeparators = YES;
        }

      if (NSNotFound
	!= [useFormat rangeOfString: defaultDecimalSeparator].location)
        {
          decimalPlaceRange = [useFormat rangeOfString: defaultDecimalSeparator
			           options: NSBackwardsSearch];
          if (NSMaxRange(decimalPlaceRange) == [useFormat length])
            {
              decimalPlaces = 0;
            }
          else
            {
              while ([placeHolders characterIsMember:
		[useFormat characterAtIndex: NSMaxRange(decimalPlaceRange)]])
                {
                  decimalPlaceRange.length++;
                  if (NSMaxRange(decimalPlaceRange) == [useFormat length])
                    break;
                }
              decimalPlaces=decimalPlaceRange.length -= 1;
              decimalPlaceRange.location += 1;
              fracPad = [useFormat substringWithRange:decimalPlaceRange];
            } 
          if (0 != decimalPlaces)
            displayFractionalPart = YES;
        }

      representativeDecimal = [anObject decimalValue];
      NSDecimalRound(&roundedDecimal, &representativeDecimal, decimalPlaces,
        NSRoundPlain);
      roundedNumber =
        [NSDecimalNumber decimalNumberWithDecimal: roundedDecimal];

      /* Arguably this fiddling could be done by GSDecimalString() but I
       * thought better to leave that behaviour as it is and provide the
       * desired prettification here
       */
      if (negativeNumber)
        roundedNumber = [roundedNumber decimalNumberByMultiplyingBy:
          (NSDecimalNumber*)[NSDecimalNumber numberWithInt: -1]];
      intPart = (NSDecimalNumber*)
        [NSDecimalNumber numberWithInt: (int)[roundedNumber doubleValue]];
      fracPart = [roundedNumber decimalNumberBySubtracting: intPart];
      intPartString
        = AUTORELEASE([[intPart descriptionWithLocale: locale] mutableCopy]);
      
      //sort out the padding for the integer part
      //
      // The integer part of the format runs from the first formatting
      // character up to (but not including) the decimal separator.  The
      // old code extended the pad over the decimal separator, so a format
      // like "0.00" padded the integer part to two characters.
      {
        NSUInteger	intPartEnd;
        NSUInteger	nextFormatCharLoc;

        intPartEnd = [useFormat length];
        if (NSNotFound
	  != [useFormat rangeOfString: defaultDecimalSeparator].location)
          {
            intPartEnd
	      = [useFormat rangeOfString: defaultDecimalSeparator].location;
          }

        intPartRange = [useFormat rangeOfCharacterFromSet: placeHolders];
        if (intPartRange.location != NSNotFound)
          {
            nextFormatCharLoc = intPartRange.location;
            /* Extend the range over the consecutive placeholder and
             * thousands-separator characters that follow the first
             * placeholder, but never past the decimal separator.
             */
            while (nextFormatCharLoc < intPartEnd
	      && ([placeHolders characterIsMember:
		    [useFormat characterAtIndex: nextFormatCharLoc]]
		  || [[useFormat substringWithRange:
		      NSMakeRange(nextFormatCharLoc, 1)] isEqual:
		  defaultThousandsSeparator]))
              {
                nextFormatCharLoc++;
              }
            intPartRange.length = nextFormatCharLoc - intPartRange.location;
          }
        intPad = [[[useFormat substringWithRange: intPartRange]
	mutableCopy] autorelease];
        [intPad replaceOccurrencesOfString: defaultThousandsSeparator
          withString: @""
          options: 0
          range: NSMakeRange(0, [intPad length])];
        [intPad replaceOccurrencesOfString: @"#"
          withString: @""
          options: NSAnchoredSearch
          range: NSMakeRange(0, [intPad length])];
        if ([intPad length] > [intPartString length])
          {
            NSRange		ipRange;

            ipRange =
              NSMakeRange(0, [intPad length] - [intPartString length]);
            [intPartString insertString:
              [intPad substringWithRange: ipRange] atIndex: 0];
            [intPartString replaceOccurrencesOfString: @"_"
	    withString: @" "
	    options: 0
	    range: NSMakeRange(0, [intPartString length])];
            [intPartString replaceOccurrencesOfString: @"#"
	    withString: @"0"
	    options: 0
	    range: NSMakeRange(0, [intPartString length])];
          }
      }
      // fix the thousands separators up
      if (displayThousandsSeparators && [intPartString length] > 3)
        {
          int index = [intPartString length];

          while (0 < (index -= 3))
	    {
	      [intPartString insertString: [self thousandSeparator]
				  atIndex: index];
	    }
        }

      formattedNumber = [intPartString mutableCopy];

      //fix up the fractional part
      if (displayFractionalPart)
        {
          NSMutableString	*ms;
          NSUInteger	mandatoryFracDigits = 0;
          NSUInteger	i;

          /* Count the mandatory ('0') digit positions in the format's
           * fractional part.  If there are none, every fractional digit
           * is optional and a zero fraction must not be displayed at all
           * (Cocoa shows "1" rather than "1." or "1.0" for the format
           * "0.#" applied to 1).
           */
          for (i = 0; i < [fracPad length]; i++)
            {
              if ([fracPad characterAtIndex: i] == '0')
                mandatoryFracDigits++;
            }

          fracPart = [fracPart decimalNumberByMultiplyingByPowerOf10:
            decimalPlaces];
          ms = [[fracPart descriptionWithLocale: locale] mutableCopy];

          if (0 == mandatoryFracDigits)
            {
              /* Check whether the fraction is zero: the only digit that
               * can appear is '0' (the value was rounded and the
               * separator/thousands characters were stripped by the
               * locale above). */
              BOOL fracIsZero = ([ms length] > 0);

              for (i = 0; i < [ms length]; i++)
                {
                  if ([ms characterAtIndex: i] != '0')
                    {
                      fracIsZero = NO;
                      break;
                    }
                }

              if (fracIsZero)
                {
                  /* Zero fraction with only optional digit positions:
                   * do not display the fractional part at all. */
                  [ms release];
                  displayFractionalPart = NO;
                }
            }

          if (displayFractionalPart)
            {
              if ([fracPad length] > [ms length])
                {
                  NSRange fpRange;

                  fpRange = NSMakeRange([ms length],
                    ([fracPad length] - [ms length]));
                  [ms insertString:
                    [fracPad substringWithRange: fpRange] atIndex: 0];
                  [ms replaceOccurrencesOfString: @"#"
                    withString: @""
                    options: (NSBackwardsSearch | NSAnchoredSearch)
                    range: NSMakeRange(0, [ms length])];
                  [ms replaceOccurrencesOfString: @"#"
                    withString: @"0"
                    options: 0
                    range: NSMakeRange(0, [ms length])];
                  [ms replaceOccurrencesOfString: @"_"
                    withString: @" "
                    options: 0
                    range: NSMakeRange(0, [ms length])];
                }
              if (0 == mandatoryFracDigits)
                {
                  /* All fraction positions are optional ('#'): strip
                   * trailing zeros so that, for example, the format
                   * "#,###.##" shows 1.1 rather than 1.10.  Mandatory
                   * ('0') positions keep their zeros. */
                  [ms replaceOccurrencesOfString: @"0"
                    withString: @""
                    options: (NSBackwardsSearch | NSAnchoredSearch)
                    range: NSMakeRange(0, [ms length])];
                }
              fracPartString = AUTORELEASE(ms);
              [formattedNumber appendString: [self decimalSeparator]];
              [formattedNumber appendString: fracPartString];
            }
        }
      /*FIXME - the suffix doesn't behave the same as on Mac OS X.
       * Our suffix is everything which follows the final formatting
       * character.  Cocoa's suffix is everything which isn't a
       * formatting character nor in the prefix
       */
      suffixRange = [useFormat rangeOfCharacterFromSet: formattingCharacters
        options: NSBackwardsSearch];
      suffix = [useFormat substringFromIndex: NSMaxRange(suffixRange)];
      wholeString = [[prefix stringByAppendingString: formattedNumber]
        stringByAppendingString: suffix];
      [formattedNumber release];
      return wholeString;
    }
  return nil;
}

- (NSDictionary*) textAttributesForNegativeValues
{
  return _attributesForNegativeValues;
}

- (NSDictionary*) textAttributesForPositiveValues
{
  return _attributesForPositiveValues;
}

- (NSString*) thousandSeparator
{
  if (!_thousandSeparator)
    return @"";
  else
    return [NSString stringWithCharacters: &_thousandSeparator length: 1];
}

- (NSString *) stringFromNumber: (NSNumber *)number
{
// This is a 10.4 and above method and should not work with earlier version.
  return [self stringForObjectValue: number];
}

- (NSNumber *) numberFromString: (NSString *)string
{
  id	result = nil;

  if (MYBEHAVIOR == NSNumberFormatterBehavior10_0
    || NO == [self getObjectValue: &result
			forString: string
		 errorDescription: NULL])
    {
      return nil;
    }
  return result;
}


- (void) setFormatterBehavior: (NSNumberFormatterBehavior)behavior
{
  if (NSNumberFormatterBehavior10_4 == behavior
    || NSNumberFormatterBehavior10_0 == behavior
    || NSNumberFormatterBehaviorDefault == behavior)
    {
      internal->_behavior = behavior;
    }
}

- (NSNumberFormatterBehavior)formatterBehavior
{
  return internal->_behavior;
}

+ (void) setDefaultFormatterBehavior: (NSNumberFormatterBehavior)behavior
{
  if (NSNumberFormatterBehavior10_0 == behavior)
    {
      _defaultBehavior = behavior;
    }
  else if (NSNumberFormatterBehavior10_4 == behavior
    || NSNumberFormatterBehaviorDefault == behavior)
    {
      _defaultBehavior = NSNumberFormatterBehavior10_4;
    }
  else
    {
      _defaultBehavior = behavior;	// Yeuch ... but OSX accepts any value
    }
}

+ (NSNumberFormatterBehavior) defaultFormatterBehavior
{
  return _defaultBehavior;
}

- (void) setNumberStyle: (NSNumberFormatterStyle) style
{
  if (style != internal->_style)
    {
      GSPrivateFormatterRecord(&internal->_settings, @"numberStyle",
        [NSNumber numberWithInteger: style]);
    }
  internal->_style = style;
  [self _resetUNumberFormat];
}

- (NSNumberFormatterStyle) numberStyle
{
  return internal->_style;
}

- (void) setGeneratesDecimalNumbers: (BOOL) flag
{
  GSPrivateFormatterRecord(&internal->_settings, @"generatesDecimalNumbers",
    [NSNumber numberWithBool: flag]);
  internal->_genDecimal = flag;
}

- (BOOL) generatesDecimalNumbers
{
  return internal->_genDecimal; // FIXME
}

- (void) setLocale: (NSLocale *)locale
{
  GSPrivateFormatterRecord(&internal->_settings, @"locale", locale);
  if (nil == locale)
    {
      locale = [NSLocale currentLocale];
    }
  if (NO == [locale isEqual: internal->_locale])
    {
      ASSIGN(internal->_locale, locale);
      [self _resetUNumberFormat];
    }
}

- (NSLocale *) locale
{
  return internal->_locale;
}


- (void) setRoundingIncrement: (NSNumber *) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"roundingIncrement", number);
  ASSIGNCOPY(internal->_roundingIncrement, number);
#if GS_USE_ICU == 1
  unum_setDoubleAttribute (internal->_formatter, UNUM_ROUNDING_INCREMENT,
    [number doubleValue]);
#endif
}

- (NSNumber *) roundingIncrement
{
#if GS_USE_ICU == 1
  double value = unum_getDoubleAttribute (internal->_formatter, UNUM_ROUNDING_INCREMENT);
  return [NSNumber numberWithDouble: value];
#else
  return nil;
#endif
}

- (void) setRoundingMode: (NSNumberFormatterRoundingMode) mode
{
  GSPrivateFormatterRecord(&internal->_settings, @"roundingMode",
    [NSNumber numberWithInteger: mode]);
  [internal setAttribute: NSToICURoundingMode(mode) forKey: UNUM_ROUNDING_MODE];
}

- (NSNumberFormatterRoundingMode) roundingMode
{
  return ICUToNSRoundingMode([internal attributeForKey: UNUM_ROUNDING_MODE]);
}


- (void) setFormatWidth: (NSUInteger) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"formatWidth",
    [NSNumber numberWithUnsignedInteger: number]);
  [internal setAttribute: number forKey: UNUM_FORMAT_WIDTH];
}

- (NSUInteger) formatWidth
{
  return (NSUInteger)[internal attributeForKey: UNUM_FORMAT_WIDTH];
}

- (void) setMultiplier: (NSNumber *) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"multiplier", number);
  ASSIGNCOPY(internal->_multiplier, number);
  [self _resetUNumberFormat];
}

- (NSNumber *) multiplier
{
  return internal->_multiplier;
}


- (void) setPercentSymbol: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"percentSymbol", string);
  [internal setSymbol: string forKey: UNUM_PERCENT_SYMBOL];
}

- (NSString *) percentSymbol
{
  return [internal symbolForKey: UNUM_PERCENT_SYMBOL];
}

- (void) setPerMillSymbol: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"perMillSymbol", string);
  [internal setSymbol: string forKey: UNUM_PERMILL_SYMBOL];
}

- (NSString *) perMillSymbol
{
  return [internal symbolForKey: UNUM_PERMILL_SYMBOL];
}

- (void) setMinusSign: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"minusSign", string);
  [internal setSymbol: string forKey: UNUM_MINUS_SIGN_SYMBOL];
}

- (NSString *) minusSign
{
  return [internal symbolForKey: UNUM_MINUS_SIGN_SYMBOL];
}

- (void) setPlusSign: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"plusSign", string);
  [internal setSymbol: string forKey: UNUM_PLUS_SIGN_SYMBOL];
}

- (NSString *) plusSign
{
  return [internal symbolForKey: UNUM_PLUS_SIGN_SYMBOL];
}

- (void) setExponentSymbol: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"exponentSymbol", string);
  [internal setSymbol: string forKey: UNUM_EXPONENTIAL_SYMBOL];
}

- (NSString *) exponentSymbol
{
  return [internal symbolForKey: UNUM_EXPONENTIAL_SYMBOL];
}

- (void) setZeroSymbol: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"zeroSymbol", string);
  [self setAttributedStringForZero:
    attributedString(string, internal->_textAttributesForZero)];
}

- (NSString *) zeroSymbol
{
  return [_attributedStringForZero string];
}

- (void) setNilSymbol: (NSString *) string
{
  NSDictionary	*attributes = internal->_textAttributesForNil;

  [self setAttributedStringForNil: attributedString(string, attributes)];
  ASSIGNCOPY(internal->_textAttributesForNil, attributes);
}

- (NSString *) nilSymbol
{
  return [_attributedStringForNil string];
}

- (void) setNotANumberSymbol: (NSString *) string
{
  NSDictionary	*attributes = internal->_textAttributesForNotANumber;

  GSPrivateFormatterRecord(&internal->_settings, @"notANumberSymbol", string);

  [self setAttributedStringForNotANumber:
    attributedString(string, attributes)];
  ASSIGNCOPY(internal->_textAttributesForNotANumber, attributes);
}

- (NSString *) notANumberSymbol
{
  return [_attributedStringForNotANumber string];
}

- (void) setNegativeInfinitySymbol: (NSString *) string
{
  ASSIGNCOPY(internal->_negativeInfinitySymbol, string);
}

- (NSString *) negativeInfinitySymbol
{
  return internal->_negativeInfinitySymbol;
}

- (void) setPositiveInfinitySymbol: (NSString *) string
{
  ASSIGNCOPY(internal->_positiveInfinitySymbol, string);
}

- (NSString *) positiveInfinitySymbol
{
  return internal->_positiveInfinitySymbol;
}


- (void) setCurrencySymbol: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"currencySymbol", string);
  [internal setSymbol: string forKey: UNUM_CURRENCY_SYMBOL];
}

- (NSString *) currencySymbol
{
  return [internal symbolForKey: UNUM_CURRENCY_SYMBOL];
}

- (void) setCurrencyCode: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"currencyCode", string);
  [internal setTextAttribute: string forKey: UNUM_CURRENCY_CODE];
}

- (NSString *) currencyCode
{
  return [internal textAttributeForKey: UNUM_CURRENCY_CODE];
}

- (void) setInternationalCurrencySymbol: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"internationalCurrencySymbol",
    string);
  [internal setSymbol: string forKey: UNUM_INTL_CURRENCY_SYMBOL];
}

- (NSString *) internationalCurrencySymbol
{
  return [internal symbolForKey: UNUM_INTL_CURRENCY_SYMBOL];
}


- (void) setPositivePrefix: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"positivePrefix", string);
  [internal setTextAttribute: string forKey: UNUM_POSITIVE_PREFIX];
}

- (NSString *) positivePrefix
{
  return [internal textAttributeForKey: UNUM_POSITIVE_PREFIX];
}

- (void) setPositiveSuffix: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"positiveSuffix", string);
  [internal setTextAttribute: string forKey: UNUM_POSITIVE_SUFFIX];
}

- (NSString *) positiveSuffix
{
  return [internal textAttributeForKey: UNUM_POSITIVE_SUFFIX];
}

- (void) setNegativePrefix: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"negativePrefix", string);
  [internal setTextAttribute: string forKey: UNUM_NEGATIVE_PREFIX];
}

- (NSString *) negativePrefix
{
  return [internal textAttributeForKey: UNUM_NEGATIVE_PREFIX];
}

- (void) setNegativeSuffix: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"negativeSuffix", string);
  [internal setTextAttribute: string forKey: UNUM_NEGATIVE_SUFFIX];
}

- (NSString *) negativeSuffix
{
  return [internal textAttributeForKey: UNUM_NEGATIVE_SUFFIX];
}


- (void) setTextAttributesForZero: (NSDictionary *) newAttributes
{
  GSPrivateFormatterRecord(&internal->_settings, @"textAttributesForZero",
    newAttributes);
  ASSIGNCOPY(internal->_textAttributesForZero, newAttributes);
  if (nil != _attributedStringForZero)
    {
      ASSIGN(_attributedStringForZero, attributedString(
	[_attributedStringForZero string], newAttributes));
    }
}

- (NSDictionary *) textAttributesForZero
{
  return internal->_textAttributesForZero;
}

- (void) setTextAttributesForNil: (NSDictionary *) newAttributes
{
  GSPrivateFormatterRecord(&internal->_settings, @"textAttributesForNil",
    newAttributes);
  ASSIGNCOPY(internal->_textAttributesForNil, newAttributes);
  ASSIGN(_attributedStringForNil, attributedString(
    [_attributedStringForNil string], newAttributes));
}

- (NSDictionary *) textAttributesForNil
{
  return internal->_textAttributesForNil;
}

- (void) setTextAttributesForNotANumber: (NSDictionary *) newAttributes
{
  GSPrivateFormatterRecord(&internal->_settings, @"textAttributesForNotANumber",
    newAttributes);
  ASSIGNCOPY(internal->_textAttributesForNotANumber, newAttributes);
  ASSIGN(_attributedStringForNotANumber, attributedString(
    [_attributedStringForNotANumber string], newAttributes));
}

- (NSDictionary *) textAttributesForNotANumber
{
  return internal->_textAttributesForNotANumber;
}

- (void) setTextAttributesForPositiveInfinity: (NSDictionary *) newAttributes
{
  GSPrivateFormatterRecord(&internal->_settings, @"textAttributesForPositiveInfinity",
    newAttributes);
  ASSIGNCOPY(internal->_textAttributesForPositiveInfinity, newAttributes);
}

- (NSDictionary *) textAttributesForPositiveInfinity
{
  return internal->_textAttributesForPositiveInfinity;
}

- (void) setTextAttributesForNegativeInfinity: (NSDictionary *) newAttributes
{
  GSPrivateFormatterRecord(&internal->_settings, @"textAttributesForNegativeInfinity",
    newAttributes);
  ASSIGNCOPY(internal->_textAttributesForNegativeInfinity, newAttributes);
}

- (NSDictionary *) textAttributesForNegativeInfinity
{
  return internal->_textAttributesForNegativeInfinity;
}


- (void) setGroupingSeparator: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"groupingSeparator", string);
  [internal setSymbol: string forKey: UNUM_GROUPING_SEPARATOR_SYMBOL];
}

- (NSString *) groupingSeparator
{
  return [internal symbolForKey: UNUM_GROUPING_SEPARATOR_SYMBOL];
}

- (void) setUsesGroupingSeparator: (BOOL)flag
{
  GSPrivateFormatterRecord(&internal->_settings, @"usesGroupingSeparator",
    [NSNumber numberWithBool: flag]);
#if GS_USE_ICU == 1
  [internal setBool: flag forKey: UNUM_GROUPING_USED];
#else
  return;
#endif
}

- (BOOL) usesGroupingSeparator
{
  return [internal boolForKey: UNUM_GROUPING_USED];
}

- (void) setAlwaysShowsDecimalSeparator: (BOOL)flag
{
  GSPrivateFormatterRecord(&internal->_settings, @"alwaysShowsDecimalSeparator",
    [NSNumber numberWithBool: flag]);
#if GS_USE_ICU == 1
  [internal setBool: flag forKey: UNUM_DECIMAL_ALWAYS_SHOWN];
#else
  return;
#endif
}

- (BOOL) alwaysShowsDecimalSeparator
{
  return [internal boolForKey: UNUM_DECIMAL_ALWAYS_SHOWN];
}

- (void) setCurrencyDecimalSeparator: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"currencyDecimalSeparator",
    string);
  [internal setSymbol: string forKey: UNUM_MONETARY_SEPARATOR_SYMBOL];
}

- (NSString *) currencyDecimalSeparator
{
  return [internal symbolForKey: UNUM_MONETARY_SEPARATOR_SYMBOL];
}

- (void) setGroupingSize: (NSUInteger) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"groupingSize",
    [NSNumber numberWithUnsignedInteger: number]);
  [internal setAttribute: number forKey: UNUM_GROUPING_SIZE];
}

- (NSUInteger) groupingSize
{
#if GS_USE_ICU == 1
  return (NSUInteger)[internal attributeForKey: UNUM_GROUPING_SIZE];
#else
  return 3;
#endif
}

- (void) setSecondaryGroupingSize: (NSUInteger) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"secondaryGroupingSize",
    [NSNumber numberWithUnsignedInteger: number]);
  [internal setAttribute: number forKey: UNUM_SECONDARY_GROUPING_SIZE];
}

- (NSUInteger) secondaryGroupingSize
{
#if GS_USE_ICU == 1
  return (NSUInteger)[internal attributeForKey: UNUM_SECONDARY_GROUPING_SIZE];
#else
  return 3;
#endif
}


- (void) setPaddingCharacter: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"paddingCharacter", string);
  [internal setTextAttribute: string forKey: UNUM_PADDING_CHARACTER];
}

- (NSString *) paddingCharacter
{
  return [internal textAttributeForKey: UNUM_PADDING_CHARACTER];
}

- (void) setPaddingPosition: (NSNumberFormatterPadPosition) position
{
  GSPrivateFormatterRecord(&internal->_settings, @"paddingPosition",
    [NSNumber numberWithInteger: position]);
  [internal setAttribute: NSToICUPadPosition(position)
		  forKey: UNUM_PADDING_POSITION];
}

- (NSNumberFormatterPadPosition) paddingPosition
{
  return ICUToNSPadPosition([internal attributeForKey: UNUM_PADDING_POSITION]);
}


- (void) setMinimumIntegerDigits: (NSUInteger) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"minimumIntegerDigits",
    [NSNumber numberWithUnsignedInteger: number]);
  [internal setAttribute: number forKey: UNUM_MIN_INTEGER_DIGITS];
}

- (NSUInteger) minimumIntegerDigits
{
  return (NSUInteger)[internal attributeForKey: UNUM_MIN_INTEGER_DIGITS];
}

- (void) setMinimumFractionDigits: (NSUInteger) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"minimumFractionDigits",
    [NSNumber numberWithUnsignedInteger: number]);
  [internal setAttribute: number forKey: UNUM_MIN_FRACTION_DIGITS];
}

- (NSUInteger) minimumFractionDigits
{
  return (NSUInteger)[internal attributeForKey: UNUM_MIN_FRACTION_DIGITS];
}

- (void) setMaximumIntegerDigits: (NSUInteger) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"maximumIntegerDigits",
    [NSNumber numberWithUnsignedInteger: number]);
  [internal setAttribute: number forKey: UNUM_MAX_INTEGER_DIGITS];
}

- (NSUInteger) maximumIntegerDigits
{
  return (NSUInteger)[internal attributeForKey: UNUM_MAX_INTEGER_DIGITS];
}

- (void) setMaximumFractionDigits: (NSUInteger) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"maximumFractionDigits",
    [NSNumber numberWithUnsignedInteger: number]);
  [internal setAttribute: number forKey: UNUM_MAX_FRACTION_DIGITS];
}

- (NSUInteger) maximumFractionDigits
{
  return (NSUInteger)[internal attributeForKey: UNUM_MAX_FRACTION_DIGITS];
}


- (BOOL) getObjectValue: (out id *) anObject
              forString: (NSString *) aString
                  range: (NSRange *) rangep
                  error: (out NSError **) error
{
#if GS_USE_ICU == 1
  BOOL result;
  BOOL genDec = [self generatesDecimalNumbers];
  NSUInteger inLen;
  int32_t parsePos = rangep->location;
  UChar inBuffer[BUFFER_SIZE];
  UErrorCode err = U_ZERO_ERROR;
  
  inLen = [aString length];
  if (inLen > BUFFER_SIZE)
    inLen = BUFFER_SIZE;
  [aString getCharacters: inBuffer range: NSMakeRange(0, inLen)];
  
  if (genDec)  // Generate decimal number?  This should be the default.
    {
#if U_ICU_VERSION_MAJOR_NUM > 4 \
  || (U_ICU_VERSION_MAJOR_NUM == 4 && U_ICU_VERSION_MINOR_NUM >= 4)
      int32_t outLen;
      char outBuffer[BUFFER_SIZE];
      
      outLen = 
        unum_parseDecimal (internal->_formatter, inBuffer, inLen, &parsePos,
          outBuffer, BUFFER_SIZE-1, &err);
      if (U_SUCCESS(err))
        {
          NSString *outStr = [NSString stringWithCString: outBuffer
                                                  length: outLen];
          *anObject = [NSDecimalNumber decimalNumberWithString: outStr];
          result = YES;
        }
#else
      double output;

      output =
        unum_parseDouble (internal->_formatter, inBuffer, inLen, &parsePos,
          &err);
      if (U_SUCCESS(err))
        {
          *anObject = [NSDecimalNumber decimalNumberWithDecimal:
            [[NSNumber numberWithDouble: output] decimalValue]];
          result = YES;
        }
#endif
      else
        {
          if (error)
            *error = [NSError errorWithDomain: @"NSNumberFormatterParseError"
                                         code: err
                                     userInfo: nil];
          *anObject = nil;
          *rangep = NSMakeRange (rangep->location, parsePos);
          result = NO;
        }
    }
  else  // If not generating NSDecimalNumber use unum_parseDouble()
    {
      double output;
      
      output = 
        unum_parseDouble (internal->_formatter, inBuffer, inLen, &parsePos,
          &err);
      if (U_SUCCESS(err))
        {
          *anObject = [NSNumber numberWithDouble: output];
          result = YES;
        }
      else
        {
          if (error)
            *error = [NSError errorWithDomain: @"NSNumberFormatterParseError"
                                         code: err
                                     userInfo: nil];
          *anObject = nil;
          *rangep = NSMakeRange (rangep->location, parsePos);
          result = NO;
        }
    }

  if (result)
    {
      *rangep = NSMakeRange (rangep->location, parsePos - rangep->location);
      result = [self _acceptParsed: anObject
			    string: [aString substringWithRange: *rangep]
			     error: error];
    }
  else
    {
      NSString	*s = [aString substringFromIndex: rangep->location];
      id	special = nil;
      NSString	*symbol = nil;

      if ([s isEqual: [self zeroSymbol]])
        {
          special = genDec ? [NSDecimalNumber zero]
            : [NSNumber numberWithInt: 0];
          symbol = [self zeroSymbol];
        }
      else if ([s isEqual: [self positiveInfinitySymbol]])
        {
          special = [NSNumber numberWithDouble: INFINITY];
          symbol = [self positiveInfinitySymbol];
        }
      else if ([s isEqual: [self negativeInfinitySymbol]])
        {
          special = [NSNumber numberWithDouble: -INFINITY];
          symbol = [self negativeInfinitySymbol];
        }
      else if ([s length] > 0 && [s isEqual: [self nilSymbol]])
        {
          special = [NSNull null];
          symbol = [self nilSymbol];
        }
      if (nil != special)
        {
          *anObject = (special == [NSNull null]) ? nil : special;
          *rangep = NSMakeRange (rangep->location, [symbol length]);
          if (error)
            *error = nil;
          result = YES;
        }
      else if (error)
        {
          *error = invalidValue([aString substringWithRange: *rangep]);
        }
    }
  
  return result;
#else
  return NO;
#endif
}



- (void) setUsesSignificantDigits: (BOOL)flag
{
  GSPrivateFormatterRecord(&internal->_settings, @"usesSignificantDigits",
    [NSNumber numberWithBool: flag]);
#if GS_USE_ICU == 1
  [internal setBool: flag forKey: UNUM_SIGNIFICANT_DIGITS_USED];
#else
  return;
#endif
}

- (BOOL) usesSignificantDigits
{
  return [internal boolForKey: UNUM_SIGNIFICANT_DIGITS_USED];
}

- (void) setMinimumSignificantDigits: (NSUInteger) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"minimumSignificantDigits",
    [NSNumber numberWithUnsignedInteger: number]);
  [internal setAttribute: number forKey: UNUM_MIN_SIGNIFICANT_DIGITS];
}

- (NSUInteger) minimumSignificantDigits
{
  return (NSUInteger)[internal attributeForKey: UNUM_MIN_SIGNIFICANT_DIGITS];
}

- (void) setMaximumSignificantDigits: (NSUInteger) number
{
  GSPrivateFormatterRecord(&internal->_settings, @"maximumSignificantDigits",
    [NSNumber numberWithUnsignedInteger: number]);
  [internal setAttribute: number forKey: UNUM_MAX_SIGNIFICANT_DIGITS];
}

- (NSUInteger) maximumSignificantDigits
{
  return (NSUInteger)[internal attributeForKey: UNUM_MAX_SIGNIFICANT_DIGITS];
}


- (void) setCurrencyGroupingSeparator: (NSString *) string
{
  GSPrivateFormatterRecord(&internal->_settings, @"currencyGroupingSeparator",
    string);
  [internal setSymbol: string forKey: UNUM_MONETARY_GROUPING_SEPARATOR_SYMBOL];
}

- (NSString *) currencyGroupingSeparator
{
  return [internal symbolForKey: UNUM_MONETARY_GROUPING_SEPARATOR_SYMBOL];
}


- (void) setLenient: (BOOL)flag
{
  GSPrivateFormatterRecord(&internal->_settings, @"lenient",
    [NSNumber numberWithBool: flag]);
  [internal setBool: flag forKey: UNUM_LENIENT_PARSE];
}

- (BOOL) isLenient
{
  return [internal boolForKey: UNUM_LENIENT_PARSE];
}


- (void) setPartialStringValidationEnabled: (BOOL) enabled
{
  GSPrivateFormatterRecord(&internal->_settings, @"partialStringValidationEnabled",
    [NSNumber numberWithBool: enabled]);
  internal->_partialStringValidation = (enabled ? YES : NO);
}

- (BOOL) isPartialStringValidationEnabled
{
  return internal->_partialStringValidation;
}


+ (NSString *) localizedStringFromNumber: (NSNumber *) num
    numberStyle: (NSNumberFormatterStyle) localizationStyle
{
#if GS_USE_ICU == 1
  NSNumberFormatter *fmt;
  NSString *result;
  
  fmt = [[NSNumberFormatter alloc] init];
  [fmt setLocale: [NSLocale currentLocale]];
  [fmt setNumberStyle: localizationStyle];
  
  result = [fmt stringFromNumber: num];
  RELEASE(fmt);
  return result;
#else
  return nil;
#endif
}

@end

@implementation NSNumberFormatter (PrivateMethods)
- (void) _resetUNumberFormat
{
#if GS_USE_ICU == 1
  unichar               buffer[BUFFER_SIZE];
  NSUInteger            length;
  UNumberFormatStyle    style;
  UErrorCode            err = U_ZERO_ERROR;
  const char            *cLocaleId;
  int32_t               idx;
  
  if (internal->_formatter)
    {
      unum_close(internal->_formatter);
    } 
  cLocaleId = [[internal->_locale localeIdentifier] UTF8String];
  style = NSToICUFormatStyle (internal->_style);
  internal->_formatter = unum_open (style, NULL, 0, cLocaleId, NULL, &err);
  if (U_FAILURE(err))
    {
      internal->_formatter = NULL;
      return;
    }
  if (NSNumberFormatterNoStyle == internal->_style)
    {
      unum_setAttribute (internal->_formatter, UNUM_MAX_FRACTION_DIGITS, 0);
      unum_setAttribute (internal->_formatter, UNUM_MAX_INTEGER_DIGITS, 42);
      unum_setAttribute (internal->_formatter, UNUM_GROUPING_USED, 0);
      unum_setAttribute (internal->_formatter, UNUM_GROUPING_SIZE, 0);
    }
  if (MYBEHAVIOR != NSNumberFormatterBehavior10_0
    && (nil != _positiveFormat || nil != _negativeFormat))
    {
      NSString	*pattern = _positiveFormat;

      if (nil == pattern)
        {
          pattern = [self _pattern];
          if ([pattern rangeOfString: @";"].length > 0)
            {
              pattern = [pattern substringToIndex:
                [pattern rangeOfString: @";"].location];
            }
        }
      if (nil != _negativeFormat)
        {
          pattern = [NSString stringWithFormat: @"%@;%@",
            pattern, _negativeFormat];
        }
      length = [pattern length];
      if (length > BUFFER_SIZE)
        {
          length = BUFFER_SIZE;
        }
      [pattern getCharacters: buffer range: NSMakeRange (0, length)];
      err = U_ZERO_ERROR;
      unum_applyPattern (internal->_formatter, 0, buffer, length,
        NULL, &err);
      err = U_ZERO_ERROR;
    }
  // Reset all properties
  for (idx = 0; idx < MAX_SYMBOLS; ++idx)
    {
      if (nil != internal->_symbols[idx])
	{
	  length = [internal->_symbols[idx] length];
	  if (length > BUFFER_SIZE)
            {
              length = BUFFER_SIZE;
            }
	  [internal->_symbols[idx] getCharacters: buffer
					   range: NSMakeRange (0, length)];
	  unum_setSymbol (internal->_formatter, idx, buffer, length, &err);
	}
    }

  for (idx = 0; idx < MAX_TEXTATTRIBUTES; ++idx)
    {
      if (nil != internal->_textAttributes[idx])
	{
	  length = [internal->_textAttributes[idx] length];
	  if (length > BUFFER_SIZE)
            {
              length = BUFFER_SIZE;
            }
	  [internal->_textAttributes[idx] getCharacters: buffer
            range: NSMakeRange (0, length)];
	  unum_setTextAttribute
	    (internal->_formatter, idx, buffer, length, &err);
	}
    }

  for (idx = 0; idx < MAX_ATTRIBUTES; ++idx)
    {
      if (internal->_attributes[idx] != UNSET_ATTRIBUTE)
	{
          unum_setAttribute (internal->_formatter, idx,
	    internal->_attributes[idx]);
	}
    }

  if (nil != internal->_multiplier)
    {
      int32_t	m;

      if (NO == integralMultiplier(internal->_multiplier, &m))
        {
          m = 1;
        }
      unum_setAttribute (internal->_formatter, UNUM_MULTIPLIER, m);
    }
  if (nil != internal->_roundingIncrement)
    {
      unum_setDoubleAttribute (internal->_formatter, UNUM_ROUNDING_INCREMENT,
        [internal->_roundingIncrement doubleValue]);
    }
#else
  return;
#endif
}

/* Extract the digit positions and grouping implied by a format
 * string and apply them to the ICU formatter.  This makes the
 * 10_4 behavior honour -setFormat: (previously the format was
 * stored but never applied, so all fractional digits were
 * truncated).
 */
- (void) _applyFormatAttributes: (NSString*)aFormat
{
#if GS_USE_ICU == 1
  NSUInteger	i;
  NSUInteger	length;
  NSUInteger	intDigits = 0;	/* digit positions before separator */
  NSUInteger	reqIntDigits = 0;	/* '0' positions before separator */
  NSUInteger	fracDigits = 0;
  NSUInteger	reqFracDigits = 0;
  NSUInteger	firstStruct = NSNotFound; /* first digit/separator position */
  NSUInteger	lastStruct = 0;	/* last digit/separator position + 1 */
  BOOL		seenSeparator = NO;
  BOOL		hasGrouping = NO;

  if (nil == aFormat || 0 == [aFormat length])
    {
      return;
    }

  length = [aFormat length];
  for (i = 0; i < length; i++)
    {
      unichar c = [aFormat characterAtIndex: i];

      if (c == '0' || c == '#')
	{
	  if (seenSeparator)
	    {
	      fracDigits++;
	      if (c == '0')
		reqFracDigits++;
	    }
	  else
	    {
	      intDigits++;
	      if (c == '0')
		reqIntDigits++;
	    }
	  if (NSNotFound == firstStruct)
	    firstStruct = i;
	  lastStruct = i + 1;
	}
      else if (c == _decimalSeparator)
	{
	  seenSeparator = YES;
	  if (NSNotFound == firstStruct)
	    firstStruct = i;
	  lastStruct = i + 1;
	}
      else if (c == _thousandSeparator)
	{
	  hasGrouping = YES;
	  if (NSNotFound == firstStruct)
	    firstStruct = i;
	  lastStruct = i + 1;
	}
    }

  /* The format must provide at least one digit position,
   * otherwise it is not a numeric format we can interpret.
   */
  if (0 == intDigits && 0 == fracDigits)
    {
      return;
    }

  /* The '0' positions are mandatory digit positions; the '#' positions
   * are optional.  Only the mandatory positions bound the minimum number
   * of digits.  The format does not bound the maximum number of integer
   * digits (a format like "#,##0" must still print 1234), so we leave
   * UNUM_MAX_INTEGER_DIGITS at its ICU default.  For the fraction, the
   * mandatory positions set the minimum and the total number of positions
   * sets the maximum.
   */
  [internal setAttribute: (int32_t)reqIntDigits
		    forKey: UNUM_MIN_INTEGER_DIGITS];
  [internal setAttribute: (int32_t)reqFracDigits
		    forKey: UNUM_MIN_FRACTION_DIGITS];
  [internal setAttribute: (int32_t)fracDigits
		    forKey: UNUM_MAX_FRACTION_DIGITS];
  if (hasGrouping)
    {
      /* A formatter opened without a style (NSNumberFormatterNoStyle maps
       * to ICU's UNUM_IGNORE) has no grouping size, so setting
       * UNUM_GROUPING_USED alone would not group anything.  Query the
       * locale's default grouping size from a temporary decimal formatter
       * and apply it, unless a grouping size has already been set.
       */
      if (0 == [internal attributeForKey: UNUM_GROUPING_SIZE])
	{
	  UErrorCode	    err = U_ZERO_ERROR;
	  UNumberFormat *tmp;
	  const char     *cLocaleId
	    = [[internal->_locale localeIdentifier] UTF8String];
	  int32_t	    gsize = 0;

	  /* unum_open() may report a warning (e.g. U_USING_DEFAULT_WARNING)
	   * even though the formatter is usable, so only treat a genuine
	   * failure as an error here.
	   */
	  tmp = unum_open (UNUM_DECIMAL, NULL, 0, cLocaleId, NULL, &err);
	  if (NULL != tmp)
	    {
	      gsize = unum_getAttribute (tmp, UNUM_GROUPING_SIZE);
	      unum_close (tmp);
	    }
	  if (gsize <= 0)
	    {
	      /* The locale provides no grouping size (this happens for the
	       * POSIX/C locale, which ICU reports as en_US_POSIX).  The
	       * format explicitly requests grouping, so fall back to the
	       * standard grouping size of 3, matching the 10_0 behavior.
	       */
	      gsize = 3;
	    }
	  [internal setAttribute: gsize forKey: UNUM_GROUPING_SIZE];
	}
      [internal setBool: YES forKey: UNUM_GROUPING_USED];
    }

  /* Any characters before the first digit/separator position are a
   * literal prefix and any characters after the last one are a literal
   * suffix; apply them so that formats such as "0%" keep their "%" and
   * "-(#,##0.00)" keeps its parentheses.
   */
  if (NSNotFound != firstStruct && firstStruct > 0)
    {
      [internal setTextAttribute: [aFormat substringToIndex: firstStruct]
  		 forKey: UNUM_POSITIVE_PREFIX];
    }
  if (lastStruct < length)
    {
      [internal setTextAttribute: [aFormat substringFromIndex: lastStruct]
  		 forKey: UNUM_POSITIVE_SUFFIX];
    }
#endif
}

//--------------------------------------------------------------------
/* Extract the literal prefix and suffix of a format section and apply
 * them as the negative affixes, so that a negative section such as
 * "-(#,##0.00)" prints its parentheses.  The digit positions and
 * grouping are shared with the positive section (ICU has only one set
 * of digit attributes), so only the affixes are taken from here.
 */
- (void) _applyFormatAffixes: (NSString*)aFormat
		     negative: (BOOL)isNegative
{
#if GS_USE_ICU == 1
  NSUInteger	i;
  NSUInteger	length;
  NSUInteger	firstStruct = NSNotFound;
  NSUInteger	lastStruct = 0;

  if (nil == aFormat || 0 == [aFormat length])
    {
      return;
    }

  length = [aFormat length];
  for (i = 0; i < length; i++)
    {
      unichar c = [aFormat characterAtIndex: i];

      if (c == '0' || c == '#' || c == _decimalSeparator
	  || c == _thousandSeparator)
	{
	  if (NSNotFound == firstStruct)
	    firstStruct = i;
	  lastStruct = i + 1;
	}
    }

  /* Without a digit position this is not a numeric section we can
   * interpret; leave the affixes alone.
   */
  if (NSNotFound == firstStruct)
    {
      return;
    }

  if (firstStruct > 0)
    {
      [internal setTextAttribute: [aFormat substringToIndex: firstStruct]
  		 forKey: isNegative ? UNUM_NEGATIVE_PREFIX
  			      : UNUM_POSITIVE_PREFIX];
    }
  if (lastStruct < length)
    {
      [internal setTextAttribute: [aFormat substringFromIndex: lastStruct]
  		 forKey: isNegative ? UNUM_NEGATIVE_SUFFIX
  			      : UNUM_POSITIVE_SUFFIX];
    }
#endif
}

- (BOOL) _acceptParsed: (id*)anObject
                string: (NSString*)string
                 error: (NSError**)error
{
  id		value = *anObject;
  NSNumber	*multiplier = internal->_multiplier;
  int32_t	m;

  if (nil != multiplier && NO == integralMultiplier(multiplier, &m))
    {
      if ([value isKindOfClass: [NSDecimalNumber class]])
        {
          value = [value decimalNumberByDividingBy:
            [NSDecimalNumber decimalNumberWithDecimal:
              [multiplier decimalValue]]];
        }
      else
        {
          value = [NSNumber numberWithDouble:
            [value doubleValue] / [multiplier doubleValue]];
        }
    }
  if (NO == _allowsFloats)
    {
      double	d = [value doubleValue];

      if (d != floor(d))
        {
          if (error)
            *error = invalidValue(string);
          *anObject = nil;
          return NO;
        }
    }
  if (nil != _minimum
    && [(NSNumber*)value compare: _minimum] == NSOrderedAscending)
    {
      if (error)
        *error = formattingError([NSString stringWithFormat:
          @"The value %@ is too small.", value]);
      *anObject = nil;
      return NO;
    }
  if (nil != _maximum
    && [(NSNumber*)value compare: _maximum] == NSOrderedDescending)
    {
      if (error)
        *error = formattingError([NSString stringWithFormat:
          @"The value %@ is too large.", value]);
      *anObject = nil;
      return NO;
    }
  *anObject = value;
  return YES;
}

- (NSString*) _pattern
{
#if GS_USE_ICU == 1
  UChar		buffer[BUFFER_SIZE];
  UErrorCode	err = U_ZERO_ERROR;
  int32_t	length;

  if (NULL == internal->_formatter)
    {
      return nil;
    }
  length = unum_toPattern (internal->_formatter, 0, buffer, BUFFER_SIZE,
    &err);
  if (U_FAILURE(err))
    {
      return nil;
    }
  if (length > BUFFER_SIZE)
    {
      length = BUFFER_SIZE;
    }
  return [NSString stringWithCharacters: buffer length: length];
#else
  return nil;
#endif
}
@end
