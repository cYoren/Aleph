/// Removes anything a reader typed, asked, or opened before a crash report
/// leaves the device.
///
/// Crash reports are useful because of the exception type and stack trace, not
/// because of the screen text around them. URLs keep their origin and path but
/// lose query parameters and fragments, which is where a search, a reference,
/// or a question would otherwise travel.
library;

import 'package:sentry_flutter/sentry_flutter.dart';

const Set<String> _safeBreadcrumbKeys = {
  'url',
  'uri',
  'method',
  'status_code',
  'reason',
  'duration',
  'request_body_size',
  'response_body_size',
  'start_timestamp',
  'end_timestamp',
  'view.id',
  'view.class',
  'route',
  'route.name',
};

const Set<String> _blockedTagPattern = {
  'email',
  'name',
  'question',
  'query',
  'search',
  'text',
  'message',
  'content',
  'note',
  'prompt',
};

/// Drops query parameters and fragments from a URL or path.
///
/// A bare string that is not a URL is still cut at its first `?` or `#`, so a
/// route like `/reading?book=GEN&verse=1` becomes `/reading`.
String? stripUrlParameters(String? value) {
  if (value == null) return null;
  var stripped = value;
  final hash = stripped.indexOf('#');
  if (hash >= 0) stripped = stripped.substring(0, hash);
  final query = stripped.indexOf('?');
  if (query >= 0) stripped = stripped.substring(0, query);
  return stripped;
}

String _scrubUrlValue(String value) {
  final stripped = stripUrlParameters(value) ?? '';
  return stripped.length > 512 ? stripped.substring(0, 512) : stripped;
}

Map<String, dynamic>? _scrubBreadcrumbData(Map<String, dynamic>? data) {
  if (data == null || data.isEmpty) return null;
  final clean = <String, dynamic>{};
  for (final entry in data.entries) {
    final key = entry.key;
    if (!_safeBreadcrumbKeys.contains(key)) continue;
    final value = entry.value;
    if (value is String) {
      if (value.length > 512) continue;
      final isUrlKey = key == 'url' ||
          key == 'uri' ||
          key == 'route' ||
          key == 'route.name';
      clean[key] = isUrlKey ? _scrubUrlValue(value) : value;
    } else if (value is num || value is bool) {
      clean[key] = value;
    }
  }
  return clean.isEmpty ? null : clean;
}

/// Sanitises one breadcrumb before Sentry stores it on the scope.
///
/// The message is dropped because it can contain widget text or a typed
/// question. Only the category, type, level, time and a short allowlist of
/// navigation/HTTP metadata survive.
Breadcrumb? scrubBreadcrumb(Breadcrumb? breadcrumb) {
  if (breadcrumb == null) return null;
  return Breadcrumb(
    message: null,
    timestamp: breadcrumb.timestamp,
    category: breadcrumb.category,
    data: _scrubBreadcrumbData(breadcrumb.data),
    level: breadcrumb.level,
    type: breadcrumb.type,
  );
}

SentryRequest? _scrubRequest(SentryRequest? request) {
  if (request == null) return null;
  return SentryRequest(
    method: request.method,
    url: stripUrlParameters(request.url),
  );
}

Map<String, String>? _scrubTags(Map<String, String>? tags) {
  if (tags == null || tags.isEmpty) return null;
  final clean = <String, String>{};
  for (final entry in tags.entries) {
    final key = entry.key.toLowerCase();
    if (_blockedTagPattern.any(key.contains)) continue;
    final value = entry.value;
    if (value.length > 128) continue;
    clean[entry.key] = _scrubUrlValue(value);
  }
  return clean.isEmpty ? null : clean;
}

/// Sanitises an event in `beforeSend`, or returns null to drop it when a
/// required field is missing.
///
/// Keeps exception types and stack traces so crashes stay actionable, and
/// removes message text, request bodies, query parameters, headers, cookies,
/// user data, extra values and context blobs.
SentryEvent? scrubSentryEvent(SentryEvent? event) {
  if (event == null) return null;
  event.message = null;
  event.transaction = stripUrlParameters(event.transaction);
  event.culprit = null;
  event.user = null;
  event.serverName = null;
  // ignore: deprecated_member_use
  event.extra?.clear();
  event.contexts.clear();
  event.tags = _scrubTags(event.tags);
  event.request = _scrubRequest(event.request);
  event.breadcrumbs = event.breadcrumbs
      ?.map(scrubBreadcrumb)
      .whereType<Breadcrumb>()
      .toList(growable: false);
  if (event is SentryTransaction) {
    // Trace spans carry descriptions and data maps that can include routes,
    // searches or reader text; drop them rather than trying to guess.
    event.spans.clear();
  }
  event.exceptions = event.exceptions?.map((exception) {
    return SentryException(
      type: exception.type,
      value: exception.type,
      module: exception.module,
      stackTrace: exception.stackTrace,
      mechanism: exception.mechanism,
      threadId: exception.threadId,
    );
  }).toList(growable: false);
  return event;
}
