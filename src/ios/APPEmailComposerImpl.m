/*
 Licensed to the Apache Software Foundation (ASF) under one
 or more contributor license agreements.  See the NOTICE file
 distributed with this work for additional information
 regarding copyright ownership.  The ASF licenses this file
 to you under the Apache License, Version 2.0 (the
 "License"); you may not use this file except in compliance
 with the License.  You may obtain a copy of the License at

 http://www.apache.org/licenses/LICENSE-2.0

 Unless required by applicable law or agreed to in writing,
 software distributed under the License is distributed on an
 "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
 KIND, either express or implied.  See the License for the
 specific language governing permissions and limitations
 under the License.
 */

#import "APPEmailComposerImpl.h"
#import <Cordova/CDVAvailability.h>
#import <MessageUI/MFMailComposeViewController.h>
#import <MobileCoreServices/MobileCoreServices.h>

static NSString* const APPEmailComposerErrorDomain = @"APPEmailComposerErrorDomain";
static NSString* const APPEmailComposerInvalidPropertiesMessage = @"The email draft contains unsupported fields.";
static NSString* const APPEmailComposerAttachmentErrorMessage = @"An email attachment could not be prepared.";

/**
 * Returns an error with a user-safe description that omits message contents and file paths.
 */
static NSError* APPEmailComposerError(NSInteger code, NSString* description)
{
    return [NSError errorWithDomain:APPEmailComposerErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: description}];
}

/**
 * Percent-encodes UTF-8 text while allowing only RFC 3986 unreserved characters.
 */
static NSString* APPPercentEncode(NSString* value)
{
    NSCharacterSet* allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    return [value stringByAddingPercentEncodingWithAllowedCharacters:allowed];
}

/**
 * Normalises a recipient field and rejects values that could inject mail headers.
 */
static NSArray<NSString*>* APPRecipients(id value)
{
    if (!value || value == [NSNull null]) {
        return @[];
    }
    if ([value isKindOfClass:[NSString class]]) {
        value = @[value];
    }
    if (![value isKindOfClass:[NSArray class]]) {
        return nil;
    }

    NSMutableArray<NSString*>* recipients = [NSMutableArray array];
    NSCharacterSet* newlines = [NSCharacterSet newlineCharacterSet];
    for (id recipient in (NSArray*)value) {
        if (![recipient isKindOfClass:[NSString class]] ||
            [recipient rangeOfCharacterFromSet:newlines].location != NSNotFound) {
            return nil;
        }
        if ([(NSString*)recipient length]) {
            [recipients addObject:recipient];
        }
    }
    return recipients;
}

@implementation APPEmailComposerImpl

#pragma mark -
#pragma mark Public

/**
 * Checks if the mail composer is able to send mails.
 */
- (bool) canSendMail
{
    return [MFMailComposeViewController canSendMail];
}

/**
 * Builds an RFC 6068 mailto URL for a plain-text draft handled by the user's
 * configured default mail app. Recipients are kept in the URI path, while
 * optional header fields are encoded as individual query values.
 *
 * @param props Message properties supplied by the Cordova bridge.
 * @param error Receives a safe validation error when a field cannot be encoded.
 * @return A mailto URL, or nil when the fields are invalid.
 */
