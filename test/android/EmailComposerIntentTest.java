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

package de.appplant.cordova.emailcomposer;

import android.content.Context;
import android.content.Intent;
import android.net.Uri;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.ArrayList;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

/**
 * Checks email intent construction against the package manager of the test device.
 */
@RunWith(AndroidJUnit4.class)
public class EmailComposerIntentTest {

    private Context context;
    private Impl impl;

    @Before
    public void setUp() {
        context = InstrumentationRegistry.getInstrumentation().getTargetContext();
        impl = new Impl(context);
    }

    /**
     * The default route remains a filled mail intent even when no email handler
     * is installed, leaving the plugin's activity-not-found path to report the result.
     */
    @Test
    public void defaultRouteReturnsFilledMailIntentWithoutResolvingHandlers()
            throws JSONException {
        JSONObject properties = new JSONObject()
                .put("app", "mailto:")
                .put("to", new JSONArray().put("support@example.com"))
                .put("subject", "Route test")
                .put("body", "Body");

        Intent draft = impl.getDraft(properties);

        assertEquals(Intent.ACTION_SENDTO, draft.getAction());
        assertEquals("mailto", draft.getData().getScheme());
        assertEquals("support@example.com", draft.getStringArrayExtra(Intent.EXTRA_EMAIL)[0]);
        assertEquals("Route test", draft.getStringExtra(Intent.EXTRA_SUBJECT));
        assertEquals("Body", draft.getStringExtra(Intent.EXTRA_TEXT));
        assertNull(draft.getPackage());
    }

    /**
     * A missing explicit package falls back to the default mail intent without
     * building a chooser whose candidates may be empty.
     */
    @Test
    public void missingExplicitPackageFallsBackToDefaultRoute() throws JSONException {
        JSONObject properties = new JSONObject()
                .put("app", "test.email.client.that.is.not.installed");

        Intent draft = impl.getDraft(properties);

        assertEquals(Intent.ACTION_SENDTO, draft.getAction());
        assertEquals("mailto", draft.getData().getScheme());
        assertNull(draft.getPackage());
    }

    /**
     * An installed explicit package keeps the targeted-client behaviour.
     */
    @Test
    public void installedExplicitPackageIsAppliedToDraft() throws JSONException {
        String packageName = context.getPackageName();
        JSONObject properties = new JSONObject().put("app", packageName);

        Intent draft = impl.getDraft(properties);

        assertEquals(packageName, draft.getPackage());
    }

    /**
     * One attachment uses SEND and retains the URI grant required by receivers.
     */
    @Test
    public void singleAttachmentUsesSendIntentAndReadGrant() throws JSONException {
        Uri attachment = Uri.parse("content://email-composer.test/log.txt");
        JSONObject properties = new JSONObject()
                .put("attachments", new JSONArray().put(attachment.toString()));

        Intent draft = impl.getDraft(properties);

        assertEquals(Intent.ACTION_SEND, draft.getAction());
        assertEquals(attachment, (Uri) draft.getParcelableExtra(Intent.EXTRA_STREAM));
        assertTrue((draft.getFlags() & Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0);
    }

    /**
     * Multiple attachments use SEND_MULTIPLE and preserve every supplied URI.
     */
    @Test
    public void multipleAttachmentsUseSendMultipleIntent() throws JSONException {
        Uri first = Uri.parse("content://email-composer.test/first.txt");
        Uri second = Uri.parse("content://email-composer.test/second.txt");
        JSONObject properties = new JSONObject()
                .put("attachments", new JSONArray()
                        .put(first.toString())
                        .put(second.toString()));

        Intent draft = impl.getDraft(properties);
        ArrayList<Uri> attachments = draft.getParcelableArrayListExtra(Intent.EXTRA_STREAM);

        assertEquals(Intent.ACTION_SEND_MULTIPLE, draft.getAction());
        assertEquals(2, attachments.size());
        assertEquals(first, attachments.get(0));
        assertEquals(second, attachments.get(1));
        assertTrue((draft.getFlags() & Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0);
    }
}
