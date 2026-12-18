#import <XCTest/XCTest.h>
#import <MessageUI/MessageUI.h>
#import "APPEmailComposer.h"
#import "APPEmailComposerImpl.h"
#import <Cordova/CDVPlugin.h>

@interface APPEmailComposer (TestHooks)
- (void) presentViewController:(UIViewController*)controller
                       animated:(BOOL)animated
                     completion:(void (^)(void))completion;
- (void) dismissViewController:(UIViewController*)controller
                       animated:(BOOL)animated
                     completion:(void (^)(void))completion;
- (void) openExternalURL:(NSURL*)url completion:(void (^)(BOOL))completion;
@end

@implementation CDVInvokedUrlCommand

- (instancetype)initWithArguments:(NSArray*)arguments callbackId:(NSString*)callbackId
{
    self = [super init];
    if (self) {
        _arguments = [arguments copy];
        _callbackId = [callbackId copy];
    }
    return self;
}

- (id)argumentAtIndex:(NSUInteger)index
{
    return index < self.arguments.count ? self.arguments[index] : nil;
}

@end

@implementation CDVPluginResult

+ (instancetype)resultWithStatus:(CDVCommandStatus)status messageAsBool:(BOOL)value
{
    CDVPluginResult* result = [[self alloc] init];
    result.status = status;
    result.message = @(value);
    return result;
}

+ (instancetype)resultWithStatus:(CDVCommandStatus)status messageAsDictionary:(NSDictionary*)value
{
    CDVPluginResult* result = [[self alloc] init];
    result.status = status;
    result.message = value;
    return result;
}

@end

@implementation CDVPlugin

- (void)pluginInitialize
{
}

@end

@interface TestCommandDelegate : NSObject <CDVCommandDelegate>

@property (nonatomic, strong) NSMutableDictionary<NSString*, id>* messages;
@property (nonatomic, strong) NSMutableDictionary<NSString*, NSNumber*>* resultCounts;
@property (nonatomic, strong) NSMutableDictionary<NSString*, XCTestExpectation*>* expectations;

- (XCTestExpectation*)expectCallback:(NSString*)callbackId;

@end

@implementation TestCommandDelegate

