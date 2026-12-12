#import "DKCompanionIntegrity.h"
#import <CommonCrypto/CommonDigest.h>
#import <mach-o/loader.h>
#include <string.h>

NSString *DKCompanionSHA256(NSData *data) {
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:sizeof(digest) * 2];
    for (NSUInteger index = 0; index < sizeof(digest); index++) [hex appendFormat:@"%02x", (unsigned int)digest[index]];
    return hex;
}

BOOL DKCompanionMatchesSignedPayload(NSData *data, NSUInteger signatureOffset, NSUInteger maxSize,
                                     NSString *payloadSHA256) {
    if (signatureOffset < sizeof(struct mach_header_64) || data.length <= signatureOffset || data.length > maxSize) return NO;
    NSMutableData *payload = [NSMutableData dataWithBytes:data.bytes length:signatureOffset];
    uint8_t *bytes = payload.mutableBytes;
    struct mach_header_64 *header = (void *)bytes;
    if (header->magic != MH_MAGIC_64 || header->cputype != CPU_TYPE_ARM64 ||
        header->filetype != MH_DYLIB || header->sizeofcmds > payload.length - sizeof(*header)) return NO;
    NSUInteger offset = sizeof(*header);
    NSUInteger limit = offset + header->sizeofcmds;
    struct segment_command_64 *linkedit = NULL;
    struct linkedit_data_command *signature = NULL;
    for (uint32_t index = 0; index < header->ncmds; index++) {
        if (limit - offset < sizeof(struct load_command)) return NO;
        struct load_command *command = (void *)(bytes + offset);
        if (command->cmdsize < sizeof(*command) || command->cmdsize % 8 || command->cmdsize > limit - offset) return NO;
        if (command->cmd == LC_SEGMENT_64) {
            if (command->cmdsize < sizeof(struct segment_command_64)) return NO;
            struct segment_command_64 *segment = (void *)command;
            if (!strncmp(segment->segname, SEG_LINKEDIT, sizeof(segment->segname))) {
                if (linkedit) return NO;
                linkedit = segment;
            }
        } else if (command->cmd == LC_CODE_SIGNATURE) {
            if (signature || command->cmdsize != sizeof(*signature)) return NO;
            signature = (void *)command;
        }
        offset += command->cmdsize;
    }
    if (offset != limit || !signature || !linkedit || signature->dataoff != signatureOffset ||
        signature->datasize != data.length - signatureOffset ||
        linkedit->fileoff >= signatureOffset || linkedit->filesize != data.length - linkedit->fileoff ||
        linkedit->vmsize < linkedit->filesize || linkedit->vmsize > maxSize) return NO;
    // Signing can resize the terminal signature. Pin all other Mach-O bytes.
    // The system loader separately verifies the installed code signature.
    linkedit->filesize = 0;
    linkedit->vmsize = 0;
    signature->datasize = 0;
    return [DKCompanionSHA256(payload) isEqualToString:payloadSHA256];
}
