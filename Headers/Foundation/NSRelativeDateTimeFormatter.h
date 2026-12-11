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

#ifndef _NSRelativeDateTimeFormatter_h_GNUSTEP_BASE_INCLUDE
#define _NSRelativeDateTimeFormatter_h_GNUSTEP_BASE_INCLUDE

#import <Foundation/NSFormatter.h>
#import <Foundation/NSDate.h>

#if OS_API_VERSION(MAC_OS_X_VERSION_10_15, GS_API_LATEST)

/**
 * Controls whether relative dates use numeric quantities or named expressions.
 * The wording depends on the receiver's locale.
 */
typedef NS_ENUM(NSInteger, NSRelativeDateTimeFormatterStyle) {
  /** Uses numeric expressions, such as "1 day ago" or "in 2 weeks".
   * This is the default style.
   */
  NSRelativeDateTimeFormatterStyleNumeric = 0,
  /** Uses named expressions, such as "yesterday", "today", or "tomorrow",
   * when available in the locale.  Otherwise uses a numeric expression.
   */
  NSRelativeDateTimeFormatterStyleNamed = 1
};

/**
 * Controls the representation of quantities and unit names in relative phrases.
 * Examples below illustrate English output; abbreviations, spacing, and number
 * words depend on the locale and its available localization data.
 */
typedef NS_ENUM(NSInteger, NSRelativeDateTimeFormatterUnitsStyle) {
  /** Uses digits and full unit names, such as "2 months ago".
   * This is the default units style.
   */
  NSRelativeDateTimeFormatterUnitsStyleFull = 0,
  /** Spells out quantities, such as "two months ago". */
  NSRelativeDateTimeFormatterUnitsStyleSpellOut = 1,
  /** Uses shortened unit names, such as "2 mo. ago". */
  NSRelativeDateTimeFormatterUnitsStyleShort = 2,
  /** Uses the locale's narrow unit forms, such as "2mo ago". */
  NSRelativeDateTimeFormatterUnitsStyleAbbreviated = 3
};

@class NSCalendar, NSDateComponents, NSLocale;

/**
 * Formats a relative date or time as a localized phrase describing a single
 * unit, such as "2 hours ago" or "tomorrow".  Use
 * -localizedStringForDate:relativeToDate: to compare two dates,
 * -localizedStringFromTimeInterval: to describe an offset from now, or
 * -localizedStringFromDateComponents: to supply a quantity and unit directly.
 * These phrases are intended for standalone display; inserting them into a
 * larger sentence may require different grammar in some languages.
 *
 * <p>The default settings are NSRelativeDateTimeFormatterStyleNumeric,
 * NSRelativeDateTimeFormatterUnitsStyleFull, and NSFormattingContextUnknown.
 * Unless explicitly set, the calendar and locale are the autoupdating current
 * values.  The calendar determines date arithmetic, including time-zone and
 * daylight-saving transitions; the locale determines the output language and
 * number and unit representations.  The formatting context controls
 * locale-dependent capitalization.</p>
 *
 * <p>For example, with an English locale, components whose day value is -1
 * produce "1 day ago" in numeric style and "yesterday" in named style.
 * Named expressions are used only when the locale provides them.  Exact
 * wording may vary with the localization data installed on the system.</p>
 *
 * <p>This formatter supports copying and keyed and unkeyed coding of its
 * settings.  Parsing is not supported: the inherited
 * -getObjectValue:forString:errorDescription: method returns NO, sets the
 * output object to nil, and supplies an error description when the respective
 * output pointers are non-NULL.</p>
 *
 * <p>GNUstep requires ICU 57 or later for formatting.  Without that support,
 * requests that would produce a phrase return nil.  An empty or unsupported
 * set of date components still produces an empty string.</p>
 */
GS_EXPORT_CLASS
@interface NSRelativeDateTimeFormatter : NSFormatter
{
  NSCalendar *_calendar;
  NSLocale *_locale;
  NSRelativeDateTimeFormatterStyle _dateTimeStyle;
  NSRelativeDateTimeFormatterUnitsStyle _unitsStyle;
  NSFormattingContext _formattingContext;
}

/**
 * Returns the calendar used to calculate differences between dates.
 * Defaults to [NSCalendar+autoupdatingCurrentCalendar].
 */
- (NSCalendar *) calendar;

/**
 * Sets the calendar used for date arithmetic, including its time zone and
 * week settings.  The receiver keeps an independent copy of these settings;
 * subsequent changes to the supplied calendar do not affect the receiver.
 * Passing nil restores the autoupdating current calendar.
 */
- (void) setCalendar: (NSCalendar *)calendar;

/**
 * Returns the locale used for relative phrases and number formatting.
 * Defaults to [NSLocale+autoupdatingCurrentLocale].
 */
- (NSLocale *) locale;