- (instancetype)init
{
    self = [super init];
    if (self) {
        _messages = [NSMutableDictionary dictionary];
        _resultCounts = [NSMutableDictionary dictionary];
        _expectations = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)sendPluginResult:(CDVPluginResult*)result callbackId:(NSString*)callbackId
{
    self.messages[callbackId] = result.message;
    self.resultCounts[callbackId] = @([self.resultCounts[callbackId] unsignedIntegerValue] + 1);
    [self.expectations[callbackId] fulfill];
}

- (void)runInBackground:(void (^)(void))block
{
    block();
}

- (XCTestExpectation*)expectCallback:(NSString*)callbackId
{
    XCTestExpectation* expectation = [[XCTestExpectation alloc]
        initWithDescription:[NSString stringWithFormat:@"Callback %@", callbackId]];
    self.expectations[callbackId] = expectation;
    return expectation;
}

@end

@interface TestEmailComposerImpl : APPEmailComposerImpl

@property (nonatomic, assign) BOOL mailAvailable;
@property (nonatomic, assign) NSUInteger canSendMailCalls;

@end

@implementation TestEmailComposerImpl

- (bool)canSendMail
{
    self.canSendMailCalls++;
    return self.mailAvailable;
}

- (MFMailComposeViewController*)mailComposerFromProperties:(NSDictionary*)props
                                                 delegateTo:(id)receiver
{
    return (MFMailComposeViewController*)[UIViewController new];
}

@end

@interface TestEmailComposer : APPEmailComposer

@property (nonatomic, strong) UIViewController* lastPresentedController;
@property (nonatomic, strong) NSURL* lastOpenedURL;
@property (nonatomic, assign) BOOL openURLResult;
@property (nonatomic, assign) BOOL holdOpenURLCompletion;
@property (nonatomic, copy) void (^pendingOpenURLCompletion)(BOOL success);
@property (nonatomic, copy) void (^presentationHandler)(UIViewController* controller);
@property (nonatomic, copy) void (^openURLHandler)(NSURL* url, void (^completion)(BOOL success));

@end

@implementation TestEmailComposer

- (void)presentViewController:(UIViewController*)controller
                     animated:(BOOL)animated
                   completion:(void (^)(void))completion
{
    self.lastPresentedController = controller;
    if (self.presentationHandler) self.presentationHandler(controller);
    if (completion) completion();
}

- (void)dismissViewController:(UIViewController*)controller
                      animated:(BOOL)animated
                    completion:(void (^)(void))completion
{
    if (completion) completion();
}

- (void)openExternalURL:(NSURL*)url completion:(void (^)(BOOL))completion
{
    self.lastOpenedURL = url;
    if (self.openURLHandler) {
        self.openURLHandler(url, completion);
        return;
    }
    if (self.holdOpenURLCompletion) {
        self.pendingOpenURLCompletion = completion;
    } else {
        completion(self.openURLResult);
    }
}

@end

@interface TestHostViewController : UIViewController

@property (nonatomic, strong) UIViewController* currentPresentedController;

@end

@implementation TestHostViewController

- (UIViewController*)presentedViewController
{
    return self.currentPresentedController;
}

@end

@interface APPEmailComposerTests : XCTestCase

@property (nonatomic, strong) TestCommandDelegate* commandDelegate;
@property (nonatomic, strong) TestEmailComposer* composer;
@property (nonatomic, strong) TestEmailComposerImpl* impl;
@property (nonatomic, strong) NSURL* testDirectory;

@end

@implementation APPEmailComposerTests

- (void)setUp
{
    [super setUp];
    self.commandDelegate = [[TestCommandDelegate alloc] init];
    self.composer = [[TestEmailComposer alloc] init];
    self.composer.commandDelegate = self.commandDelegate;
    self.composer.viewController = [[TestHostViewController alloc] init];
    [self.composer pluginInitialize];

    self.impl = [[TestEmailComposerImpl alloc] init];
    [self.composer setValue:self.impl forKey:@"impl"];
    self.composer.openURLResult = YES;

    self.testDirectory = [NSURL fileURLWithPath:
        [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString]
        isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:self.testDirectory
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
}

- (void)tearDown
{
    [[NSFileManager defaultManager] removeItemAtURL:self.testDirectory error:NULL];
    [super tearDown];
}

- (CDVInvokedUrlCommand*)commandWithOptions:(NSDictionary*)options callbackId:(NSString*)callbackId
{
    return [[CDVInvokedUrlCommand alloc] initWithArguments:@[options] callbackId:callbackId];
}

- (NSURL*)writeFile:(NSString*)name contents:(NSString*)contents
{
    NSURL* url = [self.testDirectory URLByAppendingPathComponent:name];
    [contents writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    return url;
}

- (NSDictionary*)openOptions:(NSDictionary*)options callbackId:(NSString*)callbackId
{
    XCTestExpectation* expectation = [self.commandDelegate expectCallback:callbackId];
    [self.composer open:[self commandWithOptions:options callbackId:callbackId]];
    [self waitForExpectations:@[expectation] timeout:5.0];
    return self.commandDelegate.messages[callbackId];
}

- (void)testDefaultMailtoPercentEncodesEachFieldAsUTF8
{
    NSError* error = nil;
    NSURL* url = [self.impl mailtoURLFromProperties:@{
        @"to": @[@"walk+walk@example.test"],
        @"cc": @[@"one@example.test", @"two@example.test"],
        @"bcc": @[@"blind@example.test"],
        @"subject": @"Fish & chips? #1=100% ✓",
        @"body": @"Line 1\nLine 2+100%"
    } error:&error];

    XCTAssertNil(error);
    XCTAssertEqualObjects(url.absoluteString,
        @"mailto:walk%2Bwalk@example.test?cc=one%40example.test,two%40example.test&"
         "bcc=blind%40example.test&subject=Fish%20%26%20chips%3F%20%231%3D100%25%20%E2%9C%93&"
         "body=Line%201%0D%0ALine%202%2B100%25");
}

- (void)testMalformedRecipientsAndSubjectAreRejected
{
    XCTAssertNil([self.impl mailtoURLFromProperties:@{@"to": @[@"person@example.test\nBcc:bad"]}
                                             error:NULL]);
    XCTAssertNil([self.impl mailtoURLFromProperties:@{@"subject": @"first\rsecond"}
                                             error:NULL]);
    XCTAssertNil([self.impl mailtoURLFromProperties:@{@"to": @[@42]}
                                             error:NULL]);
}

- (void)testAttachmentStagingPreservesSourcesAndDisambiguatesNames
{
    NSURL* firstDirectory = [self.testDirectory URLByAppendingPathComponent:@"first" isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:firstDirectory
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
    NSURL* first = [self writeFile:@"first/report.txt" contents:@"first"];
    NSURL* secondDirectory = [self.testDirectory URLByAppendingPathComponent:@"second" isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:secondDirectory
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
    NSURL* second = [secondDirectory URLByAppendingPathComponent:@"report.txt"];
    [@"second" writeToURL:second atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSURL* thirdDirectory = [self.testDirectory URLByAppendingPathComponent:@"third" isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:thirdDirectory
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
    NSURL* third = [thirdDirectory URLByAppendingPathComponent:@"REPORT.txt"];
    [@"third" writeToURL:third atomically:YES encoding:NSUTF8StringEncoding error:NULL];

    NSURL* stagingDirectory = nil;
    NSArray<NSURL*>* staged = [self.impl stageAttachments:@[first.path, second.path, third.path]
                                             inDirectory:&stagingDirectory
                                                   error:NULL];

    XCTAssertEqual(staged.count, 3);
    XCTAssertEqualObjects(staged[0].lastPathComponent, @"report.txt");
    XCTAssertEqualObjects(staged[1].lastPathComponent, @"report (2).txt");
    XCTAssertEqualObjects(staged[2].lastPathComponent, @"REPORT (3).txt");
    XCTAssertEqualObjects([NSString stringWithContentsOfURL:staged[0]
                                                    encoding:NSUTF8StringEncoding error:NULL], @"first");
    XCTAssertEqualObjects([NSString stringWithContentsOfURL:staged[1]
                                                    encoding:NSUTF8StringEncoding error:NULL], @"second");
    XCTAssertEqualObjects([NSString stringWithContentsOfURL:staged[2]
                                                    encoding:NSUTF8StringEncoding error:NULL], @"third");
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:first.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:second.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:third.path]);

    [self.impl removeStagedAttachmentsAtURL:stagingDirectory];
    XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:stagingDirectory.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:first.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:second.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:third.path]);
}

- (void)testBase64AttachmentUsesItsDeclaredFilename
{
    NSURL* stagingDirectory = nil;
    NSArray<NSURL*>* staged = [self.impl stageAttachments:@[@"base64:hello.txt//SGVsbG8="]
                                             inDirectory:&stagingDirectory
                                                   error:NULL];

    XCTAssertEqual(staged.count, 1);
    XCTAssertEqualObjects(staged.firstObject.lastPathComponent, @"hello.txt");
    XCTAssertEqualObjects([NSString stringWithContentsOfURL:staged.firstObject
                                                    encoding:NSUTF8StringEncoding error:NULL], @"Hello");
    [self.impl removeStagedAttachmentsAtURL:stagingDirectory];
}

- (void)testAttachmentStagingRejectsTraversalNamesAndDirectories
{
    NSURL* stagingDirectory = nil;
    NSArray<NSURL*>* staged = [self.impl stageAttachments:@[@"base64:..//SGVsbG8="]
                                             inDirectory:&stagingDirectory
                                                   error:NULL];
    XCTAssertNil(staged);
    XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:stagingDirectory.path]);

    stagingDirectory = nil;
    staged = [self.impl stageAttachments:@[self.testDirectory.path]
                            inDirectory:&stagingDirectory
                                  error:NULL];
    XCTAssertNil(staged);
    XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:stagingDirectory.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:self.testDirectory.path]);
}

