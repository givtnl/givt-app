import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:http/http.dart';
import 'package:http_interceptor/http_interceptor.dart'
    show InterceptedClient, RetryPolicy;

/// Retry policy used by the EU [InterceptedClient] to refresh expired OAuth
/// sessions on HTTP 401 responses via [AuthCubit].
class ExpiredTokenRetryPolicy extends RetryPolicy {
  ExpiredTokenRetryPolicy({
    AuthCubit? Function()? authCubitResolver,
  }) : _authCubitResolver = authCubitResolver ?? _defaultAuthCubitResolver;

  final AuthCubit? Function() _authCubitResolver;

  static AuthCubit? _defaultAuthCubitResolver() {
    if (!getIt.isRegistered<AuthCubit>()) {
      return null;
    }
    return getIt<AuthCubit>();
  }

  @override
  int maxRetryAttempts = 2;

  @override
  Future<bool> shouldAttemptRetryOnResponse(BaseResponse response) async {
    if (response.statusCode != 401) {
      return false;
    }
    if (_isTokenEndpoint(response.request?.url)) {
      return false;
    }
    final authCubit = _authCubitResolver();
    if (authCubit == null) {
      return false;
    }
    final headers = response.request?.headers;
    final authHeader = headers?['Authorization'] ?? headers?['authorization'];
    return authCubit.handleUnauthorizedResponse(
      failedAuthorizationHeader: authHeader,
    );
  }

  static bool _isTokenEndpoint(Uri? url) {
    if (url == null) {
      return false;
    }
    return url.path.toLowerCase() == '/oauth2/token';
  }
}
