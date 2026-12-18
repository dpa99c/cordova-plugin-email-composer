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

#import <Foundation/Foundation.h>
#import <MessageUI/MFMailComposeViewController.h>
#import <Cordova/CDVPlugin.h>
#import <UIKit/UIDocumentPickerViewController.h>

@interface APPEmailComposer : CDVPlugin <MFMailComposeViewControllerDelegate, UIDocumentPickerDelegate>

/**
 * Opens a draft through the system mail client, a named client, or Apple Mail.
 *
 * @param command Cordova command whose first argument contains the draft fields.
 * @return None. The request completes through the command's callback ID.
 */
- (void) open:(CDVInvokedUrlCommand*)command;
/**
 * Checks whether Apple Mail can present its in-app composer.
 *
 * @param command Cordova command that receives the availability result.
 * @return None. The result is sent through the command's callback ID.
 */
- (void) account:(CDVInvokedUrlCommand*)command;
/**
 * Checks whether the device can open a URL using the supplied scheme.
 *
 * @param command Cordova command whose first argument is the URL scheme.
 * @return None. The result is sent through the command's callback ID.
 */
- (void) client:(CDVInvokedUrlCommand*)command;

@end