- (void)testDefaultRouteDoesNotDependOnAppleMailAccountState
{
    for (NSNumber* mailAvailable in @[@NO, @YES]) {
        NSString* callbackId = [NSString stringWithFormat:@"default-%@", mailAvailable];
        self.impl.mailAvailable = mailAvailable.boolValue;
        NSDictionary* result = [self openOptions:@{@"app": @"mailto:", @"to": @[@"person@example.test"]}
                                      callbackId:callbackId];

        XCTAssertEqualObjects(result[@"outcome"], @"opened");
        XCTAssertEqualObjects(self.composer.lastOpenedURL.scheme, @"mailto");
        XCTAssertEqual(self.impl.canSendMailCalls, 0u);
    }
}

- (void)testExistingPresentationReturnsBusyWithoutStartingAppleMail
{
    self.impl.mailAvailable = YES;
    TestHostViewController* host = (TestHostViewController*)self.composer.viewController;
    host.currentPresentedController = [[UIViewController alloc] init];

    NSDictionary* result = [self openOptions:@{@"app": @"apple-mail"} callbackId:@"presentation-busy"];

    XCTAssertEqualObjects(result[@"outcome"], @"busy");
    XCTAssertEqual(self.impl.canSendMailCalls, 0u);
    XCTAssertNil(self.composer.lastPresentedController);
}

