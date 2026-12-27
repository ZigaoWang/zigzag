#import <Foundation/Foundation.h>
#import <Network/Network.h>

NS_ASSUME_NONNULL_BEGIN

nw_privacy_context_t _Nullable ZZEncryptedResolver(NSString *url, NSArray<NSString *> *addresses, uint16_t port) NS_RETURNS_RETAINED;
BOOL ZZDirectAvailable(void);

/// Network.framework's Swift API supports a preference for Direct, but can still try a proxy after DNS fails.
nw_connection_t _Nullable ZZDirectConnection(NSString *host, uint16_t port, NSString *_Nullable tlsName,
                                             nw_privacy_context_t _Nullable privacy) NS_RETURNS_RETAINED;
void ZZSendBytes(nw_connection_t connection, NSData *_Nullable bytes, void (^sent)(NSError *_Nullable));
void ZZReceiveBytes(nw_connection_t connection, void (^received)(NSData *_Nullable, BOOL, NSError *_Nullable));

NS_ASSUME_NONNULL_END
