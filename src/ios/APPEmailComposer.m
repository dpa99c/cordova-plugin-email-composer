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

#import "APPEmailComposer.h"
#import "APPEmailComposerImpl.h"

/**
 * Validates bridge values before they reach URL construction or MessageUI.
 */
static BOOL APPEmailComposerPropertiesAreValid(NSDictionary* properties)
{
    NSArray<NSString*>* stringFields = @[@"subject", @"body", @"from"];
    for (NSString* field in stringFields) {
        id value = properties[field];
        if (value && ![value isKindOfClass:[NSString class]]) return NO;
    }

    NSCharacterSet* newlines = [NSCharacterSet newlineCharacterSet];
    for (NSString* field in @[@"to", @"cc", @"bcc"]) {
        id value = properties[field];
        if (!value) continue;
        NSArray* recipients = [value isKindOfClass:[NSArray class]] ? value : @[value];
        for (id recipient in recipients) {
            if (![recipient isKindOfClass:[NSString class]] ||
                [recipient rangeOfCharacterFromSet:newlines].location != NSNotFound) return NO;
        }
    }

    id attachments = properties[@"attachments"];
    if (attachments) {
        if (![attachments isKindOfClass:[NSArray class]]) return NO;
        for (id attachment in attachments) {
            if (![attachment isKindOfClass:[NSString class]] || ![(NSString*)attachment length]) return NO;
        }
    }

    id app = properties[@"app"];
    if (app && ![app isKindOfClass:[NSString class]]) return NO;
    id isHTML = properties[@"isHtml"];
    if (isHTML && ![isHTML isKindOfClass:[NSNumber class]]) return NO;

    NSString* subject = [properties[@"subject"] isKindOfClass:[NSString class]] ? properties[@"subject"] : @"";
    NSString* from = [properties[@"from"] isKindOfClass:[NSString class]] ? properties[@"from"] : @"";
    return [subject rangeOfCharacterFromSet:newlines].location == NSNotFound &&
        [from rangeOfCharacterFromSet:newlines].location == NSNotFound;
}

@interface APPEmailComposer ()

@property (nonatomic, strong) APPEmailComposerImpl* impl;
@property (nonatomic, strong) CDVInvokedUrlCommand* activeCommand;
@property (nonatomic, strong) NSURL* stagedAttachmentDirectory;
@property (nonatomic, strong) NSURL* activeMailURL;
@property (nonatomic, strong) UIViewController* activePresentationController;
@property (nonatomic, assign) NSUInteger stagedAttachmentCount;
@property (nonatomic, assign) BOOL attachmentsExported;

/**
 * Sends one structured result to the command that owns the request.
 */
- (void) sendOutcome:(NSString*)outcome
             success:(BOOL)success
  attachmentsExported:(BOOL)attachmentsExported
          forCommand:(CDVInvokedUrlCommand*)command;

/**
 * Completes the active request once and removes its temporary attachment copies.
 */
- (void) finishWithOutcome:(NSString*)outcome success:(BOOL)success;

/**
 * Opens a prepared plain-text draft and records whether iOS accepted the URL.
 */
- (void) openURL:(NSURL*)url attachmentsExported:(BOOL)attachmentsExported;

/** Presents a composer or document picker from Cordova's view controller. */
- (void) presentViewController:(UIViewController*)controller
                       animated:(BOOL)animated
                     completion:(void (^)(void))completion;

/** Dismisses a composer or document picker after its delegate completes. */
- (void) dismissViewController:(UIViewController*)controller
                       animated:(BOOL)animated
                     completion:(void (^)(void))completion;

/** Opens a mailto or named client URL through UIKit. */
- (void) openExternalURL:(NSURL*)url completion:(void (^)(BOOL))completion;

/** Checks whether this plugin can present another UIKit controller. */
- (BOOL) canPresentComposer;

@end

@implementation APPEmailComposer

#pragma mark -
#pragma mark Lifecycle

/**
 * Creates the helper used to build mail URLs, load attachments, and configure
 * the optional in-app Apple Mail composer.
 */
