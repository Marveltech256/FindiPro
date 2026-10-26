# FindiPro 1.0.8 (26)

```text
Improved recovery of unfinished admin-created provider accounts.
Fixed duplicate-request errors when retrying matching provider details.
Added clearer setup and connection error messages.
Fixed sign-in enablement for admin-created provider accounts.
Provider listings refresh after successful account creation.
```

Retry recovery retains the original Firebase/profile/provider identity. It checks
the administrator, normalized details and original password fingerprint before
resuming; mismatched requests do not overwrite an existing account. Requests from
older app versions can resume without adding fields to their saved fingerprint.

Production rollout on 26 October 2026: configured the validated Firebase
service-account secret after explicit user approval, applied the provider-only
SQL and deployed `admin-create-provider`. Recovered both reserved accounts using
their existing IDs and verified both profile/provider pairs through the app's
public API queries. Both providers are active, available, unblocked and assigned
Kampala service coverage. Both setup emails were accepted for delivery; inbox
receipt remains unverified. Recovered providers set passwords through those
links; generated initial passwords were neither logged nor retained.

The Firebase update helper uses the REST field `disableUser` for sign-in state;
provisioning confirms the returned account identity and enabled state before
reporting success. Both recovered Authentication accounts were independently
verified enabled with matching IDs and the authenticated role claim.

Validation: 41 Flutter creation/discovery tests, SQL/endpoint and email tests,
TypeScript checks, Flutter analysis, signed APK verification and release APK/AAB
builds. No unrelated migrations or marketplace access policies were changed.