- (NSURL*) mailtoURLFromProperties:(NSDictionary*)props error:(NSError**)error
{
    NSArray<NSString*>* to = APPRecipients(props[@"to"]);
    NSArray<NSString*>* cc = APPRecipients(props[@"cc"]);
    NSArray<NSString*>* bcc = APPRecipients(props[@"bcc"]);
    id rawSubject = props[@"subject"];
    id rawBody = props[@"body"];

    if (!to || !cc || !bcc ||
        (rawSubject && ![rawSubject isKindOfClass:[NSString class]]) ||
        (rawBody && ![rawBody isKindOfClass:[NSString class]])) {
        if (error) *error = APPEmailComposerError(1, APPEmailComposerInvalidPropertiesMessage);
        return nil;
    }

    NSString* subject = rawSubject ?: @"";
    NSString* body = rawBody ?: @"";
    NSCharacterSet* newlines = [NSCharacterSet newlineCharacterSet];
    if ([subject rangeOfCharacterFromSet:newlines].location != NSNotFound) {
        if (error) *error = APPEmailComposerError(1, APPEmailComposerInvalidPropertiesMessage);
        return nil;
    }

    NSMutableArray<NSString*>* queryFields = [NSMutableArray array];
    NSArray<NSArray<NSString*>*>* recipientGroups = @[cc, bcc];
    NSArray<NSString*>* fieldNames = @[@"cc", @"bcc"];
    for (NSUInteger index = 0; index < recipientGroups.count; index++) {
        NSArray<NSString*>* recipients = recipientGroups[index];
        if (!recipients.count) continue;

        NSMutableArray<NSString*>* encodedRecipients = [NSMutableArray array];
        for (NSString* recipient in recipients) {
            NSString* encodedRecipient = APPPercentEncode(recipient);
            if (!encodedRecipient) {
                if (error) *error = APPEmailComposerError(1, APPEmailComposerInvalidPropertiesMessage);
                return nil;
            }
            [encodedRecipients addObject:encodedRecipient];
        }
        [queryFields addObject:[NSString stringWithFormat:@"%@=%@",
                                fieldNames[index],
                                [encodedRecipients componentsJoinedByString:@","]]];
    }

    if (subject.length) {
        NSString* encodedSubject = APPPercentEncode(subject);
        if (!encodedSubject) {
            if (error) *error = APPEmailComposerError(1, APPEmailComposerInvalidPropertiesMessage);
            return nil;
        }
        [queryFields addObject:[@"subject=" stringByAppendingString:encodedSubject]];
    }

    if (body.length) {
        NSString* normalisedBody = [body stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
        normalisedBody = [normalisedBody stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
        normalisedBody = [normalisedBody stringByReplacingOccurrencesOfString:@"\n" withString:@"\r\n"];
        NSString* encodedBody = APPPercentEncode(normalisedBody);
        if (!encodedBody) {
            if (error) *error = APPEmailComposerError(1, APPEmailComposerInvalidPropertiesMessage);
            return nil;
        }
        [queryFields addObject:[@"body=" stringByAppendingString:encodedBody]];
    }

    NSMutableArray<NSString*>* encodedTo = [NSMutableArray array];
    for (NSString* recipient in to) {
        NSString* encodedRecipient = APPPercentEncode(recipient);
        if (!encodedRecipient) {
            if (error) *error = APPEmailComposerError(1, APPEmailComposerInvalidPropertiesMessage);
            return nil;
        }
        [encodedTo addObject:encodedRecipient];
    }

    NSString* recipientPath = [[encodedTo componentsJoinedByString:@","] stringByReplacingOccurrencesOfString:@"%40" withString:@"@"];
    NSMutableString* urlString = [NSMutableString stringWithFormat:@"mailto:%@", recipientPath];
    if (queryFields.count) {
        [urlString appendFormat:@"?%@", [queryFields componentsJoinedByString:@"&"]];
    }

    NSURL* url = [NSURL URLWithString:urlString];
    if (!url && error) {
        *error = APPEmailComposerError(1, APPEmailComposerInvalidPropertiesMessage);
    }
    return url;
}

/**
 * Stages copies of local and plugin-supported attachments in a unique
 * temporary directory for the document picker to export.
 *
 * @param attachments Paths or supported encoded attachment values.
 * @param directory Receives the temporary directory for later cleanup.
 * @param error Receives a safe preparation error without an attachment path.
 * @return Staged file URLs, or nil if any requested attachment fails.
 */
- (NSArray<NSURL*>*) stageAttachments:(NSArray*)attachments
                          inDirectory:(NSURL**)directory
                                error:(NSError**)error
{
    if (![attachments isKindOfClass:[NSArray class]] || !attachments.count) {
        if (error) *error = APPEmailComposerError(2, APPEmailComposerAttachmentErrorMessage);
        return nil;
    }

    NSURL* temporaryDirectory = [NSURL fileURLWithPath:
        [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"email-composer-%@", [NSUUID UUID].UUIDString]]
        isDirectory:YES];
    NSFileManager* fileManager = [NSFileManager defaultManager];
    if (![fileManager createDirectoryAtURL:temporaryDirectory
               withIntermediateDirectories:YES
                                attributes:nil
                                     error:error]) {
        if (error) *error = APPEmailComposerError(2, APPEmailComposerAttachmentErrorMessage);
        return nil;
    }
    if (directory) *directory = temporaryDirectory;

    NSMutableArray<NSURL*>* stagedFiles = [NSMutableArray arrayWithCapacity:attachments.count];
    NSMutableSet<NSString*>* fileNames = [NSMutableSet set];
    for (id attachment in attachments) {
        if (![attachment isKindOfClass:[NSString class]] || ![(NSString*)attachment length]) {
            if (error) *error = APPEmailComposerError(2, APPEmailComposerAttachmentErrorMessage);
            [self removeStagedAttachmentsAtURL:temporaryDirectory];
            return nil;
        }

        NSString* path = attachment;
        NSURL* source = nil;
        if ([path hasPrefix:@"file:///"]) {
            source = [NSURL URLWithString:path];
        } else if ([path hasPrefix:@"/"]) {
            source = [NSURL fileURLWithPath:path];
        }

        NSString* basename = [self getBasenameFromAttachmentPath:path];
        NSString* fileName = source.isFileURL ? source.lastPathComponent : [basename lastPathComponent];
        if (!fileName.length || [fileName isEqualToString:@"."] ||
            [fileName isEqualToString:@".."] || [fileName isEqualToString:@"/"]) {
            if (error) *error = APPEmailComposerError(2, APPEmailComposerAttachmentErrorMessage);
            [self removeStagedAttachmentsAtURL:temporaryDirectory];
            return nil;
        }

        NSString* uniqueFileName = fileName;
        NSUInteger suffix = 2;
        while ([fileNames containsObject:uniqueFileName.lowercaseString]) {
            NSString* extension = [fileName pathExtension];
            NSString* stem = [fileName stringByDeletingPathExtension];
            NSString* disambiguatedName = [NSString stringWithFormat:@"%@ (%lu)", stem, (unsigned long)suffix++];
            uniqueFileName = extension.length
                ? [disambiguatedName stringByAppendingPathExtension:extension]
                : disambiguatedName;
        }
        [fileNames addObject:uniqueFileName.lowercaseString];

        NSURL* destination = [temporaryDirectory URLByAppendingPathComponent:uniqueFileName];
        BOOL prepared = NO;
        if (source.isFileURL && [fileManager fileExistsAtPath:source.path]) {
            NSNumber* isDirectory = nil;
            [source getResourceValue:&isDirectory forKey:NSURLIsDirectoryKey error:NULL];
            if (isDirectory && !isDirectory.boolValue) {
                prepared = [fileManager copyItemAtURL:source toURL:destination error:NULL];
            }
        } else {
            NSData* data = [self getDataForAttachmentPath:path];
            prepared = data && [data writeToURL:destination options:NSDataWritingAtomic error:NULL];
        }
        if (!prepared) {
            if (error) *error = APPEmailComposerError(2, APPEmailComposerAttachmentErrorMessage);
            [self removeStagedAttachmentsAtURL:temporaryDirectory];
            return nil;
        }
        [stagedFiles addObject:destination];
    }
    return stagedFiles;
}

/**
 * Removes temporary copies after export, cancellation, or a failed request.
 *
 * @param directory Unique staging directory returned by stageAttachments.
 */
- (void) removeStagedAttachmentsAtURL:(NSURL*)directory
{
    if (!directory) return;
    [[NSFileManager defaultManager] removeItemAtURL:directory error:NULL];
}

/**
 * Checks if an app is available to handle the specified scheme.
 *
 * @param scheme An URL scheme, that defaults to 'mailto:
 */
- (bool) canOpenScheme:(NSString *)scheme
{
    __block bool canOpen = false;
    NSCharacterSet *set  = [NSCharacterSet URLFragmentAllowedCharacterSet];

    if (!scheme) {
        scheme = @"mailto:";
    } else if (![scheme containsString:@":"]) {
        scheme = [scheme stringByAppendingString:@":"];
    }

    scheme = [[scheme stringByAppendingString:@"?test@test.de"]
              stringByAddingPercentEncodingWithAllowedCharacters:set];

    NSURL *url = [[NSURL URLWithString:scheme] absoluteURL];

    dispatch_semaphore_t sema = dispatch_semaphore_create(0);

    dispatch_async(dispatch_get_main_queue(), ^{
        canOpen = [[UIApplication sharedApplication] canOpenURL:url];
        dispatch_semaphore_signal(sema);
    });

    dispatch_semaphore_wait(sema, DISPATCH_TIME_FOREVER);

    return canOpen;
}

/**
 * Instantiates an email composer view.
 *
 * @param properties The email properties like subject, body, attachments
 * @param delegateTo The mail composition view controller’s delegate.
 *
 * @return The configured email composer view
 */
- (MFMailComposeViewController*) mailComposerFromProperties:(NSDictionary*)props
                                                 delegateTo:(id)receiver
{
    BOOL isHTML = [[props objectForKey:@"isHtml"] boolValue];

    MFMailComposeViewController* draft;

    draft = [[MFMailComposeViewController alloc] init];

    // Sender
    [self setSendingEmailAddress:[props objectForKey:@"from"] ofDraft:draft];
    // Subject
    [self setSubject:[props objectForKey:@"subject"] ofDraft:draft];
    // Body (as HTML)
    [self setBody:[props objectForKey:@"body"] ofDraft:draft isHTML:isHTML];
    // Recipients
    [self setToRecipients:[props objectForKey:@"to"] ofDraft:draft];
    // CC Recipients
    [self setCcRecipients:[props objectForKey:@"cc"] ofDraft:draft];
    // BCC Recipients
    [self setBccRecipients:[props objectForKey:@"bcc"] ofDraft:draft];
    // Attachments
    [self setAttachments:[props objectForKey:@"attachments"] ofDraft:draft];

    draft.mailComposeDelegate = receiver;

    return draft;
}

/**
 * Creates an mailto-url-sheme.
 *
 * @param properties The email properties like subject, body, attachments
 *
 * @return The configured mailto-sheme
 */
- (NSURL*) urlFromProperties:(NSDictionary*)props
{
    id rawApp = props[@"app"];
    id rawSubject = props[@"subject"];
    id rawBody = props[@"body"];
    if (![rawApp isKindOfClass:[NSString class]] || ![(NSString*)rawApp length] ||
        (rawSubject && ![rawSubject isKindOfClass:[NSString class]]) ||
        (rawBody && ![rawBody isKindOfClass:[NSString class]])) {
        return nil;
    }

    NSArray<NSString*>* recipientGroups[] = {
        APPRecipients(props[@"to"]),
        APPRecipients(props[@"cc"]),
        APPRecipients(props[@"bcc"])
    };
    if (!recipientGroups[0] || !recipientGroups[1] || !recipientGroups[2]) return nil;

    NSString* subject = rawSubject ?: @"";
    NSString* body = rawBody ?: @"";
    NSArray<NSString*>* fieldNames = @[@"to", @"cc", @"bcc"];
    NSMutableArray<NSString*>* queryFields = [NSMutableArray array];
    for (NSUInteger index = 0; index < 3; index++) {
        if (!recipientGroups[index].count) continue;
        NSMutableArray<NSString*>* encodedRecipients = [NSMutableArray array];
        for (NSString* recipient in recipientGroups[index]) {
            NSString* encoded = APPPercentEncode(recipient);
            if (!encoded) return nil;
            [encodedRecipients addObject:encoded];
        }
        [queryFields addObject:[NSString stringWithFormat:@"%@=%@",
                                fieldNames[index],
                                [encodedRecipients componentsJoinedByString:@","]]];
    }

    if (subject.length) {
        NSString* encodedSubject = APPPercentEncode(subject);
        if (!encodedSubject) return nil;
        [queryFields addObject:[@"subject=" stringByAppendingString:encodedSubject]];
    }
    if (body.length) {
        NSString* normalisedBody = [body stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
        normalisedBody = [normalisedBody stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
        normalisedBody = [normalisedBody stringByReplacingOccurrencesOfString:@"\n" withString:@"\r\n"];
        NSString* encodedBody = APPPercentEncode(normalisedBody);
        if (!encodedBody) return nil;
        [queryFields addObject:[@"body=" stringByAppendingString:encodedBody]];
    }

    NSString* app = rawApp;
    if (![app containsString:@"://"]) app = [app stringByAppendingString:@"://"];
    NSString* query = queryFields.count
        ? [NSString stringWithFormat:@"?%@", [queryFields componentsJoinedByString:@"&"]]
        : @"";
    return [NSURL URLWithString:[app stringByAppendingString:query]];
}

#pragma mark -
#pragma mark Private

/**
 * Sets the subject of the email draft.
 *
 * @param subject The subject
 * @param draft   The email composer view
 */
- (void) setSendingEmailAddress:(NSString*)from
                        ofDraft:(MFMailComposeViewController*)draft
{
    if (@available(iOS 11.0, *)) {
        [draft setPreferredSendingEmailAddress:from];
    }
}

/**
 * Sets the subject of the email draft.
 *
 * @param subject The subject
 * @param draft   The email composer view
 */
- (void) setSubject:(NSString*)subject
            ofDraft:(MFMailComposeViewController*)draft
{
    [draft setSubject:subject];
}

/**
 * Sets the body of the email draft.
 *
 * @param body   The body
 * @param isHTML Indicates if the body is an HTML encoded string.
 * @param draft  The email composer view
 */
- (void) setBody:(NSString*)body ofDraft:(MFMailComposeViewController*)draft
          isHTML:(BOOL)isHTML
{
    [draft setMessageBody:body isHTML:isHTML];
}

/**
 * Sets the recipients of the email draft.
 *
 * @param recipients The recipients
 * @param draft      The email composer view.
 */
- (void) setToRecipients:(NSArray*)recipients
                 ofDraft:(MFMailComposeViewController*)draft
{
    [draft setToRecipients:recipients];
}

/**
 * Sets the CC recipients of the email draft.
 *
 * @param ccRecipients The CC recipients
 * @param draft        The email composer view
 */
- (void) setCcRecipients:(NSArray*)ccRecipients
                 ofDraft:(MFMailComposeViewController*)draft
{
    [draft setCcRecipients:ccRecipients];
}

/**
 * Sets the BCC recipients of the email draft.
 *
 * @param bccRecipients The BCC recipients
 * @param draft         The email composer view.
 */
- (void) setBccRecipients:(NSArray*)bccRecipients
                  ofDraft:(MFMailComposeViewController*)draft
{
    [draft setBccRecipients:bccRecipients];
}

/**
 * Sets the attachments of the email draft.
 *
 * @param attachments The attachments
 * @param draft       The email composer view
 */
- (void) setAttachments:(NSArray*)attatchments
                ofDraft:(MFMailComposeViewController*)draft
{
    if (!attatchments) return;

    for (NSString* path in attatchments)
    {
        NSData* data = [self getDataForAttachmentPath:path];

        if (!data) continue;

        NSString* basename = [self getBasenameFromAttachmentPath:path];
        NSString* pathExt  = [basename pathExtension];
        NSString* fileName = [basename pathComponents].lastObject;
        NSString* mimeType = [self getMimeTypeFromFileExtension:pathExt];

        // Couldn't find mimeType, must be some type of binary data
        if (mimeType == nil) mimeType = @"application/octet-stream";

        [draft addAttachmentData:data mimeType:mimeType fileName:fileName];
    }
}

/**
 * Returns the data for a given (relative) attachment path.
 *
 * @param path An absolute/relative path or the base64 data
 *
 * @return The data for the attachment.
 */
- (NSData*) getDataForAttachmentPath:(NSString*)path
{
    if ([path hasPrefix:@"file:///"])
    {
        return [self dataForAbsolutePath:path];
    }
    else if ([path hasPrefix:@"res:"])
    {
        return [self dataForResource:path];
    }
    else if ([path hasPrefix:@"file://"])
    {
        return [self dataForAsset:path];
    }
    else if ([path hasPrefix:@"app://"])
    {
        return [self dataForAppInternalPath:path];
    }
    else if ([path hasPrefix:@"base64:"])
    {
        return [self dataFromBase64:path];
    }

    NSFileManager* fm = [NSFileManager defaultManager];

    if (![fm fileExistsAtPath:path]){
        NSLog(@"Email attachment was not found.");
    }

    return [fm contentsAtPath:path];
}

/**
 * Retrieves the data for an absolute attachment path.
 *
 * @param path An absolute file path.
 *
 * @return The data for the attachment.
 */
- (NSData*) dataForAbsolutePath:(NSString*)path
{
    NSFileManager* fm = [NSFileManager defaultManager];
    NSString* absPath;

    absPath = [path stringByReplacingOccurrencesOfString:@"file://"
                                              withString:@""];

    if (![fm fileExistsAtPath:absPath]) NSLog(@"Email attachment was not found.");

    NSData* data = [fm contentsAtPath:absPath];

    return data;
}

/**
 * Retrieves the data for a resource path.
 *
 * @param path A relative file path.
 *
 * @return The data for the attachment.
 */
- (NSData*) dataForResource:(NSString*)path
{
    NSString* imgName = [[path pathComponents].lastObject
                         stringByDeletingPathExtension];

#ifdef __CORDOVA_4_0_0
    if ([imgName isEqualToString:@"icon"]) {
        imgName = @"AppIcon60x60@3x";
    }
#endif

    UIImage* img = [UIImage imageNamed:imgName];

    if (img == NULL) NSLog(@"Email image attachment was not found.");

    NSData* data = UIImagePNGRepresentation(img);

    return data;
}

/**
 * Retrieves the data for a asset path.
 *
 * @param path A relative www file path.
 *
 * @return The data for the attachment.
 */
- (NSData*) dataForAsset:(NSString*)path
{
    NSFileManager* fm = [NSFileManager defaultManager];
    NSString* absPath;

    NSBundle* mainBundle = [NSBundle mainBundle];
    NSString* bundlePath = [[mainBundle bundlePath]
                            stringByAppendingString:@"/"];

    absPath = [path stringByReplacingOccurrencesOfString:@"file:/"
                                              withString:@"www"];

    absPath = [bundlePath stringByAppendingString:absPath];

    if (![fm fileExistsAtPath:absPath]) NSLog(@"Email asset attachment was not found.");

    NSData* data = [fm contentsAtPath:absPath];

    return data;
}

/**
 * Retrieves the file URL for an internal app path.
 *
 * @param path A relative file path from main bundle dir.
 *
 * @return The data for the attachment.
 */
- (NSData*) dataForAppInternalPath:(NSString*)path
{
    NSFileManager* fm = [NSFileManager defaultManager];

    NSBundle* mainBundle = [NSBundle mainBundle];
    NSString* absPath    = [mainBundle bundlePath];

    if (![fm fileExistsAtPath:absPath]) NSLog(@"Email app attachment was not found.");

    NSData* data = [fm contentsAtPath:absPath];

    return data;
}

/**
 * Retrieves the data for a base64 encoded string.
 *
 * @param base64String Base64 encoded string.
 *
 * @return The data for the attachment.
 */
- (NSData*) dataFromBase64:(NSString*)base64String
{
    NSUInteger length = [base64String length];
    NSRegularExpression *regex;
    NSString *dataString;

    regex = [NSRegularExpression regularExpressionWithPattern:@"^base64:[^/]+.."
                                                      options:NSRegularExpressionCaseInsensitive
                                                        error:NULL];

    dataString = [regex stringByReplacingMatchesInString:base64String
                                                 options:0
                                                   range:NSMakeRange(0, length)
                                            withTemplate:@""];

    NSData* data = [[NSData alloc] initWithBase64EncodedString:dataString
                                                       options:NSDataBase64DecodingIgnoreUnknownCharacters];

    return data;
}

/**
 * Retrieves the mime type from the file extension.
 *
 * @param extension The file's extension.
 *
 * @return The coresponding MIME type.
 */
- (NSString*) getMimeTypeFromFileExtension:(NSString*)extension
{
    if (!extension)
        return nil;

    // Get the UTI from the file's extension
    CFStringRef ext  = (CFStringRef)CFBridgingRetain(extension);
    CFStringRef type = UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension, ext, NULL);

    // Converting UTI to a mime type
    NSString *result = (NSString*)
    CFBridgingRelease(UTTypeCopyPreferredTagWithClass(type, kUTTagClassMIMEType));

    CFRelease(ext);
    CFRelease(type);

    return result;
}

/**
 * Retrieves the attachments basename.
 *
 * @param path The file path or bas64 data of the attachment.
 *
 * @return The attachments basename.
 */
- (NSString*) getBasenameFromAttachmentPath:(NSString*)path
{
    if ([path hasPrefix:@"base64:"])
    {
        NSString* pathWithoutPrefix;

        pathWithoutPrefix = [path stringByReplacingOccurrencesOfString:@"base64:"
                                                            withString:@""];

        NSRange separator = [pathWithoutPrefix rangeOfString:@"//"];
        if (separator.location == NSNotFound || separator.location == 0) return @"";
        return [pathWithoutPrefix substringToIndex:separator.location];
    }

    return path;
}

@end
