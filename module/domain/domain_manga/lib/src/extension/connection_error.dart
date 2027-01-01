import 'package:core_network/core_network.dart';

/// Whether [error] means that the request did not reach the site: the
/// connection failed, or the page did not load. Not true for an answer of the
/// site (an HTTP status, a bot check) or for a script fault.
///
/// Usage: pass an error that went through `mapNetworkError`.
bool isConnectionError(Object error) {
  return error is NetworkException ||
      error is PageLoadException ||
      isTransientLoadError(error);
}
