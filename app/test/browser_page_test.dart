import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/browser/browser_address.dart';
import 'package:nushi/browser/browser_page.dart';
import 'package:nushi/browser/browser_page_macos.dart' show failureKind;
import 'package:nushi/preview/preview_entry.dart';
import 'package:nushi/text/clock.dart';
import 'package:nushi/web/web_page.dart';

import 'fake_web_views.dart';

// What a browser tab loads and what its address field takes (ADR 0094).
void main() {
  group('what a browser tab loads', () {
    // The test's clock stands still once a test runs (fixtureNow).
    DateTime press() => clock().subtract(const Duration(milliseconds: 200));
    DateTime old() => clock().subtract(const Duration(seconds: 5));
    // From a dev server's page, which may go anywhere, the local network
    // too (browser_local_test has the rest).
    const shown = 'http://localhost:3000/';
    PageNavigation main(String url, [DateTime? pressed]) =>
        browserNavigation(url, mainFrame: true, pressed: pressed, from: shown);

    test('web pages anywhere, and a blank one, stay in the tab', () {
      for (final url in [
        'http://localhost:3000/',
        'http://LOCALHOST:5173/app?x=1#top',
        'https://127.0.0.1:8443/',
        'http://127.4.5.6/',
        'http://[::1]:4000/',
        'https://example.com/',
        'http://example.com/login',
        'http://192.168.7.5:3000/',
        'http://localhost.example.com/',
        'http://0.0.0.0:3000/',
        'about:blank',
      ]) {
        expect(main(url), PageNavigation.stay, reason: url);
      }
    });

    test('mail goes to its app only on a press', () {
      const mail = 'mailto:me@example.com';
      expect(main(mail), PageNavigation.drop);
      expect(main(mail, old()), PageNavigation.drop);
      expect(main(mail, press()), PageNavigation.open);
    });

    test('a file, and other schemes, go nowhere, a press or not', () {
      for (final url in [
        'file:///etc/passwd',
        'file:///Users/me/nushi/site/index.html',
        'data:text/html,<p>hi',
        'javascript:alert(1)',
        'blob:http://localhost:3000/1234',
        'about:srcdoc',
        'ftp://localhost/',
        'x-apple.systempreferences:',
        'zoommtg://zoom.us/join',
        'http:///no-host',
        // A user name reads as the host (fix review 2026-11-06).
        'http://localhost@example.com/',
        'https://www.paypal.com@evil.example/signin',
        'https://user:pass@example.com/',
      ]) {
        expect(main(url, press()), PageNavigation.drop, reason: url);
      }
    });

    test('a frame in the page loads anything but a file', () {
      PageNavigation frame(String url) =>
          browserNavigation(url, mainFrame: false);
      expect(frame('https://www.youtube.com/embed/x'), PageNavigation.stay);
      expect(frame('about:srcdoc'), PageNavigation.stay);
      expect(frame('file:///etc/passwd'), PageNavigation.drop);
    });

    // Fix review 2026-11-06: a Space or Return typed into a local page's
    // form let the page's script send the default browser anywhere; only
    // the pointer's press counts for a browser tab.
    test('the press is asked only for mail, and only a pointer’s', () async {
      var asked = 0;
      fakeWebViews().since = ({pointerOnly = false}) async {
        asked++;
        expect(pointerOnly, isTrue);
        return const Duration(milliseconds: 100);
      };
      Future<PageNavigation> go(String url) =>
          browserPageNavigation(url, mainFrame: true, from: shown);
      expect(await go('http://localhost:3000/'), PageNavigation.stay);
      expect(await go('https://example.com/'), PageNavigation.stay);
      expect(await go('file:///etc/passwd'), PageNavigation.drop);
      expect(await go('data:text/html,x'), PageNavigation.drop);
      expect(asked, 0);
      expect(await go('mailto:me@example.com'), PageNavigation.open);
      expect(asked, 1);
    });

    test('loopback is localhost and its names, 127.0.0.0/8 and ::1 only', () {
      for (final h in [
        'localhost',
        'app.localhost',
        'A.B.LOCALHOST',
        '127.0.0.1',
        '127.255.0.9',
        '::1',
      ]) {
        expect(isLoopback(h), isTrue, reason: h);
      }
      for (final h in [
        '',
        '127.0.0',
        '127.0.0.01',
        '128.0.0.1',
        '::2',
        'localhost.example.com',
        'notlocalhost',
      ]) {
        expect(isLoopback(h), isFalse, reason: h);
      }
    });
  });

  test('what the address field takes', () {
    String? to(String text) => addressOf(text)?.toString();
    // This Mac, as before: http.
    expect(to('localhost:3000'), 'http://localhost:3000');
    expect(to('localhost'), 'http://localhost');
    expect(to('3000'), 'http://localhost:3000');
    expect(to(':5173'), 'http://localhost:5173');
    expect(to('1'), 'http://localhost:1');
    expect(to('65535'), 'http://localhost:65535');
    expect(to(' 127.0.0.1:8080/app '), 'http://127.0.0.1:8080/app');
    expect(to('[::1]:3000'), 'http://[::1]:3000');
    expect(to('localhost:3000/app'), 'http://localhost:3000/app');
    // The user's own network: http.
    expect(to('192.168.7.5:3000'), 'http://192.168.7.5:3000');
    expect(to('10.0.0.2'), 'http://10.0.0.2');
    expect(to('printer.local'), 'http://printer.local');
    expect(to('app.localhost:5173'), 'http://app.localhost:5173');
    expect(to('devbox:8080'), 'http://devbox:8080');
    // Any other name: https.
    expect(to('example.com'), 'https://example.com');
    expect(to('Example.COM/docs?q=1#top'), 'https://example.com/docs?q=1#top');
    expect(to('example.com:8443/app'), 'https://example.com:8443/app');
    expect(to('sub.example.co.uk'), 'https://sub.example.co.uk');
    // A scheme typed is kept.
    expect(to('http://example.com/'), 'http://example.com/');
    expect(to('https://localhost:8443/'), 'https://localhost:8443/');
    expect(to('HTTPS://example.com'), 'https://example.com');
    expect(to('about:blank'), 'about:blank');
    for (final no in [
      '',
      '   ',
      // Not an address: no search engine, the field says so.
      'tea',
      'how to brew tea',
      'example .com',
      'me@example.com',
      'https://me@example.com/',
      // Not for the tab.
      'file:///etc/passwd',
      'javascript:alert(1)',
      'javascript://%0aalert(1)',
      'data:text/html,x',
      'ftp://localhost/',
      'mailto:me@example.com',
      'about:srcdoc',
      // No such port: the field says why, not WebKit.
      '99999',
      '0',
      ':65536',
      'localhost:99999',
      'example.com:70000',
    ]) {
      expect(addressOf(no), isNull, reason: no);
    }
  });

  test('a page over plain http from another machine is marked', () {
    for (final a in [
      'http://example.com/',
      'http://192.168.7.5:3000/',
      'http://printer.local/',
    ]) {
      expect(notSecure(a), isTrue, reason: a);
    }
    for (final a in [
      '',
      'https://example.com/',
      'http://localhost:3000/',
      'http://127.0.0.1/',
      'http://[::1]:4000/',
      'http://app.localhost:5173/',
      'about:blank',
    ]) {
      expect(notSecure(a), isFalse, reason: a);
    }
  });

  test('a page that didn’t load says why', () {
    expect(
      failedHeading(failureKind(-1202), 'self-signed.badssl.com'),
      'self-signed.badssl.com’s certificate isn’t valid',
    );
    expect(
      failedHeading(failureKind(-1201), 'expired.example'),
      contains('certificate'),
    );
    expect(
      failedHeading(failureKind(-1200), 'example.com'),
      'Can’t connect securely to example.com',
    );
    expect(
      failedHeading(failureKind(-1004), 'localhost:3000'),
      'Can’t reach localhost:3000',
    );
    expect(
      failedHeading(PageFailureKind.badCertificate, ''),
      'The page didn’t load',
    );
  });

  test('a host as people read it, never a user name', () {
    expect(hostOf('https://example.com/docs'), 'example.com');
    expect(hostOf('http://localhost:3000/'), 'localhost:3000');
    expect(hostOf('http://[::1]:4000/'), '[::1]:4000');
    expect(hostOf('https://www.paypal.com@evil.example/'), 'evil.example');
    expect(hostOf('https://a:b@evil.example:8443/'), 'evil.example:8443');
    expect(hostOf('about:blank'), '');
    expect(hostOf(''), '');
  });

  test('what the address field opens as a file', () {
    for (final (text, path) in [
      ('file:///Users/me/a.md', '/Users/me/a.md'),
      ('  FILE:///Users/me/a.md ', '/Users/me/a.md'),
      ('file://localhost/etc/hosts', '/etc/hosts'),
      ('file:///Users/me/My%20plan.md', '/Users/me/My plan.md'),
      ('/Users/me/nushi/README.md', '/Users/me/nushi/README.md'),
      ('/Users/me/My plan.md', '/Users/me/My plan.md'),
      ('/', '/'),
      // Dart reads a bad escape as the characters themselves.
      ('file:///bad%zz', '/bad%zz'),
    ]) {
      expect(fileAddressOf(text), path, reason: text);
    }
    for (final text in [
      'file://server/share/a.md', // another machine's
      'file:a.md',
      'file:',
      'file:///not-utf8-%FF',
      '//example.com/a',
      'a.md',
      '~/a.md',
      'https://example.com/a.md',
      'localhost:3000',
      '',
    ]) {
      expect(fileAddressOf(text), isNull, reason: text);
    }
  });

  test('a page’s file: link still goes nowhere, a press or not', () {
    final pressed = clock().subtract(const Duration(milliseconds: 100));
    for (final url in ['file:///etc/passwd', 'file://localhost/etc/hosts']) {
      expect(
        browserNavigation(url, mainFrame: true, pressed: pressed),
        PageNavigation.drop,
      );
      expect(browserNavigation(url, mainFrame: false), PageNavigation.drop);
    }
  });

  test('a web page is http or https to a host, not a blank page', () {
    for (final url in [
      'https://example.com/',
      'http://localhost:3000/app',
      'http://[::1]:4000/',
    ]) {
      expect(isWebPage(Uri.parse(url)), isTrue, reason: url);
    }
    for (final url in [
      'about:blank',
      'file:///etc/passwd',
      'https://u@evil.example/',
      'mailto:me@example.com',
      'http:///no-host',
    ]) {
      expect(isWebPage(Uri.parse(url)), isFalse, reason: url);
    }
    expect(isWebPage(null), isFalse);
  });

  // Fix review 2026-11-06: WebKit's URL is a navigation's from its start.
  test('the address moves on a commit, and within the origin shown', () {
    final tab = BrowserTab('https://bank.example/');
    final page = PageAddress(tab)
      // Nothing committed yet: WebKit's URL isn't taken.
      ..changed('https://elsewhere.example/');
    expect(tab.address.value, 'https://bank.example/');
    page.committed('http://evil.example/');
    expect(tab.address.value, 'http://evil.example/');
    for (final away in [
      'https://www.mybank.com:444/', // another host
      'https://evil.example/', // another scheme
      'http://evil.example:8080/', // another port
      'not a url %',
    ]) {
      page.changed(away);
      expect(tab.address.value, 'http://evil.example/', reason: away);
    }
    page.changed('http://EVIL.example:80/two?x#y'); // its own history
    expect(tab.address.value, 'http://EVIL.example:80/two?x#y');
    // A blank page over it keeps the address, and the origin.
    page
      ..committed('about:blank')
      ..changed('http://evil.example/three');
    expect(tab.address.value, 'http://evil.example/three');
    page.committed('https://www.paypal.com@evil.example/signin');
    expect(tab.address.value, 'https://evil.example/signin');
    page.changed('https://x@evil.example/again');
    expect(tab.address.value, 'https://evil.example/again');
  });
}
