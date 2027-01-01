#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NSString *AIBase64StringFromData(NSData *data);
NSData *AIDataFromBase64String(NSString *string);
UIImage *AIResizeImageToMaxEdge(UIImage *image, CGFloat maxEdge);
NSString *AIJSONStringFromObject(id object);
id AIJSONObjectFromData(NSData *data, NSError **error);
NSString *AITrimmedString(NSString *string);
NSString *AIDataURL(NSString *mimeType, NSString *base64);
