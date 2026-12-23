import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'package:pebble_routines/core/config/app_runtime_config.dart';

/// Crash reporting only runs when a SENTRY_DSN dart-define is supplied at
/// build time. Local builds without a DSN never initialise Sentry at all.
const String sentryDsn = String.fromEnvironment('SENTRY_DSN');

bool get isCrashReportingConfigured => sentryDsn.isNotEmpty;

/// Crashes only: no tracing, no replay, no screenshots, and no user identity.
/// Pebble is local-first; nothing a user typed, recorded, or photographed may
/// leave the device through a crash report. If crash reporting ever grows
/// beyond stack traces + device/OS/app-version, update LEGAL_PROCESSOR_MAP.md,
/// the privacy policy, and the Play Data safety form first.
void configureSentryOptions(
  SentryFlutterOptions options,
  AppRuntimeConfig config,
) {
  options.dsn = sentryDsn;
  options.environment = config.environment.name;
  options.sendDefaultPii = false;
  // Native crash events bypass the Dart beforeSend allowlist.
  options.enableNativeCrashHandling = false;
  options.attachScreenshot = false;
  // attachViewHierarchy, tracing, and session replay are all off by default
  // and must stay off; see the privacy note above before changing any of them.
  options.maxBreadcrumbs = 0;
  options.enablePrintBreadcrumbs = false;
  options.beforeSend = (event, hint) => sanitiseCrashEvent(event);
}

/// Build a new report so that exception text, deep links, request bodies,
/// user identifiers and arbitrary SDK attachments to event fields stay out.
/// A thrown FormatException, for example, can include the entire input.
SentryEvent sanitiseCrashEvent(SentryEvent event) {
  final device = event.contexts.device;
  final os = event.contexts.operatingSystem;
  return SentryEvent(
    eventId: event.eventId,
    timestamp: event.timestamp,
    platform: event.platform,
    release: event.release,
    environment: event.environment,
    dist: event.dist,
    level: event.level,
    sdk: event.sdk,
    contexts: Contexts(
      device: device == null ? null : SentryDevice(model: device.model),
      operatingSystem: os == null
          ? null
          : SentryOperatingSystem(name: os.name, version: os.version),
    ),
    message: event.message == null ? null : SentryMessage('Application error'),
    exceptions: event.exceptions?.map((error) {
      final trace = error.stackTrace;
      return SentryException(
        type: error.type,
        value: '[redacted]',
        mechanism: error.mechanism == null
            ? null
            : Mechanism(
                type: error.mechanism!.type,
                handled: error.mechanism!.handled,
              ),
        stackTrace: trace == null
            ? null
            : SentryStackTrace(
                frames: [
                  for (final frame in trace.frames)
                    SentryStackFrame(
                      function: frame.function,
                      fileName: _sourceFile(frame.fileName),
                      lineNo: frame.lineNo,
                      colNo: frame.colNo,
                      inApp: frame.inApp,
                      instructionAddr: frame.instructionAddr,
                    ),
                ],
              ),
      );
    }).toList(),
  );
}

String? _sourceFile(String? path) {
  final file = path?.split(RegExp(r'[/\\]')).last;
  return file != null && RegExp(r'^[\w.-]+\.dart$').hasMatch(file)
      ? file
      : null;
}

/// Reports an error Pebble recovered from (the app carried on). Always logged
/// locally; sent to Sentry only when crash reporting is configured, under the
/// same privacy options as crashes. [context] must be a fixed label, never
/// user content.
void reportRecoveredError(
  Object error,
  StackTrace stackTrace, {
  required String context,
}) {
  debugPrint('[$context] ${error.runtimeType}');
  if (!isCrashReportingConfigured) return;
  unawaited(Sentry.captureException(error, stackTrace: stackTrace));
}
