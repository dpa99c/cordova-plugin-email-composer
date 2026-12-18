const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '..', 'www', 'email_composer.js'), 'utf8');

function loadPlugin(platformId, userAgent) {
    const calls = [];
    const listeners = {};
    const exec = function (success, error, service, action, args) {
        calls.push({success, error, service, action, args});
    };
    const context = {
        exports: {},
        navigator: {userAgent: userAgent || ''},
        window: {
            Windows: platformId === 'windows',
            cordova: {platformId}
        },
        document: {
            addEventListener: function (event, callback) {
                listeners[event] = callback;
            },
            removeEventListener: function (event, callback) {
                if (listeners[event] === callback) delete listeners[event];
            }
        },
        require: function (name) {
            assert.equal(name, 'cordova/exec');
            return exec;
        }
    };
    vm.runInNewContext(source, context, {filename: 'email_composer.js'});
    return {plugin: context.exports, calls, listeners};
}

test('iOS uses the native default route and maps one structured completion', function () {
    const {plugin, calls, listeners} = loadPlugin('ios', 'iPhone');
    const scope = {name: 'callback scope'};
    const results = [];

    plugin.open({to: 'walk+test@example.com', subject: 'A & B'}, function () {
        results.push({scope: this, args: Array.from(arguments)});
    }, scope);

    assert.equal(calls.length, 1);
    assert.equal(calls[0].action, 'open');
    assert.equal(calls[0].args[0].app, 'mailto:');
    assert.deepEqual(Array.from(calls[0].args[0].to), ['walk+test@example.com']);
    assert.equal(listeners.resume, undefined);

    calls[0].success({success: true, outcome: 'opened', attachmentsExported: true});
    calls[0].error('late bridge error');
    calls[0].success({success: false, outcome: 'failed'});

    assert.equal(results.length, 1);
    assert.equal(results[0].scope, scope);
    assert.deepEqual(results[0].args.slice(0, 2), [true, 'opened']);
    assert.deepEqual(Object.assign({}, results[0].args[2]), {
        success: true,
        outcome: 'opened',
        attachmentsExported: true
    });
});

test('iOS bridge errors map to a single failed result', function () {
    const {plugin, calls} = loadPlugin('ios', 'iPhone');
    const results = [];

    plugin.open(function () {
        results.push(Array.from(arguments));
    });
    calls[0].error(new Error('Cordova bridge failed'));
    calls[0].success({success: true, outcome: 'opened'});

    assert.equal(results.length, 1);
    assert.deepEqual(results[0].slice(0, 2), [false, 'failed']);
    assert.deepEqual(Object.assign({}, results[0][2]), {
        success: false,
        outcome: 'failed',
        attachmentsExported: false
    });
});

test('iOS preserves the Apple Mail option and maps third-party aliases', function () {
    const {plugin, calls} = loadPlugin('ios', 'iPhone');
    plugin.open({app: 'apple-mail'});
    plugin.open({app: 'gmail'});
    plugin.open({app: 'outlook'});
    plugin.open({app: 'custom-mail://compose'});

    assert.equal(calls[0].args[0].app, 'apple-mail');
    assert.equal(calls[1].args[0].app, 'googlegmail://co');
    assert.equal(calls[2].args[0].app, 'ms-outlook://compose');
    assert.equal(calls[3].args[0].app, 'custom-mail://compose');
});

test('Android keeps the existing bridge arguments and callback result', function () {
    const {plugin, calls} = loadPlugin('android', 'Android');
    const results = [];

    plugin.open({app: 'gmail'}, function () {
        results.push(Array.from(arguments));
    });
    plugin.open({app: 'custom-mail://compose'});

    assert.equal(calls.length, 2);
    assert.equal(calls[0].error, null);
    assert.equal(calls[0].service, 'EmailComposer');
    assert.equal(calls[0].action, 'open');
    assert.equal(calls[0].args[0].app, 'com.google.android.gm');
    assert.equal(calls[1].args[0].app, 'mailto:');
    calls[0].success(true);
    assert.deepEqual(results, [[true]]);
});

test('Windows retains its resume callback for explicit client schemes', function () {
    const {plugin, calls, listeners} = loadPlugin('windows', 'Windows');
    const results = [];
    plugin.open({app: 'gmail'}, function () {
        results.push(Array.from(arguments));
    });

    assert.equal(typeof listeners.resume, 'function');
    calls[0].success(true);
    listeners.resume();
    assert.deepEqual(results, [[true], []]);
    assert.equal(listeners.resume, undefined);
});
