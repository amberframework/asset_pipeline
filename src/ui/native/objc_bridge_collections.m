// objc_bridge_collections.m: the Objective-C collection bridge (macOS and iOS).
//
// Implements every function declared by `lib LibCollectionBridge` in
// src/ui/native/objc_collections.cr: NSString, NSArray, NSMutableArray and
// NSDictionary helpers, the batch view operations, autorelease-pool scoping,
// and raw retain/release. scripts/build_native_bridge.rb compiles it with the
// other objc_bridge*.m sources into libasset_pipeline_bridge.a.
//
// Compiled with -fno-objc-arc (manual reference counting, like the other
// bridges). Ownership follows objc_collections.cr:
//   - factories (`*_create*`) return autoreleased (+0) objects; the caller does
//     not own them, and they live until the enclosing autorelease pool drains;
//   - accessors (`*_object_at`, `*_get`) return borrowed (+0) pointers owned
//     by their container; `*_all_keys` returns a new autoreleased (+0) array.

#import <Foundation/Foundation.h>
#import <TargetConditionals.h>
#if TARGET_OS_OSX
  #import <AppKit/AppKit.h>
  typedef NSView APCollectionBridgeView;
#else
  #import <UIKit/UIKit.h>
  typedef UIView APCollectionBridgeView;
#endif

// ------------------------------------------------------------------ NSString
void *nsstring_create(const unsigned char *utf8_str) {
    return [NSString stringWithUTF8String:(const char *)utf8_str];
}

void *nsstring_create_with_bytes(const unsigned char *bytes, unsigned long long byte_len) {
    return [[[NSString alloc] initWithBytes:bytes
                                     length:(NSUInteger)byte_len
                                   encoding:NSUTF8StringEncoding] autorelease];
}

// Returns the string's UTF-8 bytes and stores their count in *out_len. The
// bytes belong to an autoreleased NSData, so they stay valid until the
// enclosing autorelease pool drains; the Crystal side copies them at once.
// Going through NSData keeps embedded NUL characters, which -UTF8String
// would cut at.
const unsigned char *nsstring_to_utf8(void *nsstring, unsigned long long *out_len) {
    NSData *data = [(NSString *)nsstring dataUsingEncoding:NSUTF8StringEncoding];
    NSUInteger length = data ? [data length] : 0;
    if (out_len) *out_len = (unsigned long long)length;
    if (length == 0) return (const unsigned char *)"";
    return (const unsigned char *)[data bytes];
}

// UTF-16 code units, as -[NSString length] counts them.
unsigned long long nsstring_length(void *nsstring) {
    return (unsigned long long)[(NSString *)nsstring length];
}

// ---------------------------------------------------------------- NSArray
void *nsarray_create(void **objects, unsigned long long count) {
    return [NSArray arrayWithObjects:(const id *)objects count:(NSUInteger)count];
}

unsigned long long nsarray_count(void *nsarray) {
    return (unsigned long long)[(NSArray *)nsarray count];
}

void *nsarray_object_at(void *nsarray, unsigned long long index) {
    return [(NSArray *)nsarray objectAtIndex:(NSUInteger)index];
}

void nsarray_get_objects(void *nsarray, void **out_buf, unsigned long long count) {
    [(NSArray *)nsarray getObjects:(id *)out_buf range:NSMakeRange(0, (NSUInteger)count)];
}

// --------------------------------------------------------- NSMutableArray
void *nsmutablearray_create(unsigned long long capacity) {
    return [NSMutableArray arrayWithCapacity:(NSUInteger)capacity];
}

void *nsmutablearray_create_from(void **objects, unsigned long long count) {
    return [NSMutableArray arrayWithObjects:(const id *)objects count:(NSUInteger)count];
}

void nsmutablearray_add(void *marray, void *object) {
    [(NSMutableArray *)marray addObject:(id)object];
}