- (void)testExplicitAppleMailRequiresAConfiguredAccount
{
    NSDictionary* unavailable = [self openOptions:@{@"app": @"apple-mail"} callbackId:@"apple-unavailable"];
    XCTAssertEqualObjects(unavailable[@"outcome"], @"apple_mail_unavailable");
    XCTAssertNil(self.composer.lastPresentedController);

    self.impl.mailAvailable = YES;
    XCTestExpectation* presentation = [self expectationWithDescription:@"Apple Mail composer presented"];
    self.composer.presentationHandler = ^(UIViewController* controller) {
        XCTAssertTrue([controller isKindOfClass:[UIViewController class]]);
        [presentation fulfill];
    };
    XCTestExpectation* result = [self.commandDelegate expectCallback:@"apple-available"];
    [self.composer open:[self commandWithOptions:@{@"app": @"apple-mail"} callbackId:@"apple-available"]];
    [self waitForExpectations:@[presentation] timeout:5.0];

    // Calling the delegate completes the request and verifies the selected route.
    MFMailComposeViewController* fakeController = (MFMailComposeViewController*)self.composer.lastPresentedController;
    XCTAssertNotNil(fakeController);
    [self.composer mailComposeController:fakeController didFinishWithResult:MFMailComposeResultSent error:nil];
    [self waitForExpectations:@[result] timeout:5.0];
    XCTAssertEqualObjects(self.commandDelegate.messages[@"apple-available"][@"outcome"], @"sent");
}

- (void)testAppleMailDelegateMapsEachComposerResultOnce
{
    self.impl.mailAvailable = YES;
    NSArray<NSNumber*>* mailResults = @[
        @(MFMailComposeResultSent),
        @(MFMailComposeResultSaved),
        @(MFMailComposeResultCancelled),
        @(MFMailComposeResultFailed)
    ];
    NSArray<NSString*>* outcomes = @[@"sent", @"saved", @"cancelled", @"failed"];

    for (NSUInteger index = 0; index < mailResults.count; index++) {
        NSString* callbackId = [NSString stringWithFormat:@"apple-result-%lu", (unsigned long)index];
        XCTestExpectation* presentation = [self expectationWithDescription:@"Apple Mail composer presented"];
        self.composer.presentationHandler = ^(UIViewController* controller) { [presentation fulfill]; };
        XCTestExpectation* result = [self.commandDelegate expectCallback:callbackId];
        [self.composer open:[self commandWithOptions:@{@"app": @"apple-mail"} callbackId:callbackId]];
        [self waitForExpectations:@[presentation] timeout:5.0];

        MFMailComposeViewController* controller =
            (MFMailComposeViewController*)self.composer.lastPresentedController;
        [self.composer mailComposeController:controller
                          didFinishWithResult:mailResults[index].integerValue
                                        error:nil];
        [self waitForExpectations:@[result] timeout:5.0];
        XCTAssertEqualObjects(self.commandDelegate.messages[callbackId][@"outcome"], outcomes[index]);
        XCTAssertEqualObjects(self.commandDelegate.messages[callbackId][@"success"],
                              @(index < 2));
        [self.composer mailComposeController:controller
                          didFinishWithResult:MFMailComposeResultSent
                                        error:nil];
        XCTAssertEqualObjects(self.commandDelegate.resultCounts[callbackId], @1);
    }
}

