#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <stdio.h>

typedef CGImageRef (*AIScreenImageFunction)(void);

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    if (argc < 2) {
        fprintf(stderr, "usage: screenshot <out.png>\n");
        [pool release];
        return 2;
    }
    AIScreenImageFunction fn = (AIScreenImageFunction)dlsym(RTLD_DEFAULT, "UIGetScreenImage");
    if (!fn) {
        fprintf(stderr, "UIGetScreenImage not available\n");
        [pool release];
        return 3;
    }
    CGImageRef imageRef = fn();
    if (!imageRef) {
        fprintf(stderr, "UIGetScreenImage returned NULL\n");
        [pool release];
        return 4;
    }
    UIImage *image = [UIImage imageWithCGImage:imageRef];
    NSData *png = UIImagePNGRepresentation(image);
    BOOL ok = (png != nil) && [png writeToFile:[NSString stringWithUTF8String:argv[1]] atomically:YES];
    CGImageRelease(imageRef);
    [pool release];
    return ok ? 0 : 5;
}