- (void) pluginInitialize
{
    self.impl = [[APPEmailComposerImpl alloc] init];
}

#pragma mark -
#pragma mark Public

/**
 * Checks whether Apple Mail has an account configured for its in-app composer.
 */
- (void) account:(CDVInvokedUrlCommand*)command
{
    [self.commandDelegate runInBackground:^{
        BOOL available = [self.impl canSendMail];
        CDVPluginResult* result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK
                                                      messageAsBool:available];
        [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
    }];
}

/**
 * Checks whether an installed client can handle the requested URL scheme.
 */
- (void) client:(CDVInvokedUrlCommand*)command
{
    [self.commandDelegate runInBackground:^{
        NSString* scheme = [command argumentAtIndex:0];
        BOOL available = [self.impl canOpenScheme:scheme];
        CDVPluginResult* result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK
                                                      messageAsBool:available];
        [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
    }];
}

/**
 * Opens the requested mail draft. The default mailto route is handled by the
 * iOS default mail client. Drafts with files first export copies through Files.
 */
- (void) open:(CDVInvokedUrlCommand*)command
{
    id rawProperties = command.arguments.firstObject;
    if (![rawProperties isKindOfClass:[NSDictionary class]]) {
        [self sendOutcome:@"invalid_options"
                  success:NO
       attachmentsExported:NO
               forCommand:command];
        return;
    }

    NSDictionary* properties = rawProperties;
    if (!APPEmailComposerPropertiesAreValid(properties)) {
        [self sendOutcome:@"invalid_options"
                  success:NO
       attachmentsExported:NO
               forCommand:command];
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.activeCommand) {
            [self sendOutcome:@"busy"
                      success:NO
           attachmentsExported:NO
                   forCommand:command];
            return;
        }

        self.activeCommand = command;
        self.attachmentsExported = NO;

        id rawApp = properties[@"app"];
        NSString* app = [rawApp isKindOfClass:[NSString class]] ? rawApp : @"mailto:";
        BOOL isAppleMail = [app isEqualToString:@"apple-mail"];
        BOOL isDefaultMail = !app.length ||
            [app caseInsensitiveCompare:@"mailto"] == NSOrderedSame ||
            [app caseInsensitiveCompare:@"mailto:"] == NSOrderedSame ||
            [app caseInsensitiveCompare:@"mailto://"] == NSOrderedSame;
        NSArray* attachments = [properties[@"attachments"] isKindOfClass:[NSArray class]]
            ? properties[@"attachments"] : @[];

        if (isAppleMail) {
            [self presentAppleMailWithProperties:properties];
            return;
        }

        id rawFrom = properties[@"from"];
        if ([rawFrom isKindOfClass:[NSString class]] && [rawFrom length]) {
            [self finishWithOutcome:@"unsupported_options" success:NO];
            return;
        }
        id rawIsHtml = properties[@"isHtml"];
        if ([rawIsHtml respondsToSelector:@selector(boolValue)] && [rawIsHtml boolValue]) {
            [self finishWithOutcome:@"unsupported_options" success:NO];
            return;
        }
        if (!isDefaultMail && attachments.count) {
            [self finishWithOutcome:@"unsupported_attachments" success:NO];
            return;
        }

        NSURL* url = isDefaultMail
            ? [self.impl mailtoURLFromProperties:properties error:NULL]
            : [self.impl urlFromProperties:properties];
        if (!url) {
            [self finishWithOutcome:@"invalid_options" success:NO];
            return;
        }

        if (isDefaultMail && attachments.count) {
            self.activeMailURL = url;
            [self exportAttachments:attachments];
            return;
        }
        [self openURL:url attachmentsExported:NO];
    });
}

#pragma mark -
#pragma mark MFMailComposeViewControllerDelegate

/**
 * Completes an Apple Mail request exactly once with the result selected by the
 * user in the composer.
 */
