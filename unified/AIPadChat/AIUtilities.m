#import "AIUtilities.h"

static char AIBase64EncodingTable[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

NSString *AIBase64StringFromData(NSData *data)
{
    if (!data || [data length] == 0) {
        return @"";
    }

    const unsigned char *input = [data bytes];
    NSUInteger length = [data length];
    NSMutableString *result = [NSMutableString stringWithCapacity:((length + 2) / 3) * 4];

    for (NSUInteger i = 0; i < length; i += 3) {
        unsigned long value = 0;
        short remain = 0;
        for (short j = 0; j < 3; j++) {
            value <<= 8;
            if (i + j < length) {
                value |= (0xFF & input[i + j]);
                remain++;
            }
        }

        int pad = 3 - remain;
        for (short j = 0; j < 4 - pad; j++) {
            int index = (value >> (18 - j * 6)) & 0x3F;
            [result appendFormat:@"%c", AIBase64EncodingTable[index]];
        }
        for (short j = 0; j < pad; j++) {
            [result appendString:@"="];
        }
    }

    return result;
}

static unsigned char AIBase64Value(unsigned char c)
{
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return 255;
}

NSData *AIDataFromBase64String(NSString *string)
{
    if ([string length] == 0) {
        return nil;
    }

    NSMutableData *data = [NSMutableData data];
    unsigned long buffer = 0;
    int bufferLength = 0;

    for (NSUInteger i = 0; i < [string length]; i++) {
        unichar uc = [string characterAtIndex:i];
        if (uc == '=') {
            break;
        }
        if (uc > 127) {
            continue;
        }
        unsigned char value = AIBase64Value((unsigned char)uc);
        if (value == 255) {
            continue;
        }
        buffer = (buffer << 6) | value;
        bufferLength += 6;
        if (bufferLength >= 8) {
            bufferLength -= 8;
            unsigned char byte = (buffer >> bufferLength) & 0xFF;
            [data appendBytes:&byte length:1];
        }
    }

    return data;
}

UIImage *AIResizeImageToMaxEdge(UIImage *image, CGFloat maxEdge)
{
    if (!image || maxEdge <= 0) {
        return image;
    }

    CGSize size = image.size;
    CGFloat longest = MAX(size.width, size.height);
    if (longest <= maxEdge) {
        return image;
    }

    CGFloat scale = maxEdge / longest;
    CGSize newSize = CGSizeMake(floorf(size.width * scale), floorf(size.height * scale));
    UIGraphicsBeginImageContextWithOptions(newSize, YES, 1.0);
    [image drawInRect:CGRectMake(0, 0, newSize.width, newSize.height)];
    UIImage *resized = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return resized;
}

NSString *AIJSONStringFromObject(id object)
{
    if (!object) {
        return @"";
    }
    if (![NSJSONSerialization isValidJSONObject:object]) {
        return @"";
    }
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:&error];
    if (!data || error) {
        return @"";
    }
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
}

id AIJSONObjectFromData(NSData *data, NSError **error)
{
    if (!data) {
        return nil;
    }
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
}

NSString *AITrimmedString(NSString *string)
{
    if (!string) {
        return @"";
    }
    return [string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

NSString *AIDataURL(NSString *mimeType, NSString *base64)
{
    if ([base64 length] == 0) {
        return @"";
    }
    NSString *safeMime = [mimeType length] ? mimeType : @"image/jpeg";
    return [NSString stringWithFormat:@"data:%@;base64,%@", safeMime, base64];
}