- (void)testNamedClientSchemeAndLaunchFailureAfterExport
{
    NSDictionary* named = [self openOptions:@{@"app": @"googlegmail://co", @"to": @[@"person@example.test"]}
                                  callbackId:@"named-client"];
    XCTAssertEqualObjects(self.composer.lastOpenedURL.scheme, @"googlegmail");
    XCTAssertEqualObjects(named[@"outcome"], @"opened");

    NSURL* source = [self writeFile:@"route.gpx" contents:@"track data"];
    self.composer.openURLResult = NO;
    XCTestExpectation* pickerShown = [self expectationWithDescription:@"Files export picker shown"];
    self.composer = [[TestEmailComposer alloc] init];
    self.composer.commandDelegate = self.commandDelegate;
    self.composer.viewController = [[UIViewController alloc] init];
    [self.composer pluginInitialize];
    [self.composer setValue:self.impl forKey:@"impl"];
    self.composer.openURLResult = NO;
    TestEmailComposer* composer = self.composer;
    self.composer.presentationHandler = ^(UIViewController* controller) {
        XCTAssertTrue([controller isKindOfClass:[UIDocumentPickerViewController class]]);
        [pickerShown fulfill];
    };

    XCTestExpectation* resultExpectation = [self.commandDelegate expectCallback:@"after-export"];
    [self.composer open:[self commandWithOptions:@{@"app": @"mailto:", @"attachments": @[source.path]}
                                      callbackId:@"after-export"]];
    [self waitForExpectations:@[pickerShown] timeout:5.0];

    NSURL* stagingDirectory = [self.composer valueForKey:@"stagedAttachmentDirectory"];
    NSURL* exported = [self.testDirectory URLByAppendingPathComponent:@"exported-route.gpx"];
    [[NSFileManager defaultManager] copyItemAtURL:source toURL:exported error:NULL];
    UIDocumentPickerViewController* picker = (UIDocumentPickerViewController*)self.composer.lastPresentedController;
    [self.composer documentPicker:picker didPickDocumentsAtURLs:@[exported]];
    [self waitForExpectations:@[resultExpectation] timeout:5.0];

    NSDictionary* result = self.commandDelegate.messages[@"after-export"];
    XCTAssertEqualObjects(result[@"outcome"], @"launch_failed_after_export");
    XCTAssertEqualObjects(result[@"attachmentsExported"], @YES);
    XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:stagingDirectory.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:source.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:exported.path]);
}

- (void)testPickerCancellationAndPartialExportCleanOnlyStagedFiles
{
    NSURL* first = [self writeFile:@"first.txt" contents:@"first"];
    NSURL* second = [self writeFile:@"second.txt" contents:@"second"];
    XCTestExpectation* pickerShown = [self expectationWithDescription:@"Picker shown for cancellation"];
    self.composer = [[TestEmailComposer alloc] init];
    self.composer.commandDelegate = self.commandDelegate;
    self.composer.viewController = [[UIViewController alloc] init];
    [self.composer pluginInitialize];
    [self.composer setValue:self.impl forKey:@"impl"];
    TestEmailComposer* composer = self.composer;
    self.composer.presentationHandler = ^(UIViewController* controller) { [pickerShown fulfill]; };
    XCTestExpectation* cancelled = [self.commandDelegate expectCallback:@"picker-cancel"];
    [self.composer open:[self commandWithOptions:@{@"attachments": @[first.path]}
                                      callbackId:@"picker-cancel"]];
    [self waitForExpectations:@[pickerShown] timeout:5.0];
    NSURL* cancelledStaging = [self.composer valueForKey:@"stagedAttachmentDirectory"];
    [self.composer documentPickerWasCancelled:(UIDocumentPickerViewController*)composer.lastPresentedController];
    [self waitForExpectations:@[cancelled] timeout:5.0];
    XCTAssertEqualObjects(self.commandDelegate.messages[@"picker-cancel"][@"outcome"], @"cancelled");
    XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:cancelledStaging.path]);

    XCTestExpectation* secondPickerShown = [self expectationWithDescription:@"Picker shown for partial export"];
    self.composer.presentationHandler = ^(UIViewController* controller) { [secondPickerShown fulfill]; };
    XCTestExpectation* partial = [self.commandDelegate expectCallback:@"partial-export"];
    [self.composer open:[self commandWithOptions:@{@"attachments": @[first.path, second.path]}
                                      callbackId:@"partial-export"]];
    [self waitForExpectations:@[secondPickerShown] timeout:5.0];
    NSURL* partialStaging = [self.composer valueForKey:@"stagedAttachmentDirectory"];
    NSURL* exportedFirst = [self.testDirectory URLByAppendingPathComponent:@"exported-first.txt"];
    [[NSFileManager defaultManager] copyItemAtURL:first toURL:exportedFirst error:NULL];
    [self.composer documentPicker:(UIDocumentPickerViewController*)self.composer.lastPresentedController
             didPickDocumentsAtURLs:@[exportedFirst]];
    [self waitForExpectations:@[partial] timeout:5.0];

    NSDictionary* partialResult = self.commandDelegate.messages[@"partial-export"];
    XCTAssertEqualObjects(partialResult[@"outcome"], @"export_failed");
    XCTAssertEqualObjects(partialResult[@"attachmentsExported"], @YES);
    XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:partialStaging.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:first.path]);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:second.path]);
}

