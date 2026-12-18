To test this plugin create a new repo from scratch

```
cordova create test-email-composer com.test.email.composer testEmailComposer
cd test-email-composer
cordova platform add android|ios
cordova plugin add https://github.com/katzer/cordova-plugin-email-composer.git
```

In `www/index.html` add the following line right after the `<p>` tag containing `Device is Ready`

```html
<br><br><br>
<button id="test-email-composer" type="button">Click to test Email Composer</button>
```

In `www/js/index.js` add the following at the end of the function `onDeviceReady`

```js
document.getElementById('test-email-composer')
    .addEventListener('click', function (event) {
        cordova.plugins.email.open({
            from:       'from_test@test.com', // sending email account (iOS only)
            to:         ['to_test@test.com'], // email addresses for TO field
            cc:         ['cc_test@test.com'], // email addresses for CC field
            bcc:        ['bcc_test@test.com'], // email addresses for BCC field
            subject:    'teste', // subject of the email
            attachments: ['base64:icon.png//iVBORw0KGgoAAAANSUhEUgAAADwAAAA8CAYAAAA6'],
            body:       'teste' // email body
        });
    })
```

Then connect your device with a USB cable and run

```
cordova run android --device
```


## Android intent tests

The instrumentation tests exercise the intent created by the plugin on the
device package manager. From an Android Cordova host that has this plugin
installed, copy `test/android/EmailComposerIntentTest.java` into
`app/src/androidTest/java/de/appplant/cordova/emailcomposer/`. Add
`androidx.test.runner.AndroidJUnitRunner` as the app's instrumentation
runner and add these test dependencies:

```groovy
androidTestImplementation 'androidx.test:runner:1.6.2'
androidTestImplementation 'androidx.test.ext:junit:1.2.1'
```

Connect an API 30 or later device and run:

```sh
./gradlew :app:connectedAndroidTest
```

The tests cover the default and unavailable-package fallbacks, explicit
package targeting, and the intent shape and URI grants for one or multiple
attachments. When the host uses the modern
`app/src/main/AndroidManifest.xml` layout, also verify that Cordova adds the
email composer FileProvider there and adds a single `SENDTO`/`mailto` query.

## iOS and JavaScript tests

Run the iOS native tests on an available simulator from the plugin repository:

```sh
xcodebuild test \
  -project test/ios/EmailComposerTests.xcodeproj \
  -scheme EmailComposerTests \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  CODE_SIGNING_ALLOWED=NO
```

The XCTest target compiles the plugin's iOS source directly. Its small Cordova
API stubs and overridden URL/presentation hooks let the tests check routing,
completion outcomes, busy requests, Files export and cleanup without opening
system UI.

Run the JavaScript bridge tests with Node's built-in test runner:

```sh
node --test test/email_composer.test.js
```

For device verification, select a non-Apple default mail app in iOS Settings
and open a text-only draft from the Cordova host. Confirm that the selected app
opens even when Apple Mail is unavailable. Repeat with an attachment in the
host app's mail-app selection flow. When an Apple Mail account is configured,
choose `Apple "Mail"` and confirm the in-app composer contains the attachment.
Choose `Another email app` and verify the host then asks whether to save copies
to Files; save them, attach them in the opened default-app draft, and confirm
the original app file remains. Without an Apple Mail account, confirm the first
prompt offers only `Another email app` and `Cancel`. Also cancel each prompt,
the composer, and the Files picker.
