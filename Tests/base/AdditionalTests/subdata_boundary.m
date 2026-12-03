#import <Foundation/Foundation.h>
#import "Testing.h"

// Additional tests for NSData, the class to storage and operate on binary data.
int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    const unsigned char bytes[] = {
        0x10, 0x20, 0x00, 0x40, 0x50, 0x60
    };

    NSData *data = [NSData dataWithBytes:bytes
                                 length:sizeof(bytes)];

    START_SET("Additional tests for subdata boundary conditions")

    // Test 1: Extract binary data containing a zero byte. It should still extract the zero byte.
    const unsigned char expectedBytes[] = {
        0x20, 0x00, 0x40
    };

    NSData *expected = [NSData
        dataWithBytes:expectedBytes
               length:sizeof(expectedBytes)];

    NSData *result = [data
        subdataWithRange:NSMakeRange(1, 3)];

    PASS([result isEqualToData:expected],
         "subdata preserves binary content including zero bytes");

    // Test 2: Extract the entire range. The result should be same as the original data.
    result = [data
        subdataWithRange:NSMakeRange(0, [data length])];

    PASS([result isEqualToData:data],
         "subdata with the full range equals original data");

    // Test 3: Extract an empty range. Empty data should be returned.
    result = [data
        subdataWithRange:NSMakeRange(0, 0)];

    PASS([result length] == 0,
         "subdata with zero length returns empty data");

    // Test 4: Empty range at the end of the data. Empty data should be returned.
    result = [data
        subdataWithRange:NSMakeRange([data length], 0)];

    PASS([result length] == 0,
         "zero-length range at the end is valid");

    // Test 5: Range extends beyond the data. Exception should be raised.
    PASS_EXCEPTION(
        [data subdataWithRange:NSMakeRange(4, 3)],
        NSRangeException,
        "range exceeding data length raises NSRangeException"
    );

    // Test 6: Starting position exceeds the data length. Exception should be raised.
    PASS_EXCEPTION(
        [data subdataWithRange:NSMakeRange(7, 0)],
        NSRangeException,
        "starting position beyond data raises NSRangeException"
    );

    // Test 7: Extracted data is independent of mutable source. 
    // Copy the original data into a mutable data object which can be modified.
    NSMutableData *mutableData =
        [NSMutableData dataWithData:data];

    // Extract a subdata from the mutable data. snapshot is a copy of the original data, and should not be affected by changes to the mutable data.
    NSData *snapshot = [mutableData
        subdataWithRange:NSMakeRange(1, 3)];

    unsigned char replacement = 0xFF;

    [mutableData
        replaceBytesInRange:NSMakeRange(1, 1)
                  withBytes:&replacement];

    const unsigned char *modifiedBytes = [mutableData bytes];

    PASS(modifiedBytes[1] == 0xFF,
        "source data is successfully modified");

    // The snapshot should remain unchanged, as it is a copy of the original data.
    PASS([snapshot isEqualToData:expected],
         "subdata remains unchanged after source mutation");

    END_SET("Additional tests for subdata boundary conditions")

    [pool drain];

    return 0;
}