- (void)testBusyRequestAndDuplicateURLCompletionCannotReuseCallback
{
    self.composer.holdOpenURLCompletion = YES;
    XCTestExpectation* firstOpen = [self expectationWithDescription:@"First URL open attempted"];
    TestEmailComposer* composer = self.composer;
    self.composer.openURLHandler = ^(NSURL* url, void (^completion)(BOOL)) {
        composer.lastOpenedURL = url;
        composer.pendingOpenURLCompletion = completion;
        [firstOpen fulfill];
    };

    XCTestExpectation* firstResult = [self.commandDelegate expectCallback:@"held-open"];
    [self.composer open:[self commandWithOptions:@{@"to": @[@"first@example.test"]} callbackId:@"held-open"]];
    XCTestExpectation* busy = [self.commandDelegate expectCallback:@"second-request"];
    [self.composer open:[self commandWithOptions:@{} callbackId:@"second-request"]];
    [self waitForExpectations:@[firstOpen, busy] timeout:5.0];
    XCTAssertEqualObjects(self.commandDelegate.messages[@"second-request"][@"outcome"], @"busy");

    void (^completion)(BOOL) = self.composer.pendingOpenURLCompletion;
    completion(YES);
    completion(NO);
    [self waitForExpectations:@[firstResult] timeout:5.0];
    XCTAssertEqualObjects(self.commandDelegate.messages[@"held-open"][@"outcome"], @"opened");
}

- (void)testInvalidAndUnsupportedExternalOptionsReturnActionableOutcomes
{
    NSDictionary* invalid = [self openOptions:@{@"to": @[@42]} callbackId:@"invalid"];
    XCTAssertEqualObjects(invalid[@"outcome"], @"invalid_options");

    NSDictionary* nullBody = [self openOptions:@{@"app": @"apple-mail", @"body": [NSNull null]}
                                      callbackId:@"null-body"];
    XCTAssertEqualObjects(nullBody[@"outcome"], @"invalid_options");

    NSDictionary* html = [self openOptions:@{@"app": @"googlegmail://co", @"isHtml": @YES}
                                  callbackId:@"html"];
    XCTAssertEqualObjects(html[@"outcome"], @"unsupported_options");

    NSDictionary* attachments = [self openOptions:@{@"app": @"googlegmail://co", @"attachments": @[@"/tmp/file.txt"]}
                                         callbackId:@"third-party-attachments"];
    XCTAssertEqualObjects(attachments[@"outcome"], @"unsupported_attachments");

    NSDictionary* missingAttachment = [self openOptions:@{@"attachments": @[@"/missing/email-composer.txt"]}
                                             callbackId:@"missing-attachment"];
    XCTAssertEqualObjects(missingAttachment[@"outcome"], @"export_failed");
}

@end
