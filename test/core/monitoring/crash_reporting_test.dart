import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pebble_routines/core/config/app_runtime_config.dart';
import 'package:pebble_routines/core/monitoring/crash_reporting.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('crash reports retain source locations without personal data', () async {
    const private = 'private-test@example.invalid';
    final options = SentryFlutterOptions();
    configureSentryOptions(
      options,
      const AppRuntimeConfig(
        environment: AppEnvironment.production,
        accountDeletionUrl: null,
      ),
    );
    expect(options.sendDefaultPii, isFalse);
    expect(options.enableNativeCrashHandling, isFalse);
    expect(options.maxBreadcrumbs, 0);
    expect(options.attachScreenshot, isFalse);
    expect(options.enablePrintBreadcrumbs, isFalse);
    final event = SentryEvent(
      message: SentryMessage(private),
      transaction: '/r/#$private',
      user: SentryUser(id: private),
      request: SentryRequest(url: 'https://example.invalid/?q=$private'),
      tags: const {'account': private},
      breadcrumbs: [Breadcrumb(message: private)],
      contexts: Contexts(
        device: SentryDevice(name: private, model: 'Phone'),
      ),
      exceptions: [
        SentryException(
          type: 'FormatException',
          value: private,
          mechanism: Mechanism(
            type: 'FlutterError',
            handled: false,
            description: private,
          ),
          stackTrace: SentryStackTrace(
            frames: [
              SentryStackFrame(
                fileName: '/users/$private/main.dart',
                absPath: '/users/$private/main.dart',
                lineNo: 23,
                vars: const {'input': private},
              ),
            ],
          ),
        ),
        SentryException(type: 'StateError', value: private),
      ],
    );
    final report = (await options.beforeSend!(event, Hint()))!;
    expect(jsonEncode(report.toJson()), isNot(contains(private)));
    expect(report.eventId, event.eventId);
    expect(report.contexts.device?.model, 'Phone');
    final error = report.exceptions!.first;
    expect(error.type, 'FormatException');
    expect(error.mechanism?.handled, isFalse);
    expect(error.stackTrace!.frames.single.fileName, 'main.dart');
    expect(error.stackTrace!.frames.single.lineNo, 23);
  });
}
