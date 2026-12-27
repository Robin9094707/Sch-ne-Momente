#import "PeopleBridge.h"
#import <objc/message.h>

typedef id (*Msg1)(id, SEL, id);
typedef id (*Msg2)(id, SEL, id, id);

static id call1(Class c, NSString *name, id a) {
    SEL s = NSSelectorFromString(name);
    return [c respondsToSelector:s] ? ((Msg1)objc_msgSend)(c, s, a) : nil;
}
static id call2(Class c, NSString *name, id a, id b) {
    SEL s = NSSelectorFromString(name);
    return [c respondsToSelector:s] ? ((Msg2)objc_msgSend)(c, s, a, b) : nil;
}
static id value(id object, NSString *key) {
    @try { return [object respondsToSelector:NSSelectorFromString(key)] ? [object valueForKey:key] : nil; }
    @catch (NSException *e) { return nil; }
}
static PHFetchOptions *options(BOOL people) {
    PHFetchOptions *o = [PHFetchOptions new];
    if (people) {
        @try {
            if ([o respondsToSelector:NSSelectorFromString(@"setIncludedDetectionTypes:")]) [o setValue:@[@1] forKey:@"includedDetectionTypes"];
        } @catch (NSException *e) {}
    }
    return o;
}

@implementation SMPeopleBridge

+ (NSArray<NSDictionary<NSString *, id> *> *)persons {
    NSMutableArray *result = [NSMutableArray array];
    @try {
        Class personClass = NSClassFromString(@"PHPerson"), faceClass = NSClassFromString(@"PHFace");
        if (!personClass) return @[];
        id fetched = call1(personClass, @"fetchPersonsWithOptions:", options(YES));
        if (![fetched isKindOfClass:PHFetchResult.class] || [fetched count] == 0) fetched = call1(personClass, @"fetchPersonsWithOptions:", options(NO));
        if (![fetched isKindOfClass:PHFetchResult.class]) return @[];

        NSMutableArray *persons = [NSMutableArray array];
        for (id p in (PHFetchResult *)fetched) if ([value(p, @"faceCount") integerValue] > 0) [persons addObject:p];
        [persons sortUsingComparator:^NSComparisonResult(id a, id b) {
            BOOL na = [value(a, @"name") length] > 0, nb = [value(b, @"name") length] > 0;
            if (na != nb) return na ? NSOrderedAscending : NSOrderedDescending;
            return [value(b, @"faceCount") compare:value(a, @"faceCount")];
        }];
        for (id p in persons) {
            if (result.count >= 200) break;
            @autoreleasepool {
                NSString *ident = value(p, @"localIdentifier");
                if (!ident) continue;
                NSMutableDictionary *d = [@{@"id": ident, @"count": value(p, @"faceCount") ?: @0} mutableCopy];
                NSString *name = value(p, @"displayName");
                if (![name isKindOfClass:NSString.class] || name.length == 0) name = value(p, @"name");
                if ([name isKindOfClass:NSString.class] && name.length) d[@"name"] = name;
                @try {
                    id asset = call2(PHAsset.class, @"fetchKeyAssetForPerson:options:", p, options(NO));
                    if ([asset isKindOfClass:PHFetchResult.class]) asset = [asset firstObject];
                    if ([asset isKindOfClass:PHAsset.class]) d[@"asset"] = asset;
                    id face = call2(faceClass, @"fetchKeyFaceForPerson:options:", p, options(NO));
                    if ([face isKindOfClass:PHFetchResult.class]) face = [face firstObject];
                    if (face) {
                        d[@"x"] = value(face, @"centerX") ?: @0.5; d[@"y"] = value(face, @"centerY") ?: @0.5;
                        d[@"size"] = value(face, @"size") ?: @0;
                    }
                } @catch (NSException *e) {}
                [result addObject:d];
            }
        }
    } @catch (NSException *e) { return @[]; }
    return result;
}

+ (NSArray<PHAsset *> *)assetsForPersonIdentifier:(NSString *)identifier {
    @try {
        id persons = call2(NSClassFromString(@"PHPerson"), @"fetchPersonsWithLocalIdentifiers:options:", @[identifier], options(NO));
        id person = [persons isKindOfClass:PHFetchResult.class] ? [persons firstObject] : nil;
        if (!person) return @[];
        id assets = call2(PHAsset.class, @"fetchAssetsForPerson:options:", person, options(NO));
        if (![assets isKindOfClass:PHFetchResult.class]) return @[];
        NSMutableArray *out = [NSMutableArray array];
        for (id a in (PHFetchResult *)assets) if ([a isKindOfClass:PHAsset.class]) [out addObject:a];
        return out;
    } @catch (NSException *e) { return @[]; }
}

+ (NSArray<NSDictionary<NSString *, id> *> *)facesInAsset:(PHAsset *)asset {
    NSMutableArray *out = [NSMutableArray array];
    @try {
        Class personClass = NSClassFromString(@"PHPerson"), faceClass = NSClassFromString(@"PHFace");
        id faces = call2(faceClass, @"fetchFacesInAsset:options:", asset, options(NO));
        if (![faces isKindOfClass:PHFetchResult.class]) return @[];
        for (id f in (PHFetchResult *)faces) {
            id persons = call2(personClass, @"fetchPersonWithFace:options:", f, options(NO));
            id person = [persons isKindOfClass:PHFetchResult.class] ? [persons firstObject] : persons;
            NSString *ident = person ? value(person, @"localIdentifier") : nil;
            if (ident) [out addObject:@{@"id": ident, @"x": value(f, @"centerX") ?: @0.5, @"y": value(f, @"centerY") ?: @0.5, @"size": value(f, @"size") ?: @0}];
        }
    } @catch (NSException *e) { return @[]; }
    return out;
}

+ (NSArray<NSString *> *)personIdentifiersInAsset:(PHAsset *)asset {
    @try {
        id persons = call2(NSClassFromString(@"PHPerson"), @"fetchPersonsInAsset:options:", asset, options(NO));
        if (![persons isKindOfClass:PHFetchResult.class]) return @[];
        NSMutableArray *out = [NSMutableArray array];
        for (id p in (PHFetchResult *)persons) { NSString *i = value(p, @"localIdentifier"); if (i) [out addObject:i]; }
        return out;
    } @catch (NSException *e) { return @[]; }
}
@end
