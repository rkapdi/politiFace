import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Whether [error] is the network or an aged-out token rather than a fault
/// in the request: no connection, a connection iOS closed while the app was
/// suspended, a server hiccup, or an access token that expired on the way.
/// The same call is expected to work when tried again later.
bool isTransientNetworkError(Object error) => switch (error) {
      AuthRetryableFetchException() => true,
      ClientException() => true,
      IOException() => true,
      TimeoutException() => true,
      // PostgREST: JWT expired.
      PostgrestException(code: 'PGRST303') => true,
      _ => false,
    };