- (void) mailComposeController:(MFMailComposeViewController*)controller
           didFinishWithResult:(MFMailComposeResult)result
                         error:(NSError*)error
{
    (void)error;
    if (controller != self.activePresentationController || !self.activeCommand) return;

    CDVInvokedUrlCommand* command = self.activeCommand;
    self.activePresentationController = nil;
    [self dismissViewController:controller animated:YES completion:^{
        if (self.activeCommand != command) return;
        switch (result) {
            case MFMailComposeResultSent:
                [self finishWithOutcome:@"sent" success:YES];
                break;
            case MFMailComposeResultSaved:
                [self finishWithOutcome:@"saved" success:YES];
                break;
            case MFMailComposeResultCancelled:
                [self finishWithOutcome:@"cancelled" success:NO];
                break;
            case MFMailComposeResultFailed:
            default:
                [self finishWithOutcome:@"failed" success:NO];
                break;
        }
    }];
}

#pragma mark -
#pragma mark UIDocumentPickerDelegate

/**
 * Verifies that every staged attachment was exported, then opens the default
 * mail app after the picker has closed.
 */
- (void) documentPicker:(UIDocumentPickerViewController*)controller
 didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls
{
    if (controller != self.activePresentationController || !self.activeCommand) return;

    NSUInteger exportedFileCount = 0;
    for (NSURL* url in urls) {
        if (![url isKindOfClass:[NSURL class]]) {
            continue;
        }
        BOOL startedAccessing = [url startAccessingSecurityScopedResource];
        BOOL exists = url.isFileURL && [[NSFileManager defaultManager] fileExistsAtPath:url.path];
        if (startedAccessing) [url stopAccessingSecurityScopedResource];
        if (exists) exportedFileCount++;
    }

    CDVInvokedUrlCommand* command = self.activeCommand;
    self.activePresentationController = nil;
    BOOL allFilesExported = exportedFileCount == self.stagedAttachmentCount;
    self.attachmentsExported = exportedFileCount > 0;
    if (!allFilesExported) {
        [self dismissViewController:controller animated:YES completion:^{
            if (self.activeCommand != command) return;
            [self finishWithOutcome:@"export_failed" success:NO];
        }];
        return;
    }

    NSURL* url = self.activeMailURL;
    [self dismissViewController:controller animated:YES completion:^{
        if (self.activeCommand != command) return;
        if (!url) {
            [self finishWithOutcome:@"invalid_options" success:NO];
            return;
        }
        [self openURL:url attachmentsExported:YES];
    }];
}

/**
 * Releases the staged files and reports cancellation when the user closes the
 * Files picker without exporting the attachments.
 */
- (void) documentPickerWasCancelled:(UIDocumentPickerViewController*)controller
{
    if (controller != self.activePresentationController || !self.activeCommand) return;
    self.activePresentationController = nil;
    [self finishWithOutcome:@"cancelled" success:NO];
}

#pragma mark -
#pragma mark Private

/**
 * Presents Apple's composer only when its account is configured and the
 * explicit route is supported by the current iOS version.
 */
- (void) presentAppleMailWithProperties:(NSDictionary*)properties
{
    if (![self canPresentComposer]) {
        [self finishWithOutcome:@"busy" success:NO];
        return;
    }

    if (@available(iOS 14.0, *)) {
        if (![self.impl canSendMail]) {
            [self finishWithOutcome:@"apple_mail_unavailable" success:NO];
            return;
        }

        MFMailComposeViewController* draft =
            [self.impl mailComposerFromProperties:properties delegateTo:self];
        if (!draft) {
            [self finishWithOutcome:@"failed" success:NO];
            return;
        }
        self.activePresentationController = draft;
        [self presentViewController:draft animated:YES completion:NULL];
        return;
    }

    [self finishWithOutcome:@"unsupported_options" success:NO];
}

/**
 * Copies all attachments to a request-specific directory and presents the
 * Files export picker. Any staging failure stops the request before a draft
 * can open.
 */
