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
