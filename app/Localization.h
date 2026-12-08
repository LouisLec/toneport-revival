#import <Foundation/Foundation.h>

// French source strings are stable keys; NSBundle chooses the macOS app language.
#define UX2L(key) NSLocalizedString((key), nil)