void nsmutablearray_insert(void *marray, void *object, unsigned long long index) {
    [(NSMutableArray *)marray insertObject:(id)object atIndex:(NSUInteger)index];
}

void nsmutablearray_remove_at(void *marray, unsigned long long index) {
    [(NSMutableArray *)marray removeObjectAtIndex:(NSUInteger)index];
}

void nsmutablearray_remove_all(void *marray) {
    [(NSMutableArray *)marray removeAllObjects];
}

void nsmutablearray_add_batch(void *marray, void **objects, unsigned long long count) {
    NSMutableArray *array = (NSMutableArray *)marray;
    for (unsigned long long i = 0; i < count; i++) {
        [array addObject:(id)objects[i]];
    }
}

unsigned long long nsmutablearray_count(void *marray) {
    return (unsigned long long)[(NSMutableArray *)marray count];
}

void *nsmutablearray_object_at(void *marray, unsigned long long index) {
    return [(NSMutableArray *)marray objectAtIndex:(NSUInteger)index];
}

// ------------------------------------------------------------ NSDictionary
void *nsdictionary_create(void **keys, void **values, unsigned long long count) {
    return [NSDictionary dictionaryWithObjects:(const id *)values
                                       forKeys:(const id<NSCopying> *)keys
                                         count:(NSUInteger)count];
}

void *nsmutabledictionary_create(unsigned long long capacity) {
    return [NSMutableDictionary dictionaryWithCapacity:(NSUInteger)capacity];
}

void nsmutabledictionary_set(void *mdict, void *key, void *value) {
    [(NSMutableDictionary *)mdict setObject:(id)value forKey:(id<NSCopying>)key];
}

void *nsdictionary_get(void *dict, void *key) {
    return [(NSDictionary *)dict objectForKey:(id)key];
}

void *nsdictionary_all_keys(void *dict) {
    return [(NSDictionary *)dict allKeys];
}

unsigned long long nsdictionary_count(void *dict) {
    return (unsigned long long)[(NSDictionary *)dict count];
}

// ------------------------------------------------- Batch view operations
// Replaces the stack's views. *gravity* is a raw NSStackViewGravity value
// (1 top/leading, 2 center, 3 bottom/trailing); UI::ObjC.stack_set_views
// converts its own 0..2 numbering before calling.
void nsstack_set_views(void *stack_view, void **views, unsigned long long count, long long gravity) {
#if TARGET_OS_OSX
    NSArray *list_of_views = [NSArray arrayWithObjects:(const id *)views count:(NSUInteger)count];
    [(NSStackView *)stack_view setViews:list_of_views inGravity:(NSStackViewGravity)gravity];
#else
    // UIStackView has no gravity: the arranged subviews are replaced in order.
    UIStackView *stack = (UIStackView *)stack_view;
    for (UIView *old_view in [[stack.arrangedSubviews copy] autorelease]) {
        [stack removeArrangedSubview:old_view];
        [old_view removeFromSuperview];
    }
    for (unsigned long long i = 0; i < count; i++) {
        [stack addArrangedSubview:(UIView *)views[i]];
    }
    (void)gravity;
#endif
}

void objc_add_subviews_batch(void *parent, void **children, unsigned long long count) {
    APCollectionBridgeView *parent_view = (APCollectionBridgeView *)parent;
    for (unsigned long long i = 0; i < count; i++) {
        [parent_view addSubview:(APCollectionBridgeView *)children[i]];
    }
}

// ---------------------------------------------------------- Autorelease pool
void *autorelease_pool_push(void) {
    return [[NSAutoreleasePool alloc] init];
}

void autorelease_pool_pop(void *pool) {
    [(NSAutoreleasePool *)pool drain];
}

// ----------------------------------------------------------- Retain/release
void *objc_retain_object(void *obj) {
    return [(id)obj retain];
}

void objc_release_object(void *obj) {
    [(id)obj release];
}

void *objc_autorelease_object(void *obj) {
    return [(id)obj autorelease];
}