- (void) exportAttachments:(NSArray*)attachments
{
    if (![self canPresentComposer]) {
        [self finishWithOutcome:@"busy" success:NO];
        return;
    }

    NSError* error = nil;
    NSURL* directory = nil;
    NSArray<NSURL*>* stagedFiles =
        [self.impl stageAttachments:attachments inDirectory:&directory error:&error];
    if (!stagedFiles) {
        [self finishWithOutcome:@"export_failed" success:NO];
        return;
    }

    self.stagedAttachmentDirectory = directory;
    self.stagedAttachmentCount = stagedFiles.count;
    if (@available(iOS 14.0, *)) {
        UIDocumentPickerViewController* picker =
            [[UIDocumentPickerViewController alloc] initForExportingURLs:stagedFiles asCopy:YES];
        picker.delegate = self;
        self.activePresentationController = picker;
        [self presentViewController:picker animated:YES completion:NULL];
        return;
    }

    [self finishWithOutcome:@"unsupported_options" success:NO];
}

/**
 * Opens a URL on the main queue and distinguishes a successful external hand
 * off from a failure after the user may already have saved attachment copies.
 */
- (void) openURL:(NSURL*)url attachmentsExported:(BOOL)attachmentsExported
{
    if (!url) {
        [self finishWithOutcome:@"invalid_options" success:NO];
        return;
    }

    self.attachmentsExported = attachmentsExported;
    CDVInvokedUrlCommand* command = self.activeCommand;
    [self openExternalURL:url completion:^(BOOL success) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.activeCommand != command) return;
            if (success) {
                [self finishWithOutcome:@"opened" success:YES];
            } else if (attachmentsExported) {
                [self finishWithOutcome:@"launch_failed_after_export" success:NO];
            } else {
                [self finishWithOutcome:@"launch_failed" success:NO];
            }
        });
    }];
}

/** Presents a UIKit controller from Cordova's current view controller. */
- (void) presentViewController:(UIViewController*)controller
                       animated:(BOOL)animated
                     completion:(void (^)(void))completion
{
    [self.viewController presentViewController:controller animated:animated completion:completion];
}

/** Returns whether the Cordova view controller can present the plugin UI. */
- (BOOL) canPresentComposer
{
    return self.viewController && !self.viewController.presentedViewController;
}

/** Dismisses a UIKit controller after its delegate has completed. */
- (void) dismissViewController:(UIViewController*)controller
                       animated:(BOOL)animated
                     completion:(void (^)(void))completion
{
    [controller dismissViewControllerAnimated:animated completion:completion];
}

/** Opens a mailto or named client URL through the system URL router. */
- (void) openExternalURL:(NSURL*)url completion:(void (^)(BOOL))completion
{
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:completion];
}

/**
 * Sends a result payload to a command that cannot start because another draft
 * is already being presented, or because its options were malformed.
 */
- (void) sendOutcome:(NSString*)outcome
             success:(BOOL)success
  attachmentsExported:(BOOL)attachmentsExported
          forCommand:(CDVInvokedUrlCommand*)command
{
    NSDictionary* payload = @{
        @"success": @(success),
        @"outcome": outcome,
        @"attachmentsExported": @(attachmentsExported)
    };
    NSLog(@"Email composer request completed with outcome '%@'.", outcome);
    CDVPluginResult* result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK
                                           messageAsDictionary:payload];
    [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
}

/**
 * Clears the active request before invoking Cordova so duplicate picker,
 * composer, or URL callbacks cannot complete the same JavaScript call twice.
 */
- (void) finishWithOutcome:(NSString*)outcome success:(BOOL)success
{
    CDVInvokedUrlCommand* command = self.activeCommand;
    if (!command) return;

    BOOL attachmentsExported = self.attachmentsExported;
    NSURL* directory = self.stagedAttachmentDirectory;
    self.activeCommand = nil;
    self.stagedAttachmentDirectory = nil;
    self.activeMailURL = nil;
    self.activePresentationController = nil;
    self.stagedAttachmentCount = 0;
    self.attachmentsExported = NO;

    [self.impl removeStagedAttachmentsAtURL:directory];
    [self sendOutcome:outcome
              success:success
   attachmentsExported:attachmentsExported
           forCommand:command];
}

@end