/**
 * Sets the locale used for the output language and formatting conventions.
 * The supplied locale is copied.  Passing nil restores the autoupdating
 * current locale.  This does not change the receiver's calendar.
 */
- (void) setLocale: (NSLocale *)locale;

/**
 * Returns the relative expression style.
 * Defaults to NSRelativeDateTimeFormatterStyleNumeric.
 */
- (NSRelativeDateTimeFormatterStyle) dateTimeStyle;

/**
 * Sets whether relative expressions use numeric quantities or, where
 * available, names such as "yesterday".  See NSRelativeDateTimeFormatterStyle.
 */
- (void) setDateTimeStyle: (NSRelativeDateTimeFormatterStyle)style;

/**
 * Returns the style used for quantities and unit names.
 * Defaults to NSRelativeDateTimeFormatterUnitsStyleFull.
 */
- (NSRelativeDateTimeFormatterUnitsStyle) unitsStyle;

/**
 * Sets the representation of quantities and unit names in numeric expressions.
 * See NSRelativeDateTimeFormatterUnitsStyle.  Named expressions need not
 * contain a quantity or unit name and may be unaffected by this setting.
 */
- (void) setUnitsStyle: (NSRelativeDateTimeFormatterUnitsStyle)style;

/**
 * Returns the context used for locale-dependent capitalization.
 * Defaults to NSFormattingContextUnknown.
 */
- (NSFormattingContext) formattingContext;

/**
 * Sets the context in which the phrase will be displayed.  Standalone, list
 * item, beginning-of-sentence, and middle-of-sentence contexts request the
 * corresponding capitalization rules from the locale.  Unknown and dynamic
 * contexts apply no special capitalization in GNUstep.
 */
- (void) setFormattingContext: (NSFormattingContext)context;

/**
 * Returns a localized phrase describing date relative to referenceDate.
 * Earlier dates produce past expressions and later dates produce future
 * expressions.  Uses the receiver's calendar to select a single unit from
 * years, months, weeks, days, hours, minutes, and seconds.
 *
 * <p>GNUstep rounds the difference to whole seconds before decomposing it
 * into calendar components and selects the largest nonzero component.
 * Numeric quantities are rounded using the remaining calendar difference,
 * retaining the selected unit: for example, 59 minutes and 50 seconds can
 * become "in 60 minutes".  In named style, selected day, week, month, and year
 * quantities instead use calendar boundaries.  A zero difference is formatted
 * as zero seconds, which may be expressed as "now" in named style.</p>
 *
 * <p>Raises NSInvalidArgumentException if either argument is nil.  Returns
 * nil for nonfinite dates, if the calendar cannot calculate the difference,
 * or if formatting fails or ICU support is unavailable.</p>
 */
- (NSString *) localizedStringForDate: (NSDate *)date
                     relativeToDate: (NSDate *)referenceDate;

/**
 * Returns a localized phrase for a relative quantity in components.
 * Examines year, month, weekOfMonth, day, hour, minute, and second, in that
 * order, and formats the first nonzero, defined value.  Negative values
 * describe the past and positive values describe the future.
 *
 * <p>Values are used directly, without normalization, rounding, or combining
 * components.  For example, 60 minutes remains 60 minutes, and a day value of
 * 1 takes precedence over an hour value of -24.  The receiver's calendar is
 * not used to convert these quantities into dates.</p>
 *
 * <p>If all supported values are zero or undefined, the largest explicitly
 * set zero component is formatted with its unit.  If no supported component
 * is defined, returns an empty string.  Unsupported components, including
 * weekOfYear and nanosecond, are ignored.</p>
 *
 * <p>Raises NSInvalidArgumentException if components is nil.  Returns nil
 * if a selected value cannot be formatted or ICU support is unavailable.</p>
 */
- (NSString *) localizedStringFromDateComponents:
  (NSDateComponents *)components;

/**
 * Returns a localized phrase for timeInterval seconds relative to the current
 * date.  Negative intervals describe the past; positive intervals describe
 * the future.  Zero describes the present.
 *
 * <p>Captures the current date once and delegates to
 * -localizedStringForDate:relativeToDate:, using that date as the reference
 * and the date offset by timeInterval as the target.  Calendar arithmetic,
 * unit selection, and rounding follow that method.  Returns nil for a
 * nonfinite interval or if date formatting fails or is unavailable.</p>
 */
- (NSString *) localizedStringFromTimeInterval: (NSTimeInterval)timeInterval;

/**
 * Returns a localized phrase for an NSDate object relative to the current
 * date, using -localizedStringForDate:relativeToDate: and the receiver's
 * settings.  Returns nil if object is nil or is not an NSDate, or if date
 * formatting fails or is unavailable.
 */
- (NSString *) stringForObjectValue: (id)object;

@end

#endif
#endif
