/// Structured error codes for explicit, recoverable, non-destructive handling.
enum AppErrorCode {
  validation,
  notFound,
  database,
  backupCorrupt,
  backupInvalidExtension,
  backupChecksumMismatch,
  backupUnsupportedVersion,
  backupTooLarge,
  io,
  permissionDenied,
  unknown,
}

class AppError {
  const AppError(this.code, this.message, {this.cause});

  final AppErrorCode code;
  final String message;
  final Object? cause;

  @override
  String toString() => 'AppError(${code.name}: $message)';
}

/// Lightweight typed result avoiding silent failures or uncaught UI crashes.
sealed class AppResult<T> {
  const AppResult();

  bool get isOk => this is Ok<T>;
  bool get isErr => this is Err<T>;

  T? get valueOrNull => this is Ok<T> ? (this as Ok<T>).value : null;
  AppError? get errorOrNull => this is Err<T> ? (this as Err<T>).error : null;

  R when<R>({
    required R Function(T value) ok,
    required R Function(AppError error) err,
  }) =>
      switch (this) {
        Ok<T>(:final value) => ok(value),
        Err<T>(:final error) => err(error),
      };
}

final class Ok<T> extends AppResult<T> {
  const Ok(this.value);
  final T value;
}

final class Err<T> extends AppResult<T> {
  const Err(this.error);
  final AppError error;
}
