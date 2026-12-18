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

#import <MessageUI/MFMailComposeViewController.h>

@interface APPEmailComposerImpl : NSObject

/** @return Whether Apple Mail can send from a configured account. */
- (bool) canSendMail;
/**
 * @param scheme URL scheme to check, with or without its trailing colon.
 * @return Whether iOS reports a handler for the scheme.
 */
- (bool) canOpenScheme:(NSString*)scheme;
/**
 * Builds the default mail client's plain-text mailto URL.
 * @param props Message fields from the Cordova bridge.
 * @param error Receives a safe validation error when the fields are invalid.
 * @return The encoded URL, or nil when the fields cannot form a valid URL.
 */
- (NSURL*) mailtoURLFromProperties:(NSDictionary*)props error:(NSError**)error;
/**
 * Builds a named client's URL from supported message fields.
 * @param props Message fields including the target app URL.
 * @return The URL, or nil when the fields cannot be encoded.
 */
- (NSURL*) urlFromProperties:(NSDictionary*)props;
/**
 * Copies supported attachments into a unique directory for Files export.
 * @param attachments Local paths or plugin-supported encoded attachments.
 * @param directory Receives the temporary directory to remove after export.
 * @param error Receives a safe preparation error without paths or contents.
 * @return Staged file URLs, or nil if any requested attachment fails.
 */
- (NSArray<NSURL*>*) stageAttachments:(NSArray*)attachments
                          inDirectory:(NSURL**)directory
                                error:(NSError**)error;
/**
 * Removes a staging directory created by stageAttachments.
 * @param directory Temporary staging directory; nil is ignored.
 * @return None.
 */
- (void) removeStagedAttachmentsAtURL:(NSURL*)directory;
/**
 * Creates a configured Apple Mail composer for the supplied message.
 * @param props Message fields for the in-app composer.
 * @param receiver Delegate that receives the user's composer result.
 * @return The configured mail composer controller.
 */
- (MFMailComposeViewController*) mailComposerFromProperties:(NSDictionary*)props
                                                 delegateTo:(id)receiver;

@end
