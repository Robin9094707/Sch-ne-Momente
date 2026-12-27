#import <Foundation/Foundation.h>
#import <Photos/Photos.h>

NS_ASSUME_NONNULL_BEGIN

/// Liest die in Apple Fotos bereits erkannten Personen über nicht dokumentierte Photos-Klassen.
/// Nur für Sideloading gedacht. Jeder Aufruf ist abgesichert: Fehlt etwas oder verweigert iOS
/// den Zugriff, kommt eine leere Liste zurück und die App nutzt ihre eigene Gesichtsanalyse.
@interface SMPeopleBridge : NSObject
/// Schlüssel: id, name, count, asset (PHAsset), x, y, size (normiert, Ursprung unten links)
+ (NSArray<NSDictionary<NSString *, id> *> *)persons;
+ (NSArray<PHAsset *> *)assetsForPersonIdentifier:(NSString *)identifier;
/// Kennungen der Personen, die Apple Fotos auf diesem Bild erkannt hat.
+ (NSArray<NSDictionary<NSString *, id> *> *)facesInAsset:(PHAsset *)asset;
+ (NSArray<NSString *> *)personIdentifiersInAsset:(PHAsset *)asset;
@end

NS_ASSUME_NONNULL_END
