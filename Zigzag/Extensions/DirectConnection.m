#import "DirectConnection.h"
#import <dlfcn.h>

nw_connection_t ZZDirectConnection(NSString *host, uint16_t port, NSString *tlsName, nw_privacy_context_t privacy) {
    // A DNS failure can otherwise send the hostname to the system PAC even with preferNoProxies (#1025).
    // Check both symbols and the resulting policy before opening anything. Never silently switch to System.
    static void (*setNoProxy)(nw_parameters_t, bool);
    static bool (*getNoProxy)(nw_parameters_t);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        setNoProxy = dlsym(RTLD_DEFAULT, "nw_parameters_set_no_proxy");
        getNoProxy = dlsym(RTLD_DEFAULT, "nw_parameters_get_no_proxy");
    });
    if (!setNoProxy || !getNoProxy) return nil;

    nw_parameters_configure_protocol_block_t tls = NW_PARAMETERS_DISABLE_PROTOCOL;
    if (tlsName) {
        tls = ^(nw_protocol_options_t options) {
            sec_protocol_options_set_tls_server_name(nw_tls_copy_sec_protocol_options(options), tlsName.UTF8String);
        };
    }
    nw_parameters_t parameters = nw_parameters_create_secure_tcp(tls, NW_PARAMETERS_DEFAULT_CONFIGURATION);
    if (!parameters) return nil;
    if (privacy) nw_parameters_set_privacy_context(parameters, privacy);
    setNoProxy(parameters, true);
    if (!getNoProxy(parameters)) return nil;
    nw_endpoint_t endpoint = nw_endpoint_create_host(host.UTF8String, @(port).stringValue.UTF8String);
    return endpoint ? nw_connection_create(endpoint, parameters) : nil;
}

static NSError *ZZNetworkError(nw_error_t error) {
    return error ? CFBridgingRelease(nw_error_copy_cf_error(error)) : nil;
}

void ZZSendBytes(nw_connection_t connection, NSData *bytes, void (^sent)(NSError *)) {
    // Keep the immutable bytes alive until the network stack has finished with them. Nil half-closes the stream.
    dispatch_data_t content = bytes ? dispatch_data_create(bytes.bytes, bytes.length, NULL, ^{ (void)bytes; }) : nil;
    nw_connection_send(connection, content, bytes ? NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT : NW_CONNECTION_FINAL_MESSAGE_CONTEXT,
                       true, ^(nw_error_t error) { sent(ZZNetworkError(error)); });
}

void ZZReceiveBytes(nw_connection_t connection, void (^received)(NSData *, BOOL, NSError *)) {
    nw_connection_receive(connection, 1, 65536, ^(dispatch_data_t data, nw_content_context_t context, bool done, nw_error_t error) {
        received((NSData *)data, done, ZZNetworkError(error));
    });
}